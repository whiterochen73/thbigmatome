# チーム編成（登録・契約・放出）の保存を、変更記録の追加として書く（cmd_1784 段2）。
#
# 設計: context/thbig-dugout-season-record-restructure-design.md §4.4 の 1・2・3・5。
#   - 送られた全員分の値と「その時点（日付 + 区分）の状態」を比べ、差を変更記録（team_membership_changes）に変える。
#       無かった選手 / 放出済みの選手   -> join（登録・再登録）
#       契約・カード・コスト除外・表示名が違う -> contract
#       送られなかった在籍中の選手       -> release（行は消さない。登板・離脱・昇降格の記録が指す先として残す）
#     値が同じ選手は記録しない。
#   - 放出する選手が 1軍なら、同じ時点に 2軍への降格を昇降格の変更記録に足す（放出 = 降格 + 在籍を外す。再登録で 1軍のまま戻らない）。
#   - 記録を足したあと、その時点以降の各時点・各試合日を検査し直す。コミッショナー以外は、この保存で新たに生じた（悪化した）違反があれば
#     保存を止めて違反した日付を返す。コミッショナーは警告つきで保存できる（いまの扱いと同じ）。チーム全体の合計コスト（200）は、
#     コスト表（cost_list_id）が渡された時に、書いた時点そのものを絶対の基準で検査する（いまの保存と同じ）。
#   - 保存のたびに team_memberships の写し（在籍・契約・squad）を作り直す。
#
# 記録がまったく無い行（移行前の行）に初めて書く時は、先にその行の今の値で初期の join 記録を足す（rake の初期記録と同じ日付の決め方）。
class TeamMembershipWriter
  # violations: [RosterConstraintChecker::Violation]
  class Rejected < StandardError
    attr_reader :violations

    def initialize(message, violations = [])
      super(message)
      @violations = violations
    end
  end

  Result = Struct.new(:warnings, :changes, keyword_init: true)

  def initialize(team:, user:, commissioner:, cost_list_id: nil, cost_list: Cost.current_cost)
    @team = team
    @season = team.season or raise ArgumentError, "season required"
    @user = user
    @commissioner = commissioner
    @cost_list_id = cost_list_id
    @cost_list = cost_list
  end

  # players: [{ player_id:, selected_cost_type:, excluded_from_team_total:, display_name:, player_card_id: }]（params でも Hash でもよい）
  # 戻り値は Result。warnings は文字列の配列（コミッショナーの超過警告）。changes は足した記録の件数 { join:, contract:, release: }
  def update!(players, date:, phase: SeasonRoster::DEFAULT_PHASE)
    date = date.to_date
    desired = normalize(players)
    counts = Hash.new(0)
    warnings = []

    card_changed_player_ids = Set.new
    ActiveRecord::Base.transaction do
      @team.lock!
      before = load_state
      point = before.at(date, phase)
      by_player = before.memberships.index_by(&:player_id)
      @initialized = Set.new

      before.memberships.each do |tm|
        entry = point.fetch(tm.id)
        next unless entry.on_team
        next if desired.key?(tm.player_id)

        release!(before, tm, entry, date, phase)
        counts[:release] += 1
      end

      desired.each_value do |values|
        tm = by_player[values[:player_id]]
        kind = if tm.nil?
          validate_registration!(values, desired)
          tm = create_membership!(values)
          "join"
        elsif !point.fetch(tm.id).on_team
          validate_registration!(values, desired)
          validate_rejoin!(tm)
          "join"
        elsif contract_differs?(point.fetch(tm.id), values)
          # 既存の所属は、カードを替える時だけカードの制限に当てる（現行外のカードを持ったまま、ほかの値を変えるのは通す）
          validate_card!(values) if point.fetch(tm.id).player_card_id != values[:player_card_id]
          validate_contract!(values, date) if contract_or_card_changed?(point.fetch(tm.id), values)
          "contract"
        end
        next unless kind

        validate_contract!(values, date) if kind == "join"

        ensure_initial_join!(before, tm, date) if kind == "contract"
        # カードが変わると疲労P が変わる（PitcherStarterFatigue はカードの先発疲労P を読む）。契約だけの変更では保存値は変わらない
        card_changed_player_ids << tm.player_id if point.key?(tm.id) && point.fetch(tm.id).player_card_id != values[:player_card_id]
        record!(tm, kind, values, date, phase)
        counts[kind.to_sym] += 1
      end

      after = load_state
      check!(before, after, date, phase, warnings)
      after.rebuild_cache!
      rebuild_pitcher_history(card_changed_player_ids, date, warnings)
    end

    Result.new(warnings: warnings, changes: counts)
  end

  # 変更記録 1 件を消す（RC-API-03。設計: context/thbig-dugout-roster-correction-design.md §4）。
  #   - 後に記録が残る登録は誰に対しても止める（RC-INV-04）。放出なら対の降格も一緒に消す（RC-INV-03）
  #   - 選手の記録が 0 件になれば、行の写しを在籍なし・2軍に書き直す（行は消さない。RC-INV-05）
  #   - 消した時点以降を、今のコスト表で差分だけ検査し直す（チーム合計 200 も）。コミッショナー以外は新たな違反で止め、コミッショナーは警告にする（RC-INV-01）
  #   - 登録の時だけ当てる検査（現行のカード・同キャラ・兄弟チーム・書いた時点の選べない契約）は当てない（RC-INV-08）
  #   - カードが変わる削除は、その日から登板の保存値を作り直す。失敗は警告（RC-INV-06）
  # 戻り値は Result（warnings は文字列の配列。changes は消した記録の件数 { 種別 => 1 }）。拒否は Rejected（記録は 1 件も消えない。RC-INV-09）
  def destroy!(change)
    warnings = []
    membership = change.team_membership
    point = [ change.effective_on, change.phase ]

    ActiveRecord::Base.transaction do
      @team.lock!
      before = load_state
      reject_if_orphaning!(before, change)
      card_before = before.entry(membership.id, point[0], point[1])&.player_card_id

      SeasonRoster.where(team_membership_change_id: change.id).destroy_all
      change.destroy!
      emptied = reset_row_if_no_changes!(membership)

      after = load_state
      check_deletion!(before, after, point, warnings)
      after.rebuild_cache!
      # 書き直した行は、昇降格の記録が残っていても 2軍にとどめる（写しの作り直しは昇降格の最後の値を使う）
      emptied&.update_columns(squad: "second")
      card_after = after.entry(membership.id, point[0], point[1])&.player_card_id
      rebuild_pitcher_history([ membership.player_id ].select { card_before != card_after }, point[0], warnings)
    end

    Result.new(warnings: warnings, changes: { change.kind.to_sym => 1 })
  end

  private

  # カードを変えた選手の登板の保存値を、変更の日から作り直す（PitcherHistoryRebuild。設計書 §4.5）。
  # 作り直しが落ちても変更記録の保存は取り消さず、警告にする
  def rebuild_pitcher_history(player_ids, date, warnings)
    return if player_ids.empty?

    outcome = PitcherHistoryRebuild.guarded(team_id: @team.id, date: date, pitcher_ids: player_ids.to_a)
    warnings << PitcherHistoryRebuild.failure_message(outcome.error) unless outcome.ok?
  end

  def normalize(players)
    desired = {}
    Array(players).each do |p|
      id = p[:player_id].to_i
      desired[id] = {
        player_id: id,
        selected_cost_type: p[:selected_cost_type],
        excluded_from_team_total: p[:excluded_from_team_total] || false,
        display_name: p[:display_name].presence,
        player_card_id: p[:player_card_id].presence&.to_i
      }
    end
    desired
  end

  def load_state
    memberships = @team.all_team_memberships
                       .preload(:season_rosters, :team_membership_changes, player: [ :cost_players, { player_cards: :card_set } ], player_card: [ :card_set, :player_card_defenses ])
                       .to_a
    RosterState.new(@team, memberships: memberships)
  end

  def contract_or_card_changed?(entry, values)
    entry.selected_cost_type != values[:selected_cost_type] || entry.player_card_id != values[:player_card_id]
  end

  # 通常契約を契約として選べない時点（2027）に、その時点で選べない契約を書く保存を止める（コミッショナーにも当てる。契約の切り替えの設計 §6.3）。
  # 契約か登録カードを書く行だけを見る。ほかの選手だけを変えた保存や、表示名・コスト除外だけの変更は、残った契約があっても止めない
  def validate_contract!(values, date)
    rule_set = @season.rule_set_on(date)
    return if rule_set.normal_contract

    player = Player.includes(player_cards: :card_set).find_by(id: values[:player_id])
    return if player.nil?

    card = values[:player_card_id] && PlayerCard.includes(:card_set).find_by(id: values[:player_card_id])
    return if player.contract_selectable_at?(rule_set, values[:selected_cost_type], card)

    required = player.auto_two_way_contract?(card) ? "二刀流契約にする必要があります" : "通常契約を選べません。投手契約・野手契約・二刀流契約から選んでください"
    reject_registration!("#{player.name}は#{date}の時点で#{required}。")
  end

  def contract_differs?(entry, values)
    entry.selected_cost_type != values[:selected_cost_type] ||
      entry.player_card_id != values[:player_card_id] ||
      entry.excluded_from_team_total != values[:excluded_from_team_total] ||
      entry.display_name != values[:display_name]
  end

  # 新しく登録する（初めて・放出済みからの再登録）選手の制限。登録できるカードは現行のものだけ（カードなしは受ける）、同キャラは保存後の姿
  # （desired）の中で 1 人だけ。誰にでも適用する（コミッショナーも）。既に同キャラが 2 人入っているチームの既存の所属には触れない
  def validate_registration!(values, desired)
    validate_card!(values)

    player = Player.find_by(id: values[:player_id])
    return if player.nil? || player.character_key.blank?

    others = desired.keys - [ values[:player_id] ]
    twin = Player.where(id: others, character_key: player.character_key).first
    return unless twin

    reject_registration!(I18n.t("activerecord.errors.models.team_membership.same_character_in_team",
                                        player_name: player.name, other_name: twin.name))
  end

  def validate_card!(values)
    return if values[:player_card_id].blank?

    message = TeamMembership.card_registration_error(PlayerCard.includes(:card_set).find_by(id: values[:player_card_id]))
    reject_registration!(message) if message
  end

  # 文の中に選手名・カード名が入っているので、属性に紐づけず base に置く（full_messages の頭に英語の属性名が付かない）
  def reject_registration!(message)
    probe = TeamMembership.new(team: @team)
    probe.errors.add(:base, message)
    raise ActiveRecord::RecordInvalid, probe
  end

  # 新しい選手を在籍させる。行の値は送られた値（写しは保存の最後に作り直す）。検証（監督の他チームとの重複など）はいまの保存と同じ
  def create_membership!(values)
    tm = @team.all_team_memberships.new(player_id: values[:player_id], squad: "second")
    tm.skip_commissioner_validation = true if @commissioner
    tm.skip_character_validation = true # 同キャラは validate_registration! が保存後の姿で検査済み
    tm.assign_attributes(values.slice(:selected_cost_type, :excluded_from_team_total, :display_name, :player_card_id))
    tm.save!
    tm
  end

  # 放出済みの選手の再登録も、新しく登録するのと同じ検証を通す（監督の他チームとの重複）
  def validate_rejoin!(tm)
    return if @commissioner

    probe = TeamMembership.new(team: @team, player_id: tm.player_id, selected_cost_type: tm.selected_cost_type)
    return if probe.valid?(:create)

    raise ActiveRecord::RecordInvalid, probe
  end

  # 記録がまったく無い行に、その行の今の値で初期の join を足す。日付は最初の昇降格の日とシーズン開始日の早い方、書く日付がそれより前ならその日
  def ensure_initial_join!(state, tm, date)
    return if @initialized.include?(tm.id)
    return unless state.change_records(tm.id).empty?

    @initialized << tm.id
    first_roster = tm.season_rosters.map(&:registered_on).min
    season_start = @season.season_schedules.minimum(:date)
    joined_on = [ TeamMembershipChange.initial_join_date(first_roster, season_start), date ].compact.min
    TeamMembershipChange.create!(
      team_membership: tm, season: @season, kind: "join", effective_on: joined_on, phase: SeasonRoster::DEFAULT_PHASE,
      selected_cost_type: tm.selected_cost_type, player_card_id: tm.player_card_id,
      excluded_from_team_total: tm.excluded_from_team_total, display_name: tm.display_name,
      recorded_by_user_id: @user&.id
    )
  end

  def record!(tm, kind, values, date, phase)
    TeamMembershipChange.create!(
      team_membership: tm, season: @season, kind: kind, effective_on: date, phase: phase,
      selected_cost_type: values[:selected_cost_type], player_card_id: values[:player_card_id],
      excluded_from_team_total: values[:excluded_from_team_total], display_name: values[:display_name],
      recorded_by_user_id: @user&.id
    )
  end

  def release!(state, tm, entry, date, phase)
    ensure_initial_join!(state, tm, date)
    release = record!(tm, "release", {
      selected_cost_type: entry.selected_cost_type, player_card_id: entry.player_card_id,
      excluded_from_team_total: entry.excluded_from_team_total, display_name: entry.display_name
    }, date, phase)
    # 放出は降格を伴う。1軍のまま在籍を外すと、再登録した時に 1軍で戻ってしまう。
    # 降格には放出の記録の id を持たせる（単独で消せなくし、放出を消す時に一緒に消すため。RC-DATA-01）
    if entry.squad == "first"
      SeasonRoster.create!(season: @season, team_membership: tm, squad: "second", registered_on: date, phase: phase,
                           recorded_by_user_id: @user&.id, team_membership_change: release)
    end
  end

  # 書いた時点以降を検査し直す。書いた時点のチーム全体の合計コストだけは絶対の基準（いまの保存と同じ）、そのほかは新たに生じた・悪化した違反だけ
  def check!(before, after, date, phase, warnings)
    total_list = @cost_list_id ? (Cost.find_by(id: @cost_list_id) || @cost_list_id.to_i) : nil
    checker = RosterConstraintChecker.new(team: @team, season: @season, cost_list: @cost_list, team_total_cost_list: total_list)

    found = checker.new_violations(before, after, [ date, phase ])
    if total_list
      absolute = checker.team_total_violations(after, date, phase)
      found = absolute + found.reject { |v| absolute.any? { |a| a.key == v.key } }
      # チーム全体の合計コストは、超えたまま続く後の時点ごとに同じ警告を重ねない（最初の時点だけ）
      first_total = found.find { |v| v.kind == "team_total_cost" }
      found = found.reject { |v| v.kind == "team_total_cost" && !v.equal?(first_total) }
    end
    found, deferred = RosterConstraintChecker.split_deferred(found, date, phase)
    deferred.each { |v| warnings << RosterConstraintChecker.dated_message(v) }
    return if found.empty?

    if @commissioner
      found.each { |v| warnings << (v.date == date && v.phase == phase ? v.message : RosterConstraintChecker.dated_message(v)) }
    else
      first = found.first
      message = first.date == date && first.phase == phase ? first.message : RosterConstraintChecker.dated_message(first)
      raise Rejected.new(message, found)
    end
  end

  # RC-INV-04: 登録（join）を消した後に、次の登録までの間の記録（契約・放出・昇降格）が残るなら、誰に対しても止める（先にそれらを消してもらう）
  def reject_if_orphaning!(state, change)
    return unless change.kind == "join"

    membership = change.team_membership
    records = state.change_records(membership.id)
    mine = records.find { |r| r.id == change.id } or return
    next_join = records.find { |r| r.kind == "join" && (r.sort_key <=> mine.sort_key) > 0 }
    contracts = records.count { |r| r.kind == "contract" && after_join?(r, mine, next_join) }
    releases = records.count { |r| r.kind == "release" && after_join?(r, mine, next_join) }
    first_join = records.first.id == mine.id
    rosters = membership.season_rosters.count { |r| roster_between?(r, mine, next_join, first_join) }
    return if contracts.zero? && releases.zero? && rosters.zero?

    counts = { "契約" => contracts, "放出" => releases, "昇降格" => rosters }.reject { |_, n| n.zero? }.map { |label, n| "#{label} #{n} 件" }
    raise Rejected, "#{membership.player.name}の#{change.effective_on}の登録より後に、#{counts.join('・')}の記録があります。先にそれらを消してください。"
  end

  def after_join?(record, join, next_join)
    (record.sort_key <=> join.sort_key) > 0 && (next_join.nil? || (record.sort_key <=> next_join.sort_key) < 0)
  end

  # 昇降格の記録が、登録の時点以降で、次の登録より前にあるか。登録と同じ時点のものは作成順で決める（登録より後に作られたものだけ数える。
  # 放出と同じ時点で再登録した時、放出と対の降格は登録より前に作られたので数えない）。ただし最初の登録（それ以前に記録が無い）は作成順を問わない
  # （初期記録の rake の join は、同じ時点の昇格より後に作られるため。数えないと昇降格が宙に浮く）
  def roster_between?(roster, join, next_join, first_join)
    key = [ roster.registered_on, SeasonRoster.phase_rank(roster.phase) ]
    order = key <=> join.point_key
    return false if order < 0
    return false if order.zero? && !first_join && roster.created_at < join.created_at
    return true if next_join.nil?

    order = key <=> next_join.point_key
    order < 0 || (order.zero? && roster.created_at < next_join.created_at)
  end

  # RC-INV-05: 変更記録が 0 件になった行は、写しを在籍なし・2軍に書き直す（行は消さない）。書き直した行を返す
  def reset_row_if_no_changes!(membership)
    return nil if TeamMembershipChange.exists?(team_membership_id: membership.id)

    membership.update_columns(on_team: false, squad: "second", updated_at: Time.current)
    membership
  end

  # RC-INV-01: 消した時点以降の、消す前に無かった（悪化した）違反。コスト表は今のものを、チーム合計 200 にも使う（過去のコスト表は復元できない）
  def check_deletion!(before, after, point, warnings)
    checker = RosterConstraintChecker.new(team: @team, season: @season, cost_list: @cost_list, team_total_cost_list: @cost_list)
    found = checker.new_violations(before, after, point)
    found, deferred = RosterConstraintChecker.split_deferred(found, *point)
    deferred.each { |v| warnings << RosterConstraintChecker.dated_message(v) }
    # チーム全体の合計コストは、超えたまま続く後の時点ごとに同じ警告を重ねない（最初の時点だけ）
    first_total = found.find { |v| v.kind == "team_total_cost" }
    found = found.reject { |v| v.kind == "team_total_cost" && !v.equal?(first_total) }
    return if found.empty?

    at_point = ->(v) { v.date == point[0] && v.phase == point[1] ? v.message : RosterConstraintChecker.dated_message(v) }
    if @commissioner
      found.each { |v| warnings << at_point.call(v) }
    else
      raise Rejected.new(at_point.call(found.first), found)
    end
  end
end
