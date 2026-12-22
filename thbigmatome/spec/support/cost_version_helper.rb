# コスト表の版を時点で引く spec 共通（cmd_3000）。
# 旧版（印なし。legacy）と新版（rules_year 2027）の 2 つのコスト表と、旧版・新版で日程の行のルールの年が切り替わるシーズンを作る。
# Test Basis: context/thbig-dugout-cost-version-impl-design.md §6 の「共通の用意」
module CostVersionHelper
  include ActiveSupport::Testing::TimeHelpers # travel_to（ブロック形で使う。作成日を決めた所属の行を作る）

  OLD_COST_START = Date.new(2025, 12, 28)
  NEW_COST_START = Date.new(2026, 12, 19)
  # 日程の切り替え（5/1 は legacy の行、5/2 は 2027 の行）。実際の日付とは関係を持たせない（日程の経路は実際の日付を見ない）
  LEGACY_DAY = Date.new(2026, 5, 1)
  RULES27_DAY = Date.new(2026, 5, 2)
  # 作成日の境（日本時間 2026-12-19 0:00 = UTC 2026-12-18 15:00）
  JST_BOUNDARY_UTC = Time.utc(2026, 12, 18, 15, 0, 0)

  def create_cost_versions
    old_cost = create(:cost, name: "旧版", start_date: OLD_COST_START, end_date: NEW_COST_START - 1, rules_year: nil)
    new_cost = create(:cost, name: "新版", start_date: NEW_COST_START, end_date: nil, rules_year: 2027)
    [ old_cost, new_cost ]
  end

  # 同じ選手に旧版・新版の別の値を入れる
  def create_player_costs(player, old_cost, new_cost, old: { normal_cost: 4 }, new: { normal_cost: 9 })
    create(:cost_player, { cost: old_cost, player: player, normal_cost: nil }.merge(old))
    create(:cost_player, { cost: new_cost, player: player, normal_cost: nil }.merge(new))
  end

  # 5/1 が legacy、5/2 が 2027 の日程を持つシーズン（どちらも試合日。シーズン初日は 5/1）
  def build_cost_version_season(team)
    season = create(:season, team: team, current_date: LEGACY_DAY)
    create(:season_schedule, season: season, date: LEGACY_DAY, date_type: "game_day", rules_year: nil)
    create(:season_schedule, season: season, date: RULES27_DAY, date_type: "game_day", rules_year: 2027)
    season
  end
end

RSpec.configure { |config| config.include CostVersionHelper }
