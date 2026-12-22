require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md C-11・D-1・CV-R04。
# シーズンの無いチームの合計コスト（上限 200）は、所属の行ごとに created_at（日本時間）の版で数える。
RSpec.describe Team, "#validate_team_total_cost（コスト表の版）" do
  let(:team) { create(:team) }
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }

  def member(at:, old:, new:, **attrs)
    player = create(:player)
    create_player_costs(player, old_cost, new_cost, old: { normal_cost: old }, new: { normal_cost: new })
    travel_to(at) { create(:team_membership, team: team, player: player, **attrs) }
  end

  it "CV-R04: 旧版の行（12/18 23:59:59 JST）は旧版、新版の行（12/19 0:00:00 JST）は新版の値で合計する（混在）" do
    member(at: CostVersionHelper::JST_BOUNDARY_UTC - 1, old: 150, new: 500)
    member(at: CostVersionHelper::JST_BOUNDARY_UTC, old: 500, new: 50)

    expect(team.validate_team_total_cost).to be(true) # 150 + 50 = 200（境の 200 は通る）
  end

  it "合計が 201 になると止まる（境の 200/201）" do
    member(at: CostVersionHelper::JST_BOUNDARY_UTC - 1, old: 150, new: 500)
    member(at: CostVersionHelper::JST_BOUNDARY_UTC, old: 500, new: 51)

    expect(team.validate_team_total_cost).to be(false)
    expect(team.errors.full_messages.join).to include("201")
  end

  it "コスト除外の行は、新版の行でも合計に数えない" do
    member(at: CostVersionHelper::JST_BOUNDARY_UTC - 1, old: 150, new: 500)
    member(at: CostVersionHelper::JST_BOUNDARY_UTC, old: 500, new: 500, excluded_from_team_total: true)

    expect(team.validate_team_total_cost).to be(true)
  end

  it "resolver を渡せる（同じ resolver で全行を数える）" do
    member(at: CostVersionHelper::JST_BOUNDARY_UTC, old: 500, new: 201)

    expect(team.validate_team_total_cost(CostVersionResolver.new)).to be(false)
  end

  it "§1.2 末・§8 末: 実際の RosterState#view が作り直した行は created_at を持たない。resolver に渡すと今の時刻の版になり、DB の行の created_at の版と食い違う" do
    season_team = create(:team)
    season = build_cost_version_season(season_team)
    player = create(:player)
    create_player_costs(player, old_cost, new_cost, old: { normal_cost: 4, pitcher_only_cost: 4 }, new: { normal_cost: 9, pitcher_only_cost: 9 })
    row = nil
    travel_to(CostVersionHelper::JST_BOUNDARY_UTC - 1) { row = create(:team_membership, team: season_team, player: player, selected_cost_type: "normal_cost") }
    create(:team_membership_change, team_membership: row, season: season, kind: "join", effective_on: Date.new(2026, 4, 1))
    create(:team_membership_change, team_membership: row, season: season, kind: "contract", effective_on: CostVersionHelper::LEGACY_DAY,
                                    selected_cost_type: "pitcher_only_cost")
    state = RosterState.new(season_team)
    entry = state.at(CostVersionHelper::LEGACY_DAY).fetch(row.id)

    view = state.view(state.memberships.find { |m| m.id == row.id }, entry)

    expect(view.selected_cost_type).to eq("pitcher_only_cost")
    expect(view.created_at).to be_nil # 作り直した view は created_at を持たない（呼び手は DB の行の created_at を渡す）
    resolver = CostVersionResolver.new
    expect(resolver.for_created_at(row.created_at)).to eq(old_cost)
    travel_to(Time.utc(2027, 1, 1)) { expect(resolver.for_created_at(view.created_at)).to eq(new_cost) } # nil は今の時刻（新版の開始日以降）
  end
end
