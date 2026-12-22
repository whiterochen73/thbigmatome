require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md CV-INV03・CV-INV09。
# 版を引く処理の中で、実際の日付と costs.start_date を比べるのは CostVersionResolver#rules_year_on_real_date だけ。
# ほかに start_date を読んでよいのは、印を付ける rake の候補選び（CostRulesYearStamp）と、複製で日付をずらすだけの costs_controller、
# コスト行を新しい順に並べるだけの player.rb（実際の日付とは比べない）。
RSpec.describe "costs.start_date の読み手（CV-INV03）" do
  ALLOWED_COST_START_DATE_READERS = %w[
    app/models/cost_version_resolver.rb
    app/services/cost_rules_year_stamp.rb
    app/controllers/api/v1/costs_controller.rb
    app/models/player.rb
  ].freeze
  COST_START_DATE = /(\bcosts?\b|\bc\b|stamped)\w*\.start_date|\bCost\b[^\n]*start_date/

  def readers
    root = Rails.root
    Dir[root.join("app/**/*.rb"), root.join("lib/**/*.{rb,rake}")].select do |f|
      File.readlines(f).any? { |l| l !~ /^\s*#/ && l =~ COST_START_DATE }
    end.map { |f| Pathname(f).relative_path_from(root).to_s }
  end

  it "app と lib で、コスト表の start_date を読む行は許可した 4 ファイルにしかない" do
    expect(readers - ALLOWED_COST_START_DATE_READERS).to be_empty
    expect(readers).to include("app/models/cost_version_resolver.rb")
  end

  it "resolver の中で start_date を読むメソッドは、legacy（開始日の順で選ぶ）と rules_year_on_real_date だけ" do
    lines = File.read(Rails.root.join("app/models/cost_version_resolver.rb")).lines
    methods = lines.each_index.select { |i| lines[i] =~ /start_date/ && lines[i] !~ /^\s*#/ }.map do |i|
      lines[0..i].reverse.find { |l| l =~ /^\s*def (\w+)/ }[/def (\w+)/, 1]
    end.uniq

    expect(methods).to contain_exactly("legacy", "rules_year_on_real_date")
  end
end
