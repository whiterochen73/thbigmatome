require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md §3.1・CV-INV05・CV-R06・CV-R07（C-02）。
# 検査の時点ごとに、その日付の日程の行の rules_year の版でコストを数える。5/1 は legacy の行（旧版）、5/2 は 2027 の行（新版）。
# 1軍 25 人（上限 114）。旧版は 1 人 4（合計 100 = 上限内）、新版は 1 人 9（合計 225 = 上限超過・チーム全体 200 も超過）。
RSpec.describe RosterConstraintChecker, "コスト表の版" do
  let(:team) { create(:team) }
  let!(:season) { build_cost_version_season(team) }
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }

  let!(:memberships) do
    Array.new(25) do
      player = create(:player)
      create_player_costs(player, old_cost, new_cost, old: { normal_cost: 4 }, new: { normal_cost: 9 })
      create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.new(2026, 4, 1))
    end
  end
  let(:state) { RosterState.new(team) }

  def kinds(violations) = violations.map(&:kind)

  it "CV-INV05: 同じ所属・同じ契約が、5/1 は旧版で上限内、5/2 は新版で 1軍コスト超過になる（使い回しの鍵に版が入る）" do
    checker = described_class.new(team: team, season: season)

    on_legacy = checker.point_violations(state, CostVersionHelper::LEGACY_DAY, "pre_game")
    on_rules27 = checker.point_violations(state, CostVersionHelper::RULES27_DAY, "pre_game")
    again_legacy = checker.point_violations(state, CostVersionHelper::LEGACY_DAY, "pre_game")

    expect(kinds(on_legacy)).not_to include("first_squad_cost")
    expect(kinds(on_rules27)).to include("first_squad_cost")
    expect(on_rules27.find { |v| v.kind == "first_squad_cost" }.severity).to eq(225 - 114)
    expect(kinds(again_legacy)).not_to include("first_squad_cost") # 5/2 の結果が 5/1 に使い回されない
  end

  it "CV-R06: 日程の行が無い日付は legacy の版（旧版）で数える" do
    checker = described_class.new(team: team, season: season)

    expect(kinds(checker.point_violations(state, Date.new(2026, 5, 10), "pre_game"))).not_to include("first_squad_cost")
    expect(kinds(checker.point_violations(state, Date.new(2020, 1, 1), "pre_game"))).not_to include("first_squad_cost")
  end

  it "CV-INV05: violations_from が切り替えの日をまたぐ時、超過は新版の日（5/2）にだけ付く" do
    checker = described_class.new(team: team, season: season)

    found = checker.violations_from(state, [ CostVersionHelper::LEGACY_DAY, "pre_game" ]).select { |v| v.kind == "first_squad_cost" }

    expect(found.map(&:date)).to eq([ CostVersionHelper::RULES27_DAY ])
  end

  it "CV-INV03: 実際の日付（日程の日付が新版の start_date より前でも）ではなく日程の行のルールの年で決める" do
    expect(CostVersionHelper::RULES27_DAY).to be < CostVersionHelper::NEW_COST_START
    checker = described_class.new(team: team, season: season)

    expect(kinds(checker.point_violations(state, CostVersionHelper::RULES27_DAY, "pre_game"))).to include("first_squad_cost")
  end

  describe "チーム全体のコスト（CV-R07）" do
    it "check_team_total: true なら、5/1 は旧版の合計 100 で通り、5/2 は新版の合計 225 で超過する" do
      checker = described_class.new(team: team, season: season, check_team_total: true)

      expect(checker.team_total_violations(state, CostVersionHelper::LEGACY_DAY, "pre_game")).to be_empty
      found = checker.team_total_violations(state, CostVersionHelper::RULES27_DAY, "pre_game")
      expect(found.map(&:kind)).to eq([ "team_total_cost" ])
      expect(found.first.severity).to eq(225 - 200)
      expect(kinds(checker.point_violations(state, CostVersionHelper::RULES27_DAY, "pre_game"))).to include("team_total_cost")
      expect(kinds(checker.point_violations(state, CostVersionHelper::LEGACY_DAY, "pre_game"))).not_to include("team_total_cost")
    end

    it "check_team_total を省くと（既定 false）チーム全体は検査しない" do
      checker = described_class.new(team: team, season: season)

      expect(checker.team_total_violations(state, CostVersionHelper::RULES27_DAY, "pre_game")).to be_empty
      expect(kinds(checker.point_violations(state, CostVersionHelper::RULES27_DAY, "pre_game"))).not_to include("team_total_cost")
    end

    it "コスト除外の選手は、新版でも合計に数えない" do
      memberships.first(10).each { |tm| tm.update!(excluded_from_team_total: true) }
      checker = described_class.new(team: team, season: season, check_team_total: true)

      # 15 人 × 9 = 135
      expect(checker.team_total_violations(RosterState.new(team), CostVersionHelper::RULES27_DAY, "pre_game")).to be_empty
    end
  end

  describe "版が 1 つも無い（CV-INV07）" do
    it "コストは 0 として数え、超過は出ない" do
      Cost.destroy_all
      checker = described_class.new(team: team, season: season, check_team_total: true)

      expect(kinds(checker.point_violations(RosterState.new(team), CostVersionHelper::RULES27_DAY, "pre_game"))).not_to include("first_squad_cost", "team_total_cost")
    end
  end
end
