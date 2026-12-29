require "rails_helper"

# cmd_3103: カードに専用のコスト行がある時は、その行の中で値を選び、選手の行の値を混ぜない。
# 例: 泉田 京香(星港)（PM2027）は専用行が normal=6、選手の行は pitcher_only=3・fielder_only=7・two_way=9。
RSpec.describe TeamMembership, "#selected_cost_value（カード専用のコスト行）" do
  let(:cost) { create(:cost, start_date: Date.new(2026, 12, 1), end_date: nil) }
  let(:hachinai) { create(:card_set, year: 2026, set_type: "hachinai61", name: "hachinai6.1") }
  let(:pm) { create(:card_set, year: 2027, set_type: "pm2027", name: "PM2027") }
  # 背番号 39 以下でハチナイ 6.1 のカードを持つ＝ハチナイ二刀流
  let(:player) { create(:player, name: "泉田 京香", number: "21") }
  let!(:year_fielder) { create(:player_card, player: player, card_set: hachinai, card_type: "batter", is_pitcher: false) }
  let!(:year_pitcher) { create(:player_card, player: player, card_set: hachinai, card_type: "pitcher", is_pitcher: true) }
  let!(:pm_card) { create(:player_card, player: player, card_set: pm, card_type: "batter", is_pitcher: false) }
  let!(:base_row) do
    create(:cost_player, cost: cost, player: player, normal_cost: nil, pitcher_only_cost: 3, fielder_only_cost: 7, two_way_cost: 9)
  end

  def card_row(card, **values)
    create(:cost_player, cost: cost, player: player, player_card: card, **{ normal_cost: nil }.merge(values))
  end

  def value(card, type, surcharge: 0, owner: player)
    tm = TeamMembership.new(player: Player.find(owner.id), player_card: card, selected_cost_type: type)
    tm.cost_surcharge = surcharge
    tm.selected_cost_value(cost)
  end

  describe "専用行に通常の値だけがある" do
    before { card_row(pm_card, normal_cost: 6) }

    %w[normal_cost pitcher_only_cost fielder_only_cost two_way_cost relief_only_cost].each do |type|
      it "#{type}の契約でも専用行の 6" do
        expect(value(pm_card, type)).to eq(6)
      end
    end

    it "オープナーの +1 は専用行の値に足す" do
      expect(value(pm_card, "normal_cost", surcharge: 1)).to eq(7)
    end
  end

  describe "専用行に専任の値もある" do
    before { card_row(pm_card, normal_cost: 6, pitcher_only_cost: 2, fielder_only_cost: 5, two_way_cost: 8) }

    it "契約の種類の値を専用行から引く" do
      expect(value(pm_card, "pitcher_only_cost")).to eq(2)
      expect(value(pm_card, "fielder_only_cost")).to eq(5)
      expect(value(pm_card, "two_way_cost")).to eq(8)
    end

    it "野手カードの通常契約は、今までの種類の順で専用行の野手の値" do
      expect(value(pm_card, "normal_cost")).to eq(5)
    end

    it "専用行に無い中継ぎは、専用行の通常の値" do
      expect(value(pm_card, "relief_only_cost")).to eq(6)
    end
  end

  describe "専用行の値が全部空" do
    before { card_row(pm_card) }

    it "専用行が無いのと同じで、選手の行の値" do
      expect(value(pm_card, "normal_cost")).to eq(7)
      expect(value(pm_card, "pitcher_only_cost")).to eq(3)
    end
  end

  describe "専用行が無い（年度版の泉田 京香は今までどおり）" do
    before { card_row(pm_card, normal_cost: 6) }

    it "野手カードは野手専任の 7、投手カードの投手専任は 3、二刀流は 9" do
      expect(value(year_fielder, "normal_cost")).to eq(7)
      expect(value(year_fielder, "fielder_only_cost")).to eq(7)
      expect(value(year_pitcher, "normal_cost")).to eq(3)
      expect(value(year_pitcher, "pitcher_only_cost")).to eq(3)
      expect(value(year_pitcher, "two_way_cost")).to eq(9)
    end

    it "選手の行にも値が無ければ 0 で、+1 も足さない" do
      expect(value(year_fielder, "relief_only_cost", surcharge: 1)).to eq(0)
    end
  end

  describe "二刀流でない選手" do
    let(:other) { create(:player, name: "東方の人", number: "99") }
    let(:card) { create(:player_card, player: other, card_set: pm, card_type: "pitcher", is_pitcher: true) }

    before do
      create(:cost_player, cost: cost, player: other, normal_cost: 8, relief_only_cost: 4, fielder_only_cost: 3)
      create(:cost_player, cost: cost, player: other, player_card: card, normal_cost: 10)
    end

    it "保存済みの契約の種類が専用行に無ければ、選手の行でなく専用行の通常の値" do
      expect(value(card, "relief_only_cost", owner: other)).to eq(10)
      expect(value(card, "fielder_only_cost", owner: other)).to eq(10)
    end

    it "専用行に契約の種類も通常も無い時（画面で直した行）は、0 にせず専用行にある値" do
      CostPlayer.where(player_card_id: card.id).update_all(normal_cost: nil, two_way_cost: 12)

      expect(value(card, "normal_cost", owner: other)).to eq(12)
    end

    it "cost_value_or_nil も専用行の中だけで引く（フィールドコストの判定が使う）" do
      loaded = Player.find(other.id)
      expect(loaded.cost_value_or_nil("fielder_only_cost", cost, exact_player_card_id: card.id)).to be_nil
      expect(loaded.cost_value_or_nil("normal_cost", cost, exact_player_card_id: card.id)).to eq(10)
    end
  end

  describe "コスト改定が複数ある" do
    let(:old_cost) { create(:cost, start_date: Date.new(2025, 12, 1), end_date: Date.new(2026, 11, 30)) }

    before do
      card_row(pm_card, normal_cost: 6)
      create(:cost_player, cost: old_cost, player: player, normal_cost: nil, fielder_only_cost: 4)
    end

    it "専用行の有無は改定ごとに見る" do
      tm = TeamMembership.new(player: Player.find(player.id), player_card: pm_card, selected_cost_type: "normal_cost")
      expect(tm.selected_cost_value(old_cost)).to eq(4)
      expect(tm.selected_cost_value(cost)).to eq(6)
    end
  end
end
