require "rails_helper"
require "csv"
require "stringio"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md §4.2（rake cost:stamp_rules_year の中身）・CV-INV03・CV-INV04。
# 値は名前では決めず、rules_year が空で start_date >= FROM の行が 1 行に決まる時だけ書く。
RSpec.describe CostRulesYearStamp do
  let!(:cost2025) { create(:cost, name: "2025年12月", start_date: Date.new(2025, 12, 28), end_date: Date.new(2026, 12, 18)) }

  def run(dry_run: false, **opts) = described_class.new(**opts).apply!(dry_run: dry_run)

  it "§4.2-3: 候補（印が空で start_date >= FROM）が 1 行なら、その行に最新の年（2027）を書く" do
    new_cost = create(:cost, name: "2026年12月", start_date: Date.new(2026, 12, 19), end_date: nil)

    result = run

    expect(result.status).to eq("applied")
    expect(new_cost.reload.rules_year).to eq(2027)
    expect(cost2025.reload.rules_year).to be_nil
  end

  it "§4.2: 2026年12月版がまだ無い時は何も書かない（2025年12月版に 2027 を付けない。FROM の境）" do
    result = run

    expect(result.status).to eq("no_candidate")
    expect(cost2025.reload.rules_year).to be_nil
  end

  it "§4.2: start_date が FROM の当日の行は候補、前日の行は候補にならない（境の両側）" do
    cost2025.update!(end_date: Date.new(2026, 12, 17))
    create(:cost, name: "前日開始", start_date: Date.new(2026, 12, 18), end_date: Date.new(2026, 12, 18))
    on_day = create(:cost, name: "当日開始", start_date: Date.new(2026, 12, 19), end_date: nil)

    run

    expect(on_day.reload.rules_year).to eq(2027)
    expect(Cost.where.not(id: on_day.id).pluck(:rules_year).compact).to be_empty
  end

  it "§4.2-3: 候補が 2 行以上なら何も書かずに止まる（行の一覧を返す）" do
    a = create(:cost, name: "a", start_date: Date.new(2026, 12, 19), end_date: Date.new(2026, 12, 31))
    b = create(:cost, name: "b", start_date: Date.new(2027, 1, 1), end_date: nil)

    result = run

    expect(result.status).to eq("ambiguous")
    expect(result.candidate_ids).to contain_exactly(a.id, b.id)
    expect(Cost.where.not(rules_year: nil)).to be_empty
  end

  it "§4.2-1: COST_ID を指定すればその行だけに書く（2 行以上あっても）" do
    a = create(:cost, name: "a", start_date: Date.new(2026, 12, 19), end_date: Date.new(2026, 12, 31))
    b = create(:cost, name: "b", start_date: Date.new(2027, 1, 1), end_date: nil)

    result = run(cost_id: b.id)

    expect(result.status).to eq("applied")
    expect(b.reload.rules_year).to eq(2027)
    expect(a.reload.rules_year).to be_nil
  end

  it "§4.2-1: COST_ID の行がすでに印を持っていれば止まる" do
    stamped = create(:cost, name: "a", start_date: Date.new(2026, 12, 19), end_date: nil, rules_year: 2027)

    result = run(cost_id: stamped.id)

    expect(result.status).to eq("already_stamped_cost")
  end

  it "§4.2-4: 同じ年の印が付いた行がすでにあれば、何もしない（2 回流しても同じ）" do
    new_cost = create(:cost, name: "2026年12月", start_date: Date.new(2026, 12, 19), end_date: nil)
    run
    new_cost.update!(end_date: Date.new(2027, 12, 18))
    create(:cost, name: "後で作った", start_date: Date.new(2027, 12, 19), end_date: nil)

    result = run

    expect(result.status).to eq("already_stamped")
    expect(new_cost.reload.rules_year).to eq(2027)
    expect(Cost.where(rules_year: 2027).count).to eq(1)
  end

  it "dry-run は DB を変えず、実行と同じ結果（dry_run_ok）を返す" do
    new_cost = create(:cost, name: "2026年12月", start_date: Date.new(2026, 12, 19), end_date: nil)

    result = run(dry_run: true)

    expect(result.status).to eq("dry_run_ok")
    expect(new_cost.reload.rules_year).to be_nil
  end

  it "YEAR・FROM を指定できる。rule_sets.yml に無い年は ArgumentError" do
    cost = create(:cost, name: "x", start_date: Date.new(2026, 6, 1), end_date: nil)
    cost2025.update!(end_date: Date.new(2026, 5, 31))

    expect { described_class.new(year: 2099) }.to raise_error(ArgumentError)
    run(from: Date.new(2026, 6, 1), year: 2027)
    expect(cost.reload.rules_year).to eq(2027)
  end

  describe "戻し" do
    it "戻し用 CSV の行 id のうち、まだ付けた年のままのものを空に戻す" do
      new_cost = create(:cost, name: "2026年12月", start_date: Date.new(2026, 12, 19), end_date: nil)
      result = run
      io = StringIO.new
      described_class.revert_csv(result, io)

      results = described_class.revert!(CSV.parse(io.string, headers: true).map(&:to_h), dry_run: false)

      expect(results.map { |r| r[:status] }).to eq([ "restored" ])
      expect(new_cost.reload.rules_year).to be_nil
    end

    it "付けた後に別の年へ変えられた行は戻さない" do
      new_cost = create(:cost, name: "2026年12月", start_date: Date.new(2026, 12, 19), end_date: nil)
      io = StringIO.new
      described_class.revert_csv(run, io)
      new_cost.update_columns(rules_year: nil)

      results = described_class.revert!(CSV.parse(io.string, headers: true).map(&:to_h), dry_run: false)

      expect(results.map { |r| r[:status] }).to eq([ "skip" ])
    end
  end

  # CV-INV03: 前の年の版を断るための比較もここに置く（コスト検索ツールの書き出しが使う。cmd_3107）
  describe ".started_from_default?" do
    it "開始日が 2026-12-19 以後の版だけを true にする" do
      started = ->(date) { described_class.started_from_default?(build(:cost, start_date: date)) }
      expect(started.call(Date.new(2026, 12, 18))).to be(false)
      expect(started.call(Date.new(2026, 12, 19))).to be(true)
      expect(started.call(Date.new(2027, 3, 1))).to be(true)
      expect(started.call(nil)).to be(false)
      expect(described_class.started_from_default?(nil)).to be(false)
    end
  end
end
