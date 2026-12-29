require "rails_helper"
require Rails.root.join("db/migrate/20261229120000_set_haruhi_two_way_cost").to_s

# Test Basis: cmd_3104（Operator 2026-12-29「二刀流12のみであっている。」）。本番の DB へは seed を流し直さず、この 1 行だけを書く
RSpec.describe SetHaruhiTwoWayCost do
  let(:current) { create(:cost, name: "2026年12月コスト改定", end_date: nil) }
  let(:previous) { create(:cost, name: "2025年12月コスト改定", end_date: Date.new(2026, 12, 18)) }
  let(:haruhi) { create(:player, name: "涼宮 ハルヒ") }

  def row(cost, player, **values) = CostPlayer.create!(cost: cost, player: player, normal_cost: 12, **values)

  def migrate(direction)
    described_class.new.tap { |m| m.verbose = false }.migrate(direction)
  end

  it "2026年12月版のハルヒの基本の行にだけ二刀流 12 を入れ、通常の値と他の行は変えない" do
    target = row(current, haruhi)
    past = row(previous, haruhi)
    other = row(current, create(:player, name: "天弓 千亦"), two_way_cost: 7)
    other_without = row(current, create(:player))

    migrate(:up)

    expect(target.reload).to have_attributes(normal_cost: 12, two_way_cost: 12)
    expect(past.reload.two_way_cost).to be_nil
    expect(other.reload.two_way_cost).to eq(7)
    expect(other_without.reload.two_way_cost).to be_nil
  end

  it "2027 の印（rules_year）が別の名前の版に付いていれば、その版の行にも入れる" do
    stamped = row(create(:cost, name: "別の名前の版", end_date: nil, rules_year: 2027), haruhi)

    migrate(:up)

    expect(stamped.reload.two_way_cost).to eq(12)
  end

  it "二刀流の値が入っている行は上書きしない。2 回流しても同じ" do
    target = row(current, haruhi, two_way_cost: 11)

    2.times { migrate(:up) }

    expect(target.reload.two_way_cost).to eq(11)
  end

  it "カード別の行には入れない" do
    card_row = row(current, haruhi, player_card: create(:player_card, player: haruhi))

    migrate(:up)

    expect(card_row.reload.two_way_cost).to be_nil
  end

  it "対象の行が無い DB では何もしない" do
    expect { migrate(:up) }.not_to change(CostPlayer, :count)
  end

  it "down は入れた 12 を消す" do
    target = row(current, haruhi)
    migrate(:up)

    migrate(:down)

    expect(target.reload.two_way_cost).to be_nil
  end
end
