require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md C-01（試合日ページの cost・field_cost を、その日付の版で数える）。
# 5/1 は legacy の行（旧版）、5/2 は 2027 の行（新版）。
RSpec.describe "Api::V1::TeamRosters（コスト表の版）", type: :request do
  include_context "authenticated user"

  let(:team) { create(:team, user: user) }
  let!(:season) { build_cost_version_season(team) }
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }
  let!(:player) { create(:player) }

  before do
    create_player_costs(player, old_cost, new_cost, old: { normal_cost: 4, fielder_only_cost: 3 }, new: { normal_cost: 9, fielder_only_cost: 8 })
    create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.new(2026, 4, 1))
  end

  def roster_row(date)
    get "/api/v1/teams/#{team.id}/roster", params: { target_date: date.to_s }
    expect(response).to have_http_status(:ok)
    response.parsed_body["roster"].find { |r| r["player_id"] == player.id }
  end

  it "C-01: 同じ選手の cost・field_cost が、5/1 は旧版、5/2 は新版の値になる" do
    legacy = roster_row(CostVersionHelper::LEGACY_DAY)
    rules27 = roster_row(CostVersionHelper::RULES27_DAY)

    expect([ legacy["cost"], legacy["field_cost"] ]).to eq([ 4, 3 ])
    expect([ rules27["cost"], rules27["field_cost"] ]).to eq([ 9, 8 ])
  end

  it "C-01: 日程の行が無い日付は旧版（legacy）" do
    row = roster_row(Date.new(2026, 5, 10))

    expect([ row["cost"], row["field_cost"] ]).to eq([ 4, 3 ])
  end

  it "C-01: target_date を省くと現在日の版（現在日 5/1 なら旧版、5/2 なら新版）" do
    pin_current_date(season, CostVersionHelper::LEGACY_DAY)
    get "/api/v1/teams/#{team.id}/roster", as: :json
    expect(response.parsed_body["roster"].first["cost"]).to eq(4)

    pin_current_date(season, CostVersionHelper::RULES27_DAY)
    get "/api/v1/teams/#{team.id}/roster", as: :json
    expect(response.parsed_body["roster"].first["cost"]).to eq(9)
  end

  it "CV-INV07: 版が 1 つも無ければコストは 0（今の current_cost が nil の時と同じ）" do
    Cost.destroy_all

    expect(roster_row(CostVersionHelper::RULES27_DAY)["cost"]).to eq(0)
  end
end
