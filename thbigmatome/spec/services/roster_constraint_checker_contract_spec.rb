require "rails_helper"

# Test Basis: context/thbig-dugout-2027-contract-switch-design.md §6.4.1（切り替え前の契約が残った時の印）。
# 違反の種類 contract_not_selectable は差分の検査（new_violations / violations_from）と画面の印（current_contract_violations）にだけ出す。
# 書いた時点そのものの絶対の検査（point_violations）には出さない（残った契約が、ほかの選手の昇降格を止めないため）。
RSpec.describe RosterConstraintChecker, "選べない契約の印" do
  let(:team) { create(:team) }
  let!(:season) { build_season_with_boundary(team) }
  let!(:cost) { create(:cost, start_date: Date.new(2020, 1, 1), end_date: nil) }
  let(:checker) { described_class.new(team: team, season: season, cost_list: cost) }
  let(:legacy_day) { ContractSwitchHelper::BOUNDARY - 1 }
  let(:rules27_day) { ContractSwitchHelper::BOUNDARY }

  def kinds(violations)
    violations.map(&:kind)
  end

  context "2 枚持ちの通常契約が残っている（2 軍の選手も対象）" do
    let!(:player_set) { two_card_player }
    let!(:tm) { create(:team_membership, team: team, player: player_set[0], player_card: player_set[1], selected_cost_type: "normal_cost", squad: "second") }
    let(:state) { RosterState.new(team) }

    it "2027 の時点では印が出る（種類・選手・日付つき）" do
      violations = checker.current_contract_violations(state, rules27_day)

      expect(violations.map { |v| [ v.kind, v.player_id, v.date ] }).to eq([ [ "contract_not_selectable", player_set[0].id, rules27_day ] ])
    end

    it "legacy の時点では印が出ない（現在日の前日）" do
      expect(checker.current_contract_violations(state, legacy_day)).to be_empty
    end

    it "書いた時点そのものの絶対の検査 point_violations には出ない" do
      expect(kinds(checker.point_violations(state, rules27_day, "pre_game"))).not_to include("contract_not_selectable")
    end

    it "二刀流へ直すと印が消える" do
      tm.update_columns(selected_cost_type: "two_way_cost")

      expect(checker.current_contract_violations(RosterState.new(team), rules27_day)).to be_empty
    end

    it "差分の検査（violations_from）には、2027 の各時点の違反として出る" do
      violations = checker.violations_from(state, [ legacy_day, "pre_game" ])

      expect(violations.select { |v| v.kind == "contract_not_selectable" }.map(&:date).uniq.min).to eq(rules27_day)
    end
  end

  it "ハチナイの二刀流選手の通常契約・1 種類のカードの選手の通常契約は印を出さない" do
    hachinai = create(:player, number: "10")
    create(:team_membership, team: team, player: hachinai, player_card: pitcher_card(hachinai, set: hachinai_set), selected_cost_type: "normal_cost")
    one_card = create(:player)
    create(:team_membership, team: team, player: one_card, player_card: pitcher_card(one_card), selected_cost_type: "normal_cost")

    expect(checker.current_contract_violations(RosterState.new(team), rules27_day)).to be_empty
  end
end
