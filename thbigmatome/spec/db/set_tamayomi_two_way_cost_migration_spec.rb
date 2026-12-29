require "rails_helper"
require Rails.root.join("db/migrate/20261229140000_set_tamayomi_two_way_cost").to_s

# Test Basis: cmd_3108（AMB-29 の 2026-12-29 追記）。値は今の通常の値のまま（本体の読み）。本番のコスト表は rules_year が空
RSpec.describe SetTamayomiTwoWayCost do
  let(:current) { create(:cost, name: "2026年12月コスト改定", end_date: nil) }
  let(:previous) { create(:cost, name: "2025年12月コスト改定", end_date: Date.new(2026, 12, 18)) }
  let(:risa) { create(:player, name: "藤原 理沙") }
  let(:ibuki) { create(:player, name: "川口 息吹") }

  def row(cost, player, normal, **values) = CostPlayer.create!(cost: cost, player: player, normal_cost: normal, **values)

  def migrate(direction)
    described_class.new.tap { |m| m.verbose = false }.migrate(direction)
  end

  it "rules_year が空でも、名前の版の 2 人の基本の行に通常と同じ値を入れ、他の行は変えない" do
    targets = [ row(current, risa, 5), row(current, ibuki, 3) ]
    others = [ row(previous, risa, 6), row(current, create(:player, name: "川口 芳乃"), 4) ]

    migrate(:up)

    expect(targets.map { |r| r.reload.attributes.values_at("normal_cost", "two_way_cost") }).to eq([ [ 5, 5 ], [ 3, 3 ] ])
    expect(others.map { |r| r.reload.two_way_cost }).to eq([ nil, nil ])
  end

  it "2027 の印（rules_year）が別の名前の版に付いていれば、その版にも入れる" do
    stamped = row(create(:cost, name: "別の名前の版", end_date: nil, rules_year: 2027), risa, 5)

    migrate(:up)

    expect(stamped.reload.two_way_cost).to eq(5)
  end

  it "値が入っている行は上書きせず、カード別の行には入れない。2 回流しても同じ" do
    filled = row(current, risa, 5, two_way_cost: 9)
    card_row = row(current, ibuki, 3, player_card: create(:player_card, player: ibuki))

    2.times { migrate(:up) }

    expect(filled.reload.two_way_cost).to eq(9)
    expect(card_row.reload.two_way_cost).to be_nil
  end

  it "対象の行が無い DB では何もしない" do
    expect { migrate(:up) }.not_to change(CostPlayer, :count)
  end

  it "down は入れた値を消す" do
    target = row(current, risa, 5)
    migrate(:up)

    migrate(:down)

    expect(target.reload.two_way_cost).to be_nil
  end
end
