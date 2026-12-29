require "rails_helper"

# Test Basis: context/thbig-dugout-2027-contract-switch-design.md §6.4（呼び名を返す処理）・Operator の決定 2026-12-11 の 2・3
RSpec.describe TeamMembership, "契約の呼び名" do
  let(:legacy) { RuleSet.for_year(nil) }
  let(:rules27) { RuleSet.for_year(2027) }

  def membership(player, card, cost_type)
    described_class.new(player: player, player_card: card, selected_cost_type: cost_type)
  end

  describe "#contract_kind" do
    it "legacy の時点の通常契約は normal のまま" do
      player = create(:player)
      expect(membership(player, pitcher_card(player), "normal_cost").contract_kind(legacy)).to eq(:normal)
    end

    it "2027 の時点の通常契約は、投手カードなら投手契約・野手カードなら野手契約" do
      pitcher = create(:player)
      fielder = create(:player)

      starter = pitcher_card(pitcher)
      starter.player_card_defenses.create!(position: "P", range_value: 2, error_rank: "B")
      expect(membership(pitcher, starter.reload, "normal_cost").contract_kind(rules27)).to eq(:pitcher)
      expect(membership(fielder, fielder_card(fielder), "normal_cost").contract_kind(rules27)).to eq(:fielder)
    end

    # Test Basis: cmd_3109（Operator「通常契約はなくなった」。balance_roles と同じ主な位置で決める）
    def with_position(card, position)
      card.player_card_defenses.create!(position: position, range_value: 2, error_rank: "B")
      card.reload
    end

    it "2027 の時点の通常契約は、投手カードでも主な位置が投手でなければ野手契約" do
      player = create(:player)
      card = with_position(with_position(pitcher_card(player), "OF"), "P")

      expect(membership(player, card, "normal_cost").contract_kind(rules27)).to eq(:fielder)
    end

    it "二刀流だけにする選手に残る通常契約の呼び名は、カードの種類のまま（二刀流の契約の選手は変えない）" do
      player = create(:player, name: "涼宮 ハルヒ")
      card = with_position(pitcher_card(player), "2B")

      expect(membership(player, card, "normal_cost").contract_kind(rules27)).to eq(:pitcher)
    end

    it "ハチナイ二刀流の選手の呼び名は、カードの種類のまま" do
      player = create(:player)
      card = with_position(pitcher_card(player), "SS")
      allow(player).to receive(:hachinai_two_way?).and_return(true)

      expect(membership(player, card, "normal_cost").contract_kind(rules27)).to eq(:pitcher)
    end

    it "2027 の時点でカードの無い通常契約は normal" do
      expect(membership(create(:player), nil, "normal_cost").contract_kind(rules27)).to eq(:normal)
    end

    it "通常以外の契約は、時点に依らず契約の値で決まる" do
      player = create(:player)
      card = fielder_card(player)

      { "pitcher_only_cost" => :pitcher, "fielder_only_cost" => :fielder, "relief_only_cost" => :relief, "two_way_cost" => :two_way }.each do |type, kind|
        expect(membership(player, card, type).contract_kind(rules27)).to eq(kind)
        expect(membership(player, card, type).contract_kind(legacy)).to eq(kind)
      end
    end
  end

  describe "#contract_named_2027?" do
    it "2027 の時点は 2027 の呼び名、legacy の時点は今の呼び名" do
      tm = membership(create(:player), nil, "normal_cost")

      expect(tm.contract_named_2027?(rules27)).to be(true)
      expect(tm.contract_named_2027?(legacy)).to be(false)
    end

    it "ハチナイの二刀流選手は 2027 の時点も今の呼び名のまま" do
      player = create(:player, number: "10")
      card = pitcher_card(player, set: hachinai_set)

      expect(membership(player, card, "two_way_cost").contract_named_2027?(rules27)).to be(false)
    end
  end
end
