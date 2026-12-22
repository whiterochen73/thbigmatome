# 昇降格の保存で守る規定を、時点ごとに検査する（cmd_1784 段1）。
#
# 設計: context/thbig-dugout-season-record-restructure-design.md §4.4 の 2。
# 検査するのは次の 5 種類と、クールダウン。
#   first_squad_max      1軍は 29 人まで（どの時点でも）
#   first_squad_min      試合日（日程の種別 SeasonSchedule::GAME_DATE_TYPES。通常・交流戦・プレーオフ）の試合前は 1軍に最低人数（config/cost_limits.yml）。
#                        シーズン初日の試合日は免除（初期登録のため。いまの保存と同じ）
#   first_squad_cost     1軍の合計コストが、人数別の上限（config/cost_limits.yml）以下
#   outside_world_limit  1軍の外の世界枠は 4 人まで
#   outside_world_balance  外の世界枠が 4 人なら投手・野手の両方を含む
#   time_limited_player  時限選手（カードの特徴欄に日付の範囲。PlayerCard#availability_period）は期間内だけ 1軍に登録できる（cmd_1896）
#   cooldown             降格から 10 日は再登録できない（同日の昇降格は免除）
#   contract_not_selectable  通常契約を契約として選べない時点（RuleSet#normal_contract が false。2027）に、在籍中の選手の契約がその時点で選べないもの
#                        （Player#contract_selectable_at?。契約の切り替えの設計 §6.4.1）。1軍に限らず在籍中の全員が対象。
#                        差分（new_violations）だけで使い、書いた時点そのものの絶対の検査（point_violations）には入れない（残った契約が、ほかの
#                        選手の昇降格・登録まで止めないため）。画面の要確認の印は current_contract_violations で出す
#   team_total_cost      チーム全体（コスト除外の選手を除く、在籍中の全員）の合計コストが 200 以下。check_team_total: true の時だけ検査する
#                        （チーム編成の保存。昇降格の保存では見ない）
#
# 契約・カードは、時点ごとの変更記録（team_membership_changes。cmd_1784 段2）から導いた値で数える。記録が無い行（移行前）は行の今の値。
# コスト表は、検査する時点（日付）ごとに、その日付の日程の行のルールの年の版で数える（CostVersionResolver。cmd_3000
# context/thbig-dugout-cost-version-impl-design.md §3.1）。日程の行が無い日付は legacy の版。
class RosterConstraintChecker
  FIRST_SQUAD_MAX = 29
  # 後の時点で見つかっても保存を止めず警告にする種類（期間の終わりは先の日付で、終わる前に抹消すれば解消するため。選べない契約は、後の時点が
  # 2027 の印の行でも、書いた時点そのものの検査（TeamMembershipWriter#validate_contract!）が止めるので、後の時点では警告にとどめる）
  DEFERRED_KINDS = %w[time_limited_player contract_not_selectable].freeze
  PHASE_LABELS = { "pre_game" => "試合前", "in_game" => "試合中", "post_game" => "試合後" }.freeze

  # severity: 規定をどれだけ外れているか（人数の超過、コストの超過、不足日数など）。0 より大きければ違反
  Violation = Struct.new(:date, :phase, :kind, :message, :severity, :player_id, keyword_init: true) do
    def key
      [ kind, date, phase, player_id ]
    end

    def to_h
      { date: date.to_s, phase: phase, kind: kind, message: message }
    end
  end

  attr_reader :team, :season

  TEAM_TOTAL_MAX_COST = Team::TEAM_TOTAL_MAX_COST

  # cost_versions: 日付の版を引く道具（検査 1 回につき 1 つ。省くと作る）
  # check_team_total: 真ならチーム全体の合計コスト（上限 200）も検査する
  def initialize(team:, season:, cost_versions: CostVersionResolver.new, check_team_total: false)
    @team = team
    @season = season
    @cost_versions = cost_versions
    @check_team_total = check_team_total
    @schedule_dates = season.season_schedules.pluck(:date, :date_type)
    @season_start = @schedule_dates.map(&:first).min
    @game_days = @schedule_dates.select { |_, type| SeasonSchedule::GAME_DATE_TYPES.include?(type) }.map(&:first).to_set
    @info = {}
    @rule_years = season.season_schedules.pluck(:date, :rules_year).to_h
    @selectable = {}
    @cost_on = {}
  end

  # date の日程の行のルール。行が無い日付は legacy
  def rule_set_on(date)
    RuleSet.for_year(@rule_years[date])
  end

  # date のコスト表の版。日程の行の rules_year から引く（行が無い日付は legacy）。日付ごとに覚える（実際の日付は見ない。CV-INV03）
  def cost_on(date)
    @cost_on.fetch(date) { @cost_on[date] = @cost_versions.for_rules_year(@rule_years[date]) }
  end

  # state の (date, phase) 時点の人数・コスト・外の世界枠の違反
  def point_violations(state, date, phase)
    first = state.first_views(date, phase)
    count = first.size
    violations = []
    violations.concat(team_total_violations(state, date, phase)) if @check_team_total

    if @game_days.include?(date) && phase == "pre_game" && count < minimum_players && date != @season_start
      violations << violation(date, phase, "first_squad_min", "試合日には1軍に最低#{minimum_players}人を登録する必要があります。", minimum_players - count)
    end

    if count > FIRST_SQUAD_MAX
      violations << violation(date, phase, "first_squad_max", "1軍に登録できる選手の最大数（#{FIRST_SQUAD_MAX}人）を超えています。", count - FIRST_SQUAD_MAX)
    end

    total_cost = first.sum { |tm| info_for(tm, date)[:cost] }
    max_cost = Team.first_squad_cost_limit_for_count(count)
    if max_cost && total_cost > max_cost
      violations << violation(date, phase, "first_squad_cost", "1軍に登録されている選手の合計コストが上限（#{max_cost}）を超えています。", total_cost - max_cost)
    end

    outside = first.select { |tm| info_for(tm, date)[:outside_world] }
    if outside.size > Team::OUTSIDE_WORLD_LIMIT
      violations << violation(date, phase, "outside_world_limit",
        I18n.t("activerecord.errors.models.team.outside_world.limit_exceeded", count: outside.size, limit: Team::OUTSIDE_WORLD_LIMIT),
        outside.size - Team::OUTSIDE_WORLD_LIMIT)
    end
    # 4 人以上の時は投手・野手の両方が要る（Team#validate_outside_world_balance と同じ。5 人以上なら limit と両方が出る）
    if outside.size >= Team::OUTSIDE_WORLD_LIMIT && !Team.outside_world_balance_ok?(outside.map { |tm| info_for(tm, date)[:kind] })
      violations << violation(date, phase, "outside_world_balance", I18n.t("activerecord.errors.models.team.outside_world.balance_required"), 1)
    end

    first.each do |tm|
      card = tm.player_card
      next if card.nil? || card.available_on?(date, anchor: @season_start)

      violations << violation(date, phase, "time_limited_player",
        I18n.t("activerecord.errors.models.player_card.time_limited.out_of_period", name: tm.player.name, period: card.availability_period_label),
        1, player_id: tm.player_id)
    end

    violations
  end

  # 時点の、在籍中の選手の契約がその時点で選べないものの違反（通常契約を選べない時点だけ。契約の切り替えの設計 §6.4.1）
  def contract_violations(state, date, phase)
    rule_set = rule_set_on(date)
    return [] if rule_set.normal_contract

    state.on_team_views(date, phase).filter_map do |tm|
      next if contract_selectable?(tm, rule_set)

      violation(date, phase, "contract_not_selectable", contract_message(tm), 1, player_id: tm.player_id)
    end
  end

  # state の時点で在籍中の選手の、いま残っている選べない契約（画面の要確認の印。保存を止めない）
  def current_contract_violations(state, date, phase = RosterState::DEFAULT_PHASE)
    contract_violations(state, date, phase)
  end

  # 見つかった違反を、保存を止めるもの（書いた時点そのものの違反と、後の時点の通常の違反）と、警告にとどめるもの
  # （後の時点の時限選手の違反。選手ごとに最初の日だけ）に分ける。[blocking, deferred]
  def self.split_deferred(found, date, phase)
    deferred, blocking = found.partition { |v| DEFERRED_KINDS.include?(v.kind) && !(v.date == date && v.phase == phase) }
    [ blocking, deferred.group_by(&:player_id).values.map(&:first) ]
  end

  # チーム全体の合計コストの超過（時点つき）。check_team_total でなければ空
  def team_total_violations(state, date, phase)
    return [] unless @check_team_total

    entries = state.at(date, phase)
    cost_list = cost_on(date)
    total = state.on_team_memberships(date, phase).sum do |tm|
      entry = entries.fetch(tm.id)
      entry.excluded_from_team_total ? 0 : state.view(tm, entry).selected_cost_value(cost_list)
    end
    return [] unless total > TEAM_TOTAL_MAX_COST

    [ violation(date, phase, "team_total_cost",
        I18n.t("activerecord.errors.models.team.cost_limit.cost_exceeds_limit", cost: total, limit: TEAM_TOTAL_MAX_COST),
        total - TEAM_TOTAL_MAX_COST) ]
  end

  # from_point 以降（含む）の全時点の違反。時点は state の記録のある時点と、日程の試合日（試合前）
  def violations_from(state, from_point, extra_points: [])
    points = candidate_points(from_point, [ state.record_points, extra_points, time_limited_end_points(state), state.opener_surcharge_points ].flatten(1))
    violations = points.flat_map { |date, phase| point_violations(state, date, phase) + contract_violations(state, date, phase) }
    violations + cooldown_violations(state).select { |v| (v.date <=> from_point[0]) >= 0 }
  end

  # before に無い、または before より悪化した違反（この保存で新たに生じたもの）
  def new_violations(before_state, after_state, from_point)
    extra = after_state.record_points + before_state.record_points
    before = violations_from(before_state, from_point, extra_points: extra).index_by(&:key)
    after = violations_from(after_state, from_point, extra_points: extra)
    after.select { |v| (old = before[v.key]).nil? || v.severity > old.severity }
  end

  # 時点つきの文面（保存を止める・警告する時に日付を添える）
  def self.dated_message(violation)
    "#{violation.date}（#{PHASE_LABELS.fetch(violation.phase, violation.phase)}）: #{violation.message}"
  end

  private

  def minimum_players
    Team.first_squad_minimum_players
  end

  def violation(date, phase, kind, message, severity, player_id: nil)
    Violation.new(date: date, phase: phase, kind: kind, message: message, severity: severity, player_id: player_id)
  end

  # 時限選手の期間の終わりの翌日（試合日でなくても、終わりを過ぎて 1軍に残る最初の日として検査する）。記録に載っているカードの分だけ
  def time_limited_end_points(state)
    state.memberships.filter_map(&:player_card).uniq.filter_map do |card|
      to = card.availability_period&.dig(:to) or next
      end_date = card.resolve_period_date(to, @season_start || Date.current)
      [ end_date + 1, "pre_game" ]
    end
  end

  def candidate_points(from_point, record_points)
    from_date, from_phase = from_point
    from_key = [ from_date, SeasonRoster.phase_rank(from_phase) ]
    points = record_points.map { |date, phase| [ date, phase ] }
    points += @game_days.select { |d| d >= from_date }.map { |d| [ d, "pre_game" ] }
    points << from_point
    points.uniq.select { |date, phase| ([ date, SeasonRoster.phase_rank(phase) ] <=> from_key) >= 0 }
          .sort_by { |date, phase| [ date, SeasonRoster.phase_rank(phase) ] }
  end

  def cooldown_violations(state)
    names = state.memberships.index_by(&:id)
    state.cooldown_violations.map do |(tm_id, promoted_on, phase), detail|
      tm = names.fetch(tm_id)
      violation(promoted_on, phase, "cooldown",
        "#{tm.player.name}は#{detail[:demotion_date]}に降格してから#{RosterState::COOLDOWN_DAYS}日以内（あと#{detail[:days_short]}日）のため、この昇格はできません。",
        detail[:days_short], player_id: tm.player_id)
    end
  end

  def contract_selectable?(tm, rule_set)
    key = [ tm.player_id, tm.selected_cost_type, tm.player_card_id, rule_set.year ]
    return @selectable[key] if @selectable.key?(key)

    @selectable[key] = tm.player.contract_selectable_at?(rule_set, tm.selected_cost_type, tm.player_card)
  end

  def contract_message(tm)
    name = tm.player.name
    if tm.player.auto_two_way_contract?(tm.player_card)
      "#{name}は二刀流契約にする必要があります。"
    else
      "#{name}は通常契約を選べません。投手契約・野手契約・二刀流契約から選んでください。"
    end
  end

  # tm: 時点の契約・カード・オープナーの加算を反映した TeamMembership（RosterState#first_views）。同じ契約・カード・加算・コスト表の版の行は結果を使い回す
  def info_for(tm, date)
    cost_list = cost_on(date)
    @info[[ tm.id, tm.selected_cost_type, tm.player_card_id, tm.cost_surcharge.to_i, cost_list&.id ]] ||= {
      cost: tm.selected_cost_value(cost_list),
      outside_world: team.outside_world_membership?(tm),
      kind: tm.pitcher_fielder_kind
    }
  end
end
