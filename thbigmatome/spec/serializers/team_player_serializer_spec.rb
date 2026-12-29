require "rails_helper"

RSpec.describe TeamPlayerSerializer, type: :serializer do
  let(:team) { create(:team) }
  let(:cost) { create(:cost, end_date: nil) }
  let(:hachinai_card_set) { create(:card_set, set_type: "hachinai61", series: "hachinai", name: "ハチナイ6.1") }
  let(:pm_card_set) { create(:card_set, set_type: "pm2026", series: "original", name: "PM2026") }
  let(:player) { create(:player, number: "34", series: "hachinai") }
  let!(:base_card) { create(:player_card, player: player, card_set: hachinai_card_set, card_type: "batter", is_pitcher: false) }
  let!(:variant_card) { create(:player_card, player: player, card_set: pm_card_set, card_type: "batter", is_pitcher: false, variant: "湘南") }

  subject(:serialized) do
    serializer = described_class.new(player, team: team, cost_lists: { player.id => cost })
    JSON.parse(serializer.to_json)
  end

  before do
    variant_card.player_card_defenses.create!(position: "1B", range_value: 5, error_rank: "C")
    create(:team_membership, team: team, player: player, player_card: variant_card, selected_cost_type: "fielder_only_cost")
    create(:cost_player, cost: cost, player: player, player_card_id: nil, fielder_only_cost: 4, pitcher_only_cost: 1, two_way_cost: 5)
    create(:cost_player, cost: cost, player: player, player_card_id: variant_card.id, normal_cost: nil)
  end

  it "variant rowが空でもcurrent_costはbase rowへフォールバックする" do
    expect(serialized["current_cost"]).to eq(4)
  end

  it "includes variant in player_card_info" do
    expect(serialized["player_card_info"]).to include("variant" => "湘南")
  end

  it "includes version_label in player_card_info（variant が無ければ帯の team_label）" do
    expect(serialized["player_card_info"]).to include("version_label" => "湘南")
    variant_card.update!(variant: nil, team_label: "永山")
    expect(JSON.parse(described_class.new(player, team: team, cost_lists: { player.id => cost }).to_json)["player_card_info"]).to include("version_label" => "永山")
  end
end
