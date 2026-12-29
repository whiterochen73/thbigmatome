require "rails_helper"

# Test Basis: cmd_3108 の 4・context/thbig-team-builder-design.md §3・§4.3。二刀流だけの選手は two の 1 つで、値は今のまま
RSpec.describe CostTool::Exporter, "二刀流だけの選手の書き出し", :cost_tool do
  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  before { cost_tool_setup }

  it "投手カード 1 枚でも契約は二刀流だけになり、野手コストは通常の値" do
    player = create(:player, name: "川口 息吹", number: "7")
    card = cost_tool_card(player, :annual, pitcher: true, starter_stamina: 4, relief_stamina: 1, defenses: %w[LF P])
    cost_row(player, normal_cost: 3, two_way_cost: 3)
    out_dir = File.join(@dir, "out").tap { |d| Dir.mkdir(d) }
    log = StringIO.new

    ok = described_class.new(out_dir: out_dir, version: "v-test", csv_path: cost_tool_csv(@dir), out: log, images: "none").run

    expect(ok).to be(true), log.string
    costs = JSON.parse(File.read(File.join(out_dir, "costs/pennant.json")))["entries"]
    expect(costs.fetch(card.card_seq.to_s)).to eq("contracts" => { "two" => 3 }, "fieldCost" => 3)
  end
end
