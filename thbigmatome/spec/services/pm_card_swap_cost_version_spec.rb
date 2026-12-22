require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md C-05・D-5・CV-R05。
# 付け替えの plan の cost_before / cost_after は、シーズンありなら基準日（DATE 省略は現在日）の日程の行の版、シーズンなしなら行の作成日の版で数える。
RSpec.describe PmCardSwap, "コスト表の版" do
  let!(:pm2026) { create(:card_set, name: "PM2026", set_type: "pm2026", is_current: false) }
  let!(:pm2027) { create(:card_set, name: "PM2027", set_type: "pm2027", is_current: true) }
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }

  def membership_for(team, at: nil)
    player = create(:player)
    create_player_costs(player, old_cost, new_cost, old: { normal_cost: 4 }, new: { normal_cost: 9 })
    old = create(:player_card, player: player, card_set: pm2026, card_type: "batter")
    create(:player_card, player: player, card_set: pm2027, card_type: "batter")
    pm2026.update_column(:is_current, true)
    tm = nil
    block = -> { tm = create(:team_membership, team: team, player: player, player_card: old) }
    at ? travel_to(at, &block) : block.call
    pm2026.update_column(:is_current, false)
    tm
  end

  def row_for(tm, **opts) = described_class.new(**opts).plan.find { |r| r.membership_id == tm.id }

  context "シーズンのあるチーム" do
    let(:team) { create(:team) }
    let!(:season) { build_cost_version_season(team) }

    it "C-05: DATE を指定すれば、その日の日程の行の版で cost_before・cost_after を数える（5/1 旧版、5/2 新版）" do
      tm = membership_for(team)

      legacy = row_for(tm, date: CostVersionHelper::LEGACY_DAY)
      rules27 = row_for(tm, date: CostVersionHelper::RULES27_DAY)

      expect([ legacy.cost_before, legacy.cost_after ]).to eq([ 4, 4 ])
      expect([ rules27.cost_before, rules27.cost_after ]).to eq([ 9, 9 ])
    end

    it "C-05: DATE を省くとシーズンの現在日の版（作成日は見ない。現在日 5/1 なら旧版、5/2 なら新版）" do
      tm = membership_for(team, at: Time.utc(2027, 1, 1))
      pin_current_date(season, CostVersionHelper::LEGACY_DAY)
      expect(row_for(tm).cost_before).to eq(4)

      pin_current_date(season, CostVersionHelper::RULES27_DAY)
      expect(row_for(tm).cost_before).to eq(9)
    end

    it "C-05: 複数のチーム（現在日が別の版）を 1 回の plan で、チームごとの現在日の版で数える" do
      other_team = create(:team)
      other_season = build_cost_version_season(other_team)
      pin_current_date(season, CostVersionHelper::LEGACY_DAY)
      pin_current_date(other_season, CostVersionHelper::RULES27_DAY)
      tm = membership_for(team)
      other_tm = membership_for(other_team)

      rows = described_class.new.plan.index_by(&:membership_id)

      expect(rows[tm.id].cost_before).to eq(4)
      expect(rows[other_tm.id].cost_before).to eq(9)
    end
  end

  context "シーズンの無いチーム（D-5）" do
    let(:team) { create(:team) }

    it "行の作成日の版で数える（日本時間 12/18 23:59:59 は旧版、12/19 0:00:00 は新版）" do
      before_boundary = membership_for(team, at: CostVersionHelper::JST_BOUNDARY_UTC - 1)
      at_boundary = membership_for(team, at: CostVersionHelper::JST_BOUNDARY_UTC)

      rows = described_class.new.plan.index_by(&:membership_id)

      expect([ rows[before_boundary.id].cost_before, rows[before_boundary.id].cost_after ]).to eq([ 4, 4 ])
      expect([ rows[at_boundary.id].cost_before, rows[at_boundary.id].cost_after ]).to eq([ 9, 9 ])
    end
  end
end
