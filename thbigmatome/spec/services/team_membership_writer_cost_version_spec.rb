require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md §3.1・§3.2・CV-INV05・CV-R07（C-02・C-03）。
# 保存の検査は、各時点をその日付の日程の行の版で数える。5/1 は legacy の行（旧版）、5/2 は 2027 の行（新版）。
# 1軍 25 人。選手のコスト: 通常契約は旧版・新版とも 4。投手専念契約は旧版 4・新版 20（1 人が切り替わると新版の合計は 24 * 4 + 20 = 116 > 114）。
RSpec.describe TeamMembershipWriter, "コスト表の版" do
  let(:team) { create(:team) }
  let!(:season) { build_cost_version_season(team) }
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }

  let!(:players) do
    Array.new(25) do
      player = create(:player)
      create_player_costs(player, old_cost, new_cost, old: { normal_cost: 4, pitcher_only_cost: 4 }, new: { normal_cost: 4, pitcher_only_cost: 20 })
      create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.new(2026, 4, 1))
      player
    end
  end

  def desired(switch_first: true)
    players.each_with_index.map do |player, i|
      { player_id: player.id, selected_cost_type: (switch_first && i.zero? ? "pitcher_only_cost" : "normal_cost"),
        excluded_from_team_total: false, display_name: nil, player_card_id: nil }
    end
  end

  def write(date, commissioner: false, switch_first: true, **opts)
    described_class.new(team: team, user: nil, commissioner: commissioner, **opts).update!(desired(switch_first: switch_first), date: date)
  end

  it "CV-INV05: 旧版の日（5/1）に書いた契約の切り替えで、後の時点（5/2・新版）だけが 1軍コスト超過になり、保存が止まる" do
    expect { write(CostVersionHelper::LEGACY_DAY) }.to raise_error(described_class::Rejected) { |e|
      expect(e.violations.map(&:kind)).to include("first_squad_cost")
      expect(e.violations.map(&:date).uniq).to eq([ CostVersionHelper::RULES27_DAY ])
      expect(e.message).to include(CostVersionHelper::RULES27_DAY.to_s)
    }
    expect(team.team_memberships.reload.map(&:selected_cost_type).uniq).to eq([ "normal_cost" ])
  end

  it "CV-INV05: コミッショナーは同じ超過を警告つきで保存でき、警告は新版の日付を指す" do
    result = write(CostVersionHelper::LEGACY_DAY, commissioner: true)

    expect(result.warnings.join("\n")).to include(CostVersionHelper::RULES27_DAY.to_s)
    expect(result.warnings.join("\n")).to include("上限（114）")
    expect(result.warnings.join("\n")).not_to include(CostVersionHelper::LEGACY_DAY.to_s)
  end

  it "CV-INV05: 書いた時点が新版の日（5/2）なら、その時点そのものが新版で数えられて止まる" do
    expect { write(CostVersionHelper::RULES27_DAY) }.to raise_error(described_class::Rejected) { |e|
      expect(e.violations.map(&:date)).to all(eq(CostVersionHelper::RULES27_DAY))
    }
  end

  it "CV-INV05: 契約を切り替えなければ、どの日付でも超過は出ない（保存の前後を同じ版で比べる）" do
    expect { write(CostVersionHelper::LEGACY_DAY, switch_first: false) }.not_to raise_error
    expect { write(CostVersionHelper::RULES27_DAY, switch_first: false) }.not_to raise_error
  end

  describe "チーム全体のコスト 200（CV-R07）" do
    # 通常契約を新版で 9 にして、25 人で 225 にする（1軍の上限 114 も超えるが、team_total_cost の有無を kind で見る）
    before do
      CostPlayer.where(cost: new_cost).update_all(normal_cost: 9)
      CostPlayer.where(cost: old_cost).update_all(normal_cost: 6) # 旧版は 150
    end

    it "check_team_total: true なら、書いた時点（新版の 5/2）で合計 225 が team_total_cost の違反になる" do
      expect { write(CostVersionHelper::RULES27_DAY, switch_first: false, check_team_total: true) }.to raise_error(described_class::Rejected) { |e|
        expect(e.violations.map(&:kind)).to include("team_total_cost")
        expect(e.violations.find { |v| v.kind == "team_total_cost" }.date).to eq(CostVersionHelper::RULES27_DAY)
      }
    end

    it "check_team_total: true でも、旧版の日（5/1）の合計 150 は通る" do
      # 5/2 は新版で 225 だが、保存前から超えている（悪化していない）ので、後の時点では新たな違反にならない
      expect { write(CostVersionHelper::LEGACY_DAY, switch_first: false, check_team_total: true) }.not_to raise_error
    end

    it "check_team_total を省く（既定 false）と、新版の 225 でも team_total_cost は検査しない" do
      result = write(CostVersionHelper::RULES27_DAY, switch_first: false, commissioner: true)

      expect(result.warnings.join("\n")).not_to include("チーム全体")
    end

    it "CV-R07: コミッショナーは team_total_cost を警告で受け、新版の合計 225 が文面に入る" do
      result = write(CostVersionHelper::RULES27_DAY, switch_first: false, commissioner: true, check_team_total: true)

      expect(result.warnings.join("\n")).to include("225")
    end
  end

  describe "記録の削除（check_deletion!）は、チーム全体 200 を時点の版で検査する（C-03）" do
    # 25 人目だけ新版で 20、ほかは 8（25 人で 212 > 200、24 人なら 192）。旧版は全員 4
    before do
      CostPlayer.where(cost: new_cost).update_all(normal_cost: 8)
      CostPlayer.where(cost: new_cost, player_id: players.last.id).update_all(normal_cost: 20)
    end

    it "放出の記録を消して 25 人に戻すと、新版の日（5/2）に合計 212 の新たな違反が出て、コミッショナー以外は止まる" do
      write_without_last = players[0...-1].map { |p| { player_id: p.id, selected_cost_type: "normal_cost", excluded_from_team_total: false, display_name: nil, player_card_id: nil } }
      described_class.new(team: team, user: nil, commissioner: true).update!(write_without_last, date: CostVersionHelper::LEGACY_DAY)
      release = TeamMembershipChange.where(kind: "release").order(:id).last

      expect { described_class.new(team: team, user: nil, commissioner: false).destroy!(release) }.to raise_error(described_class::Rejected) { |e|
        found = e.violations.find { |v| v.kind == "team_total_cost" }
        expect(found.date).to eq(CostVersionHelper::RULES27_DAY)
        expect(found.severity).to eq(212 - 200)
      }
      expect(TeamMembershipChange.where(id: release.id)).to exist
    end
  end
end
