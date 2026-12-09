# オープナーで登板した投手のコスト +1 の元になる、最初の登板の日付を引く（cmd_2000 / Y27-E07）。
#
# 設計: context/thbig-dugout-2027-prep-design.md §4.3・Y27-INV07〜INV10。
# +1 は保存しない。登板記録（pitcher_game_states）から読むたびに導く。足す側（RosterState）は、ここで返す日付 D の
# 試合中（in_game）以降に、APPLICABLE_COST_TYPES の契約の投手へ 1 を足す。
class OpenerSurcharge
  # +1 の対象にする契約（Operator 2026-12-09 Y27-P1: 中継ぎ契約だけ。通常契約＝先発契約の投手には付けない）。
  # オープナー契約という値を足す時は、ここへ足すだけでよい
  APPLICABLE_COST_TYPES = %w[relief_only_cost].freeze

  # { pitcher_id => 最初の対象の登板の日程の日付 }。問い合わせは 1 回。
  # 数える登板は、role が opener（is_opener は見ない。Y27-INV07）で、team_id が team、日程の行（season_schedule_id）が season のもので、
  # その行の rules_year の RuleSet が opener_surcharge を持つものだけ（Y27-INV08）。日程の行に紐づかない登板・season が nil の時は数えない
  def self.first_points(team:, season:)
    return {} if season.nil?

    years = applicable_years
    scope = PitcherGameState.joins(:season_schedule)
                            .where(team_id: team.id, role: "opener", season_schedules: { season_id: season.id })
    scope = years.empty? ? scope.none : scope.where(season_schedules: { rules_year: years })
    scope.group(:pitcher_id).minimum("season_schedules.date")
  end

  # opener_surcharge が真の年（legacy は含まない）
  def self.applicable_years
    RuleSet.years.select { |year| RuleSet.for_year(year).opener_surcharge }
  end
end
