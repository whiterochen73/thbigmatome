require "rails_helper"
require "rake"
require "csv"
require "tmpdir"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md §4.2（rake cost:stamp_rules_year / cost:revert_rules_year_stamp。既定は dry-run、APPLY=1 には REVERT_OUT が必須）。
RSpec.describe "cost:stamp_rules_year" do
  before(:all) do
    Rake.application.rake_require("tasks/cost_rules_year", [ Rails.root.join("lib").to_s ]) unless Rake::Task.task_defined?("cost:stamp_rules_year")
    Rake::Task.define_task(:environment) unless Rake::Task.task_defined?(:environment)
  end

  let!(:new_cost) { create(:cost, name: "2026年12月", start_date: Date.new(2026, 12, 19), end_date: nil) }

  def run_task(name, env = {})
    task = Rake::Task[name]
    task.reenable
    old = env.keys.to_h { |k| [ k, ENV[k] ] }
    env.each { |k, v| ENV[k] = v }
    output = StringIO.new
    original = $stdout
    $stdout = output
    begin
      task.invoke
    ensure
      $stdout = original
      old.each { |k, v| ENV[k] = v }
    end
    output.string
  end

  it "既定は dry-run で、DB を変えない" do
    out = run_task("cost:stamp_rules_year", "APPLY" => nil, "REVERT_OUT" => nil, "YEAR" => nil, "FROM" => nil, "COST_ID" => nil)

    expect(out).to include("dry-run")
    expect(new_cost.reload.rules_year).to be_nil
  end

  it "APPLY=1 は REVERT_OUT が無ければ止まる（abort）" do
    expect { run_task("cost:stamp_rules_year", "APPLY" => "1", "REVERT_OUT" => nil, "YEAR" => nil, "FROM" => nil, "COST_ID" => nil) }.to raise_error(SystemExit)
    expect(new_cost.reload.rules_year).to be_nil
  end

  it "APPLY=1 と REVERT_OUT で印を付け、戻し用 CSV から revert で戻せる" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "revert.csv")
      run_task("cost:stamp_rules_year", "APPLY" => "1", "REVERT_OUT" => path, "YEAR" => nil, "FROM" => nil, "COST_ID" => nil)
      expect(new_cost.reload.rules_year).to eq(2027)
      expect(CSV.read(path, headers: true).map { |r| r["cost_id"] }).to eq([ new_cost.id.to_s ])

      run_task("cost:revert_rules_year_stamp", "REVERT_CSV" => path, "APPLY" => "1")
      expect(new_cost.reload.rules_year).to be_nil
    end
  end
end
