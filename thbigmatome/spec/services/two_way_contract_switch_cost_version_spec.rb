require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md C-04（plan は各チームの切り替えの日付の日程の行の版で cost_before・cost_after を数える）。
RSpec.describe TwoWayContractSwitch, "コスト表の版" do
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }

  def two_way_member(team)
    player, pitcher, = two_card_player(name: "古明地 さとり")
    create_player_costs(player, old_cost, new_cost,
                        old: { normal_cost: 5, two_way_cost: 8 }, new: { normal_cost: 7, two_way_cost: 13 })
    create(:team_membership, team: team, player: player, player_card: pitcher, selected_cost_type: "normal_cost")
  end

  it "C-04: DATE が旧版の日（5/1）なら cost 5 → 8、新版の日（5/2）なら 7 → 13" do
    team = create(:team)
    build_cost_version_season(team)
    tm = two_way_member(team)

    legacy = described_class.new(date: CostVersionHelper::LEGACY_DAY).plan.find { |r| r.membership_id == tm.id }
    rules27 = described_class.new(date: CostVersionHelper::RULES27_DAY).plan.find { |r| r.membership_id == tm.id }

    expect([ legacy.cost_before, legacy.cost_after ]).to eq([ 5, 8 ])
    expect([ rules27.cost_before, rules27.cost_after ]).to eq([ 7, 13 ])
  end

  it "C-04: DATE を省くと、チームごとの現在日の版で数える（チーム A は旧版の日、チーム B は新版の日）" do
    team_a = create(:team)
    team_b = create(:team)
    season_a = build_cost_version_season(team_a)
    season_b = build_cost_version_season(team_b)
    pin_current_date(season_a, CostVersionHelper::LEGACY_DAY)
    pin_current_date(season_b, CostVersionHelper::RULES27_DAY)
    tm_a = two_way_member(team_a)
    tm_b = two_way_member(team_b)

    rows = described_class.new.plan.index_by(&:membership_id)

    expect(rows[tm_a.id].cost_before).to eq(5)
    expect(rows[tm_b.id].cost_before).to eq(7)
  end
end
