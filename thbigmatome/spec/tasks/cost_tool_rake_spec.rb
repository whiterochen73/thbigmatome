require "rails_helper"
require "rake"

# Test Basis: context/thbig-team-builder-design.md §4.1（rake cost_tool:export と環境変数、終了コードと最後の行）。
RSpec.describe "cost_tool:export", :cost_tool do
  before(:all) do
    Rake.application.rake_require("tasks/cost_tool", [ Rails.root.join("lib").to_s ]) unless Rake::Task.task_defined?("cost_tool:export")
    Rake::Task.define_task(:environment) unless Rake::Task.task_defined?(:environment)
  end

  around do |example|
    keys = %w[COST_TOOL_OUT DUGOUT_VERSION COST_TOOL_IMAGES COST_TOOL_HAVE]
    old = keys.to_h { |k| [ k, ENV[k] ] }
    keys.each { |k| ENV.delete(k) }
    example.run
  ensure
    old.each { |k, v| ENV[k] = v }
  end

  def run_task
    task = Rake::Task["cost_tool:export"]
    task.reenable
    status = 0
    original = $stdout
    $stdout = output = StringIO.new
    begin
      task.invoke
    rescue SystemExit => e
      status = e.status
    ensure
      $stdout = original
    end
    [ status, output.string ]
  end

  it "指定が無ければ終了コード 1 と理由を全部出す" do
    status, out = run_task
    expect(status).to eq(1)
    expect(out).to include("EXPORT NG: COST_TOOL_OUT", "EXPORT NG: DUGOUT_VERSION")
  end

  it "カードが 0 件なら終了コード 1 と EXPORT NG で、何も書かない" do
    cost_tool_setup
    Dir.mktmpdir do |dir|
      ENV["COST_TOOL_OUT"] = dir
      ENV["DUGOUT_VERSION"] = "v-test"
      status, out = run_task
      expect(status).to eq(1)
      expect(out).to include("EXPORT NG: 書き出すカードが 0 件")
      expect(Dir.children(dir)).to be_empty
    end
  end

  it "取り込んだままのデータで書き出せれば終了コード 0 と EXPORT OK" do
    cost_tool_setup
    # rake は db/import/player_cards.csv を読むので、CSV にある card_seq のカードを 1 枚置く
    player = create(:player)
    cost_tool_card(player, :annual, seq: 1)
    cost_row(player, normal_cost: 5)
    Dir.mktmpdir do |dir|
      ENV["COST_TOOL_OUT"] = dir
      ENV["DUGOUT_VERSION"] = "v-test"
      status, out = run_task
      expect([ status, out.lines.last.chomp ]).to eq([ 0, "EXPORT OK entries=1 cards=1 new_images=1 no_cost=0" ])
    end
  end
end
