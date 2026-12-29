require "rails_helper"

# Test Basis: context/thbig-dugout-2027-contract-switch-design.md §6.2（選べる契約）・Operator の決定 2026-12-11 の 3・4
# （東方の 2 枚持ちだけが対象。ハチナイの二刀流選手は対象外。千亦・ハルヒは PM 以外のカードで登録している時だけ自動で二刀流）
RSpec.describe Player, "2027 の選べる契約" do
  let(:legacy) { RuleSet.for_year(nil) }
  let(:rules27) { RuleSet.for_year(2027) }

  def reload_player(player)
    described_class.includes(player_cards: :card_set).find(player.id)
  end

  describe "#available_cost_types_at" do
    it "legacy の時点は今の選べる契約のまま（通常を含む）" do
      player, = two_card_player
      player = reload_player(player)

      expect(player.available_cost_types_at(legacy)).to eq(player.available_cost_types)
      expect(player.available_cost_types_at(legacy)).to include("normal_cost")
    end

    it "2027 の時点は、2 枚持ちから通常を外し、投手専念・野手専念・二刀流を残す" do
      player, = two_card_player
      types = reload_player(player).available_cost_types_at(rules27)

      expect(types).not_to include("normal_cost")
      expect(types).to include("pitcher_only_cost", "fielder_only_cost", "two_way_cost")
    end

    it "2027 の時点でも、カードが 1 種類の選手は通常を選べる（呼び名だけが変わる）" do
      player = create(:player)
      fielder_card(player)

      # id が SPECIAL_PITCHER_FIELDER_PLAYER_IDS に当たると投手専念・野手専念が付くので、二刀流が無いことと通常があることだけを見る
      types = reload_player(player).available_cost_types_at(rules27)
      expect(types).to include("normal_cost")
      expect(types).not_to include("two_way_cost")
    end

    it "2027 の時点でも、スラッシュの投手は中継ぎ契約を選べる（今と同じ）" do
      player = create(:player)
      pitcher_card(player, is_dual_wielder: true)

      expect(reload_player(player).available_cost_types_at(rules27)).to include("normal_cost", "relief_only_cost")
    end

    it "ハチナイの二刀流選手は 2027 の時点も今の選べる契約のまま（対象外）" do
      player = create(:player, number: "10")
      pitcher_card(player, set: hachinai_set)
      player = reload_player(player)

      expect(player.hachinai_two_way?).to be(true)
      expect(player.available_cost_types_at(rules27)).to eq(player.available_cost_types)
      expect(player.available_cost_types_at(rules27)).not_to include("normal_cost")
    end

    it "千亦・ハルヒは PM 以外のカードで登録していれば二刀流のみ" do
      chimata = create(:player, name: "天弓 千亦")
      card = fielder_card(chimata)
      haruhi = create(:player, name: "涼宮 ハルヒ")
      haruhi_card = pitcher_card(haruhi, set: hachinai_set)

      expect(reload_player(chimata).available_cost_types_at(rules27, card)).to eq(%w[two_way_cost])
      expect(reload_player(haruhi).available_cost_types_at(rules27, haruhi_card)).to eq(%w[two_way_cost])
      expect(reload_player(chimata).available_cost_types_at(legacy, card)).to include("normal_cost")
    end

    # Test Basis: cmd_3104（Operator 2026-12-29「二刀流12のみであっている。」）。時点を持たない選べる契約（選手追加の画面・コストの管理画面が使う）にも二刀流が要る
    it "ハルヒは投手と野手の組が無くても、選べる契約に二刀流がある（投手専念・野手専念は増えない）" do
      haruhi = create(:player, name: "涼宮 ハルヒ", number: "46")
      card = pitcher_card(haruhi, set: hachinai_set)
      player = reload_player(haruhi)

      expect(player.hachinai_two_way?).to be(false)
      expect(player.available_cost_types).to include("normal_cost", "two_way_cost")
      expect(player.available_cost_types).not_to include("pitcher_only_cost", "fielder_only_cost")
      expect(player.available_cost_types_at(legacy, card)).not_to include("two_way_cost")
      expect(player.available_cost_types_at(rules27, card)).to eq(%w[two_way_cost])
    end

    it "千亦・ハルヒでも PM のカードしか無ければ二刀流は増えない" do
      haruhi = create(:player, name: "涼宮 ハルヒ")
      pm_card = fielder_card(haruhi, set: pm_set)
      player = reload_player(haruhi)

      expect(player.available_cost_types).not_to include("two_way_cost")
    end

    it "千亦を PM のカードで登録している時は自動の二刀流にしない（通常のまま選べる）" do
      chimata = create(:player, name: "天弓 千亦")
      fielder_card(chimata)
      pm_card = fielder_card(chimata, set: pm_set)
      types = reload_player(chimata).available_cost_types_at(rules27, pm_card)

      expect(types).to include("normal_cost")
      expect(reload_player(chimata).auto_two_way_contract?(pm_card)).to be(false)
    end
  end

  describe "#contract_selectable_at?" do
    it "legacy の時点は何でも選べる（今は検査しない）" do
      player, = two_card_player

      expect(reload_player(player).contract_selectable_at?(legacy, "normal_cost")).to be(true)
    end

    it "2027 の時点の 2 枚持ちは通常契約を選べず、ほかは選べる" do
      player, = two_card_player
      player = reload_player(player)

      expect(player.contract_selectable_at?(rules27, "normal_cost")).to be(false)
      %w[pitcher_only_cost fielder_only_cost two_way_cost relief_only_cost].each do |type|
        expect(player.contract_selectable_at?(rules27, type)).to be(true)
      end
    end

    it "2027 の時点の 1 種類のカードの選手は通常契約を選べる" do
      player = create(:player)
      pitcher_card(player)

      expect(reload_player(player).contract_selectable_at?(rules27, "normal_cost")).to be(true)
    end

    it "2027 の時点の千亦は二刀流以外を選べない。PM のカードで登録していれば通常も選べる" do
      chimata = create(:player, name: "天弓 千亦")
      card = pitcher_card(chimata)
      pm_card = fielder_card(chimata, set: pm_set)
      chimata = reload_player(chimata)

      expect(chimata.contract_selectable_at?(rules27, "two_way_cost", card)).to be(true)
      expect(chimata.contract_selectable_at?(rules27, "pitcher_only_cost", card)).to be(false)
      expect(chimata.contract_selectable_at?(rules27, "normal_cost", card)).to be(false)
      expect(chimata.contract_selectable_at?(rules27, "normal_cost", pm_card)).to be(true)
    end

    it "ハチナイの二刀流選手の保存済みの通常契約は、2027 の時点でも検査しない" do
      player = create(:player, number: "10")
      pitcher_card(player, set: hachinai_set)

      expect(reload_player(player).contract_selectable_at?(rules27, "normal_cost")).to be(true)
    end

    it "PM の二刀流カード（1 枚で二刀流）で登録している 2 枚持ちは通常契約を選べる" do
      player, = two_card_player
      pm_card = fielder_card(player, set: pm_set)

      expect(reload_player(player).contract_selectable_at?(rules27, "normal_cost", pm_card)).to be(true)
    end
  end
end
