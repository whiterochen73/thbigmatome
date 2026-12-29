require "rails_helper"
require "csv"

# Test Basis: context/thbig-dugout-2027-contract-switch-design.md §6.4（ダッシュボードの呼び名）・§6.4.1（同じ違反として出す）
RSpec.describe "コミッショナーのダッシュボード 2027 の契約", type: :request do
  include_context "authenticated commissioner"

  let(:team) { create(:team, is_active: true) }
  let!(:season) { build_season_with_boundary(team) }
  let!(:cost) { create(:cost, end_date: nil) }

  # 通常の値の行の呼び名は主な位置で決まる（cmd_3109）。投手カードには投手の守備位置を持たせる
  def pitcher_card(...)
    super.tap { |card| card.player_card_defenses.create!(position: "P", range_value: 2, error_rank: "B") }
  end

  def add(player, card, cost_type: "normal_cost")
    create(:cost_player, cost: cost, player: player, normal_cost: 5, two_way_cost: 8)
    create(:team_membership, team: team, player: player, player_card: card, selected_cost_type: cost_type)
  end

  def csv_rows
    get "/api/v1/commissioner/dashboard/roster_status.csv", params: { team_id: team.id }
    CSV.parse(response.body.delete("﻿"), headers: true).map(&:to_h)
  end

  it "CSV の契約は 2027 の時点では 2027 の呼び名（投手契約・野手契約・中継ぎ契約・二刀流契約）" do
    one = create(:player, name: "投手一", short_name: "投手一")
    two = create(:player, name: "野手二", short_name: "野手二")
    three = create(:player, name: "三中継", short_name: "三中継")
    four = create(:player, name: "四二刀", short_name: "四二刀")
    add(one, pitcher_card(one))
    add(two, fielder_card(two))
    add(three, pitcher_card(three, is_dual_wielder: true), cost_type: "relief_only_cost")
    add(four, fielder_card(four), cost_type: "two_way_cost")

    names = csv_rows.to_h { |r| [ r["選手名"], r["コスト種別"] ] }

    expect(names.values_at("投手一", "野手二", "三中継", "四二刀")).to eq(%w[投手契約 野手契約 中継ぎ契約 二刀流契約])
  end

  it "シーズンが legacy の時点なら CSV は今の呼び名のまま（二刀流は訳される）" do
    season.season_schedules.update_all(rules_year: nil)
    one = create(:player, name: "投手一", short_name: "投手一")
    four = create(:player, name: "四二刀", short_name: "四二刀")
    add(one, pitcher_card(one))
    add(four, fielder_card(four), cost_type: "two_way_cost")

    names = csv_rows.to_h { |r| [ r["選手名"], r["コスト種別"] ] }

    expect(names).to eq("投手一" => "通常", "四二刀" => "二刀流")
  end

  it "選べない契約が残っていると、チームの警告に件数つきで出る。直すと消える" do
    player, pitcher, = two_card_player
    tm = add(player, pitcher)

    get "/api/v1/commissioner/dashboard/roster_status"
    warnings = response.parsed_body.find { |t| t["team_id"] == team.id }["warnings"]
    expect(warnings).to include("選べない契約の選手がいます（1人）")

    tm.update_columns(selected_cost_type: "two_way_cost")
    get "/api/v1/commissioner/dashboard/roster_status"
    expect(response.parsed_body.find { |t| t["team_id"] == team.id }["warnings"]).to be_empty
  end
end
