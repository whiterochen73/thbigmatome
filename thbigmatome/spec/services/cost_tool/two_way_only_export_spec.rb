require "rails_helper"

# Test Basis: cmd_3109 の 3（AMB-29 の訂正）。投げられるが主な位置が投手でない投手カードは、野手契約（fld）1 つで値は通常のまま
RSpec.describe CostTool::Exporter, "投げられるが野手扱いの選手の書き出し", :cost_tool do
  around do |example|
    Dir.mktmpdir do |dir|
      @dir = dir
      example.run
    end
  end

  before { cost_tool_setup }

  it "投手カード 1 枚でも主な位置が外野なら契約は野手 1 つになり、野手コストは通常の値" do
    player = create(:player, name: "川口 息吹", number: "7")
    card = cost_tool_card(player, :annual, pitcher: true, starter_stamina: 4, relief_stamina: 1, defenses: %w[LF P])
    cost_row(player, normal_cost: 3)
    out_dir = File.join(@dir, "out").tap { |d| Dir.mkdir(d) }
    log = StringIO.new

    ok = described_class.new(out_dir: out_dir, version: "v-test", csv_path: cost_tool_csv(@dir), out: log, images: "none").run

    expect(ok).to be(true), log.string
    costs = JSON.parse(File.read(File.join(out_dir, "costs/pennant.json")))["entries"]
    expect(costs.fetch(card.card_seq.to_s)).to eq("contracts" => { "fld" => 3 }, "fieldCost" => 3)
  end
end
