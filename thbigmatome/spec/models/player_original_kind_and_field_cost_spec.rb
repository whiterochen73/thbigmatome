require "rails_helper"

# Test Basis: context/thbig-team-builder-design.md §4.3（野手コストの決まりを共通のメソッドにする。Y27-INV13）・§4.4（区分は pm・ap・kanso か空）。
RSpec.describe "PlayerCard#original_kind と Player#field_role_and_cost" do
  it "区分は pm・ap・kanso と空だけを受け付ける" do
    card = create(:player_card)
    [ nil, "pm", "ap", "kanso" ].each { |v| card.original_kind = v; expect(card).to be_valid }
    [ "", "PM", "other" ].each { |v| card.original_kind = v; expect(card).not_to be_valid }
  end

  describe "field_role_and_cost" do
    let(:cost) { create(:cost) }
    let(:player) { create(:player) }
    let(:card) { create(:player_card, player: player) }

    def defense(position) = card.player_card_defenses.create!(position: position, range_value: 3, error_rank: "B")
    def row(**values) = create(:cost_player, cost: cost, player: player, **{ normal_cost: nil }.merge(values))

    it "野手専任の値があれば、主な位置が投手でも fielder でその値" do
      defense("P")
      row(fielder_only_cost: 4, normal_cost: 9)
      expect(player.field_role_and_cost(card, cost)).to eq([ "fielder", 4 ])
    end

    it "野手専任が無く主な位置が投手なら pitcher で値なし" do
      defense("P")
      row(normal_cost: 9)
      expect(player.field_role_and_cost(card, cost)).to eq([ "pitcher", nil ])
    end

    it "それ以外は通常の値。カードが無くても同じ" do
      defense("SS")
      row(normal_cost: 7)
      expect(player.field_role_and_cost(card, cost)).to eq([ "fielder", 7 ])
      expect(player.field_role_and_cost(nil, cost)).to eq([ "fielder", 7 ])
    end

    it "コストの行が無ければ fielder で値なし" do
      expect(player.field_role_and_cost(card, cost)).to eq([ "fielder", nil ])
    end
  end
end
