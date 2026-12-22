require "rails_helper"
require "csv"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md C-06・C-07・D-4。
# コミッショナーのコスト一覧・在籍状況（JSON と CSV）は、シーズンありは現在日の日程の行の版、シーズンなしは行の作成日の版で数える。
RSpec.describe "Api::V1::Commissioner::Dashboard（コスト表の版）", type: :request do
  let(:password) { "password123" }
  let(:commissioner_user) { create(:user, :commissioner, password: password) }
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }

  before { post "/api/v1/auth/login", params: { name: commissioner_user.name, password: password }, as: :json }

  def team_with_season(current)
    team = create(:team, is_active: true)
    season = build_cost_version_season(team)
    pin_current_date(season, current)
    team
  end

  def add_member(team, at: nil, first_since: nil, old: 4, new: 9)
    player = create(:player)
    create_player_costs(player, old_cost, new_cost, old: { normal_cost: old }, new: { normal_cost: new })
    tm = nil
    block = -> { tm = create(:team_membership, team: team, player: player, first_since: first_since) }
    at ? travel_to(at, &block) : block.call
    tm
  end

  def costs_of(team) = response.parsed_body.find { |r| r["team_id"] == team.id }

  describe "GET /costs（C-06）" do
    it "日程の行のルールが切り替わる前後の現在日のチームで、版が違う（5/1 は旧版、5/2 は新版）" do
      legacy_team = team_with_season(CostVersionHelper::LEGACY_DAY)
      rules27_team = team_with_season(CostVersionHelper::RULES27_DAY)
      add_member(legacy_team, first_since: Date.new(2026, 4, 1))
      add_member(rules27_team, first_since: Date.new(2026, 4, 1))

      get "/api/v1/commissioner/dashboard/costs"

      expect(costs_of(legacy_team)).to include("total_cost" => 4, "first_squad_cost" => 4)
      expect(costs_of(rules27_team)).to include("total_cost" => 9, "first_squad_cost" => 9)
    end

    it "D-4: シーズンの無いチームは行の作成日の版で数える（view ではなく DB の行の created_at。境の両側）" do
      team = create(:team, is_active: true)
      add_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC - 1)
      add_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC)

      get "/api/v1/commissioner/dashboard/costs"

      expect(costs_of(team)["total_cost"]).to eq(4 + 9)
    end

    it "シーズンの無いチームで、契約を変更した行（view が作り直される行）も DB の行の作成日の版で数える" do
      team = create(:team, is_active: true)
      tm = add_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC - 1)
      tm.update_columns(excluded_from_team_total: false)
      allow_any_instance_of(RosterState).to receive(:view).and_wrap_original do |m, row, entry|
        TeamMembership.new(id: row.id, team_id: row.team_id, squad: entry.squad, selected_cost_type: entry.selected_cost_type,
                           excluded_from_team_total: entry.excluded_from_team_total, player: row.player).tap(&:readonly!)
      end

      travel_to(Time.utc(2027, 1, 1)) { get "/api/v1/commissioner/dashboard/costs" } # 今の時刻は新版の開始日以降

      expect(costs_of(team)["total_cost"]).to eq(4) # view に created_at が無くても旧版（今の時刻の新版 = 9 にならない）
    end

    it "CV-INV07: 版が 1 つも無ければ空の配列" do
      Cost.destroy_all
      create(:team, is_active: true)

      get "/api/v1/commissioner/dashboard/costs"

      expect(response.parsed_body).to eq([])
    end
  end

  describe "GET /roster_status（C-07）" do
    it "JSON の first_cost が、シーズンありのチームの現在日の版で数えられる" do
      legacy_team = team_with_season(CostVersionHelper::LEGACY_DAY)
      rules27_team = team_with_season(CostVersionHelper::RULES27_DAY)
      add_member(legacy_team, first_since: Date.new(2026, 4, 1))
      add_member(rules27_team, first_since: Date.new(2026, 4, 1))

      get "/api/v1/commissioner/dashboard/roster_status"

      by_team = response.parsed_body.index_by { |r| r["team_id"] }
      expect(by_team[legacy_team.id]["first_cost"]).to eq(4)
      expect(by_team[rules27_team.id]["first_cost"]).to eq(9)
    end

    it "CSV のコスト列が、シーズンあり（現在日の版）・なし（行の作成日の版）で数えられる" do
      rules27_team = team_with_season(CostVersionHelper::RULES27_DAY)
      add_member(rules27_team, first_since: Date.new(2026, 4, 1))
      no_season = create(:team, is_active: true)
      before_boundary = add_member(no_season, at: CostVersionHelper::JST_BOUNDARY_UTC - 1)
      at_boundary = add_member(no_season, at: CostVersionHelper::JST_BOUNDARY_UTC)

      get "/api/v1/commissioner/dashboard/roster_status.csv"

      rows = CSV.parse(response.body.delete("\uFEFF"), headers: true)
      costs = rows.group_by { |r| r["チーム名"] }.transform_values { |rs| rs.map { |r| r["コスト"].to_i } }
      expect(costs[rules27_team.name]).to eq([ 9 ])
      expect(costs[no_season.name].sort).to eq([ 4, 9 ])
      expect([ before_boundary, at_boundary ]).to all(be_persisted)
    end
  end
end
