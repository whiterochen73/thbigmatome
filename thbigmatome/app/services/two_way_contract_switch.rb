require "csv"

# 2027 の時点に、二刀流選手の契約をまとめて二刀流契約へ切り替える（cmd_2010 / subtask_2010b）。
#
# 設計: context/thbig-dugout-2027-contract-switch-design.md §6.5・§6.7 と、Operator の決定（2026-12-11）。
# 対象は各チームの現在日・試合前の時点で在籍中の、次のどちらかの行（カードは今のまま）。
#   1. 自動で二刀流にする選手（天弓 千亦・涼宮 ハルヒ。Player#auto_two_way_contract?）の、二刀流以外の契約。PM のカードで登録している行は対象外
#   2. THBIG2026 で新たに二刀流になった選手（NEW_TWO_WAY_CHARACTER_KEYS の 5 人）の通常契約
# 魔理沙・天子・飯綱丸は 2025 から投手と野手の両方を持っていた扱いで、現行契約を残す（Operator 2026-12-11「新たにつくわけじゃないので、現行契約があればそれにしておく」）。
# 対象の決め方を名前（character_key）の一覧にしたのは、「2025THBIG の時点で両方の種別を持っていたか」で決められないため。2025THBIG のカード上は
# 魔理沙・天子・飯綱丸も、投手カードか野手カードのどちらか 1 種類しか持たない（設計 §1。取り込み前に両方を持つ選手は 0 人）。
# 魔理沙相当（Player#two_way_contract_required? で、通常契約のまま、一覧の外）は、書かずに「現行契約を残す」として一覧に出す。
#
# 書き方は付け替え（PmCardSwap）と同じ。TeamMembershipWriter を通す（コミッショナーとして。検査の違反は警告で通す）。
#   - 日付は各チームのシーズンの現在日（DATE で上書き）・phase は pre_game。契約以外（カード・コスト除外・表示名）は今の値のまま
#   - 二刀流コストが空（0 になる）行は書かず、一覧に出す（新しいコスト表を入れてから流す前提）
#   - 1 人ずつ書く。止まった所属は理由を一覧に出して飛ばし、ほかは続ける
# dry-run は同じ経路を 1 つのトランザクションで流して最後に巻き戻す。戻す（revert）は書いた変更記録を消して写しを作り直す
class TwoWayContractSwitch
  # THBIG2026 で新たに投手と野手の両方のカードを持つ（20.01 の二刀流選手になる）5 人。character_key（空白と末尾の括弧を除いた名前）
  NEW_TWO_WAY_CHARACTER_KEYS = %w[古明地さとり 聖白蓮 宮出口瑞霊 玉造魅須丸 庭渡久侘歌].freeze
  TARGET_TYPE = "two_way_cost".freeze

  Row = Struct.new(
    :team_id, :team_name, :membership_id, :player_id, :player_name, :player_card_id, :from_cost_type, :to_cost_type,
    :status, :reason, :cost_before, :cost_after, :warnings, :change_ids, :date, :phase,
    keyword_init: true
  )

  PLAN_HEADERS = %w[team_id team membership_id player_id player card_id from to status reason cost_before cost_after warnings change_ids date phase].freeze
  REVERT_HEADERS = %w[team_id membership_id player_id from_cost_type to_cost_type change_ids date phase].freeze

  def initialize(team_ids: nil, membership_ids: nil, date: nil, character_keys: nil, commissioner: true)
    @team_ids = Array(team_ids).presence&.map(&:to_i)
    @membership_ids = Array(membership_ids).presence&.map(&:to_i)
    @date = date&.to_date
    @character_keys = Array(character_keys).presence || NEW_TWO_WAY_CHARACTER_KEYS
    @commissioner = commissioner
  end

  # 何をどう替えるか（読むだけ）。Row の配列。status は "switch"（書く）か "skip"（理由つき）
  def plan
    cost_list = Cost.current_cost
    teams.flat_map { |team| plan_team(team, cost_list) }
  end

  # plan を実際に書く。dry_run なら巻き戻す。status は applied / dry_run_ok / rejected / invalid / skip / not_applied
  def apply!(dry_run: true)
    rows = plan
    ActiveRecord::Base.transaction do
      rows.each { |row| apply_row!(row) if row.status == "switch" }
      raise ActiveRecord::Rollback if dry_run
    end
    rows.each { |row| row.status = "dry_run_ok" if dry_run && row.status == "applied" }
    rows
  end

  # 戻し用 CSV の行（Hash の配列）から戻す。dry_run なら巻き戻す
  def self.revert!(entries, dry_run: true)
    results = []
    ActiveRecord::Base.transaction do
      entries.each { |entry| results << revert_one(entry) }
      raise ActiveRecord::Rollback if dry_run
    end
    results
  end

  def self.plan_csv(rows, io)
    csv = CSV.new(io)
    csv << PLAN_HEADERS
    rows.each do |r|
      csv << [ r.team_id, r.team_name, r.membership_id, r.player_id, r.player_name, r.player_card_id, r.from_cost_type, r.to_cost_type,
               r.status, r.reason, r.cost_before, r.cost_after, Array(r.warnings).join(" / "), Array(r.change_ids).join(" "), r.date, r.phase ]
    end
  end

  def self.revert_csv(rows, io)
    csv = CSV.new(io)
    csv << REVERT_HEADERS
    rows.select { |r| %w[applied dry_run_ok].include?(r.status) }.each do |r|
      csv << [ r.team_id, r.membership_id, r.player_id, r.from_cost_type, r.to_cost_type, Array(r.change_ids).join(" "), r.date, r.phase ]
    end
  end

  def self.revert_one(entry)
    tm = TeamMembership.find_by(id: entry["membership_id"])
    return { membership_id: entry["membership_id"], status: "skip", reason: "membership_missing" } unless tm

    from = entry["from_cost_type"]
    to = entry["to_cost_type"]
    change_ids = entry["change_ids"].to_s.split.map(&:to_i)
    changes = TeamMembershipChange.where(id: change_ids)
    return result_for(tm, "skip", "contract_changed_since (now #{tm.selected_cost_type})") unless tm.selected_cost_type == to
    return result_for(tm, "skip", "changes_missing") unless changes.size == change_ids.size
    return result_for(tm, "skip", "changes_not_this_membership") unless changes.all? { |c| c.team_membership_id == tm.id }
    return result_for(tm, "skip", "later_changes_exist") if change_ids.any? && TeamMembershipChange.where(team_membership_id: tm.id).where("id > ?", change_ids.max).exists?

    changes.destroy_all
    RosterState.new(tm.team).rebuild_cache!
    tm.reload
    # 変更記録が 1 件も残らない所属（シーズンの無いチーム・書いた時に初期の join から足した行）は写しが正なので、直接戻す
    if tm.selected_cost_type != from && !TeamMembershipChange.where(team_membership_id: tm.id).exists?
      tm.update_columns(selected_cost_type: from, updated_at: Time.current)
    end
    tm.reload
    return result_for(tm, "failed", "contract_not_restored (now #{tm.selected_cost_type})") unless tm.selected_cost_type == from

    result_for(tm, "restored", nil)
  end

  def self.result_for(tm, status, reason)
    { membership_id: tm.id, status: status, reason: reason }
  end
  private_class_method :result_for

  private

  def teams
    scope = Team.where(is_active: true).includes(:season)
    scope = scope.where(id: @team_ids) if @team_ids
    scope.order(:id).select(&:season)
  end

  def load_state(team)
    memberships = team.all_team_memberships
                      .preload(:season_rosters, :team_membership_changes, player: [ :cost_players, { player_cards: :card_set } ], player_card: [ :card_set, :player_card_defenses ])
                      .to_a
    RosterState.new(team, memberships: memberships)
  end

  def plan_team(team, cost_list)
    season = team.season
    date = @date || season.current_date
    phase = SeasonRoster::DEFAULT_PHASE
    state = load_state(team)
    entries = state.at(date, phase)

    state.memberships.filter_map do |row|
      entry = entries.fetch(row.id)
      next unless entry.on_team
      next if @membership_ids && !@membership_ids.include?(row.id)

      view = state.view(row, entry)
      plan_row(team, view, date, phase, cost_list)
    end.compact
  end

  # 対象の行だけ Row を返す（対象外は nil）
  def plan_row(team, tm, date, phase, cost_list)
    player = tm.player
    card = tm.player_card
    from = tm.selected_cost_type
    kind = classify(player, card, from)
    return nil if kind.nil?

    row = Row.new(
      team_id: team.id, team_name: team.name, membership_id: tm.id, player_id: player.id, player_name: player.name, player_card_id: card&.id,
      from_cost_type: from, to_cost_type: TARGET_TYPE, cost_before: tm.selected_cost_value(cost_list), warnings: [], change_ids: [], date: date, phase: phase
    )
    return skip(row, "existing_two_way_player_keep_current_contract") if kind == :keep_current

    probe = TeamMembership.new(player: player, player_card: card, selected_cost_type: TARGET_TYPE)
    row.cost_after = probe.selected_cost_value(cost_list)
    return skip(row, "two_way_cost_missing") if row.cost_after.to_i.zero?

    row.status = "switch"
    row
  end

  # :switch（書く）・:keep_current（魔理沙相当。通常契約が残るので一覧に出すが書かない）・nil（対象外）
  def classify(player, card, from_type)
    if player.auto_two_way_contract?(card)
      return from_type == TARGET_TYPE ? nil : :switch
    end
    return nil unless from_type == "normal_cost" && player.two_way_contract_required?(card)

    @character_keys.include?(player.character_key) ? :switch : :keep_current
  end

  def skip(row, reason)
    row.status = "skip"
    row.reason = reason
    row
  end

  def apply_row!(row)
    tm = TeamMembership.find(row.membership_id)
    team = tm.team
    ActiveRecord::Base.transaction(requires_new: true) do
      write!(row, tm, team)
      tm.reload
      raise ActiveRecord::Rollback unless tm.selected_cost_type == row.to_cost_type
    end
    tm.reload
    if tm.selected_cost_type == row.to_cost_type
      row.status = "applied"
    else
      row.status = "not_applied"
      row.reason ||= "contract is #{tm.selected_cost_type} after write (later-dated change record?)"
      row.change_ids = []
    end
  rescue TeamMembershipWriter::Rejected => e
    row.status = "rejected"
    row.reason = e.message
  rescue ActiveRecord::RecordInvalid => e
    row.status = "invalid"
    row.reason = e.record&.errors&.full_messages&.join(", ").presence || e.message
  end

  def write!(row, tm, team)
    date = row.date
    phase = row.phase
    state = RosterState.new(team)
    point = state.at(date, phase)
    mine = point[tm.id]
    unless mine&.on_team && mine.selected_cost_type == row.from_cost_type
      row.reason = "state_at_date_differs (on_team=#{mine&.on_team.inspect} contract=#{mine&.selected_cost_type.inspect})"
      raise ActiveRecord::Rollback
    end
    if state.change_records(tm.id).any? { |c| c.effective_on > date }
      row.reason = "later_dated_change_records_exist"
      raise ActiveRecord::Rollback
    end

    players = point.values.select(&:on_team).map do |entry|
      tm_row = state.memberships.find { |m| m.id == entry.team_membership_id }
      {
        player_id: tm_row.player_id, selected_cost_type: entry.team_membership_id == tm.id ? row.to_cost_type : entry.selected_cost_type,
        excluded_from_team_total: entry.excluded_from_team_total, display_name: entry.display_name, player_card_id: entry.player_card_id
      }
    end

    max_id = TeamMembershipChange.maximum(:id) || 0
    result = TeamMembershipWriter.new(team: team, user: nil, commissioner: @commissioner).update!(players, date: date, phase: phase)
    row.warnings = result.warnings
    row.change_ids = TeamMembershipChange.where(team_membership_id: tm.id).where("id > ?", max_id).order(:id).pluck(:id)
  end
end
