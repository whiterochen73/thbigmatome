require "rails_helper"
require "rake"
require "csv"

# THBIG2026 の取り込み（cmd_2009 / subtask_2009b）。rake（import:card_data）で全 CSV を取り込んだ後の DB を確かめる。
#
# Test Basis:
#   - 調査 context/thbig-2026thbig-diff.md: 171 枚・Player は全て 2025THBIG と同名の既存に付く・2 枚持ち 9 人は同じ選手に投手カードと野手カード
#   - Operator の決定（2026-12-11）: 印の 9 人は二刀流選手（投手カード + 野手カードの組で判定。列は足さない）。2025THBIG は現行から外れ THBIG2026 が現行
#   - 二刀流の特徴は role つきの trait 行（586・590 の PR #110 指摘を含む）
RSpec.describe "THBIG2026 の取り込み" do
  PAIR_NAMES = [ "霧雨 魔理沙", "天弓 千亦", "比那名居 天子", "飯綱丸 龍", "古明地 さとり", "聖 白蓮", "宮出口 瑞霊", "玉造 魅須丸", "庭渡 久侘歌" ].freeze

  def run_quiet
    original = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original
  end

  before(:all) do
    Rails.application.load_tasks unless Rake::Task.task_defined?("import:card_data")
    ENV["CARD_DATA_DIR"] = Rails.root.join("db/import").to_s
    load Rails.root.join("db/seeds/master_traits.rb")
    Rake::Task["import:card_data"].reenable
    @output = run_quiet { Rake::Task["import:card_data"].invoke }
  end
  after(:all) do
    ENV.delete("CARD_DATA_DIR")
    DatabaseCleaner.clean_with(:truncation)
  end

  let(:set) { CardSet.find_by!(name: "THBIG2026") }
  let(:old_set) { CardSet.find_by!(name: "2025THBIG") }

  it "THBIG2026 は year 2026・annual・touhou・現行で 171 枚。2025THBIG は 162 枚のまま現行から外れる。Player は全て 2025THBIG と同じ選手に付く" do
    expect([ set.year, set.set_type, set.series, set.is_current ]).to eq([ 2026, "annual", "touhou", true ])
    expect(set.player_cards.count).to eq(171)
    expect(old_set.player_cards.count).to eq(162)
    expect(old_set.is_current).to be(false)
    expect(set.player_cards.pluck(:player_id).uniq.size).to eq(162)
    expect(set.player_cards.pluck(:player_id).uniq - old_set.player_cards.pluck(:player_id)).to be_empty
  end

  it "登録画面で選べる（registrable）のは THBIG2026 のカードで、2025THBIG のカードは選べない" do
    expect(PlayerCard.registrable.where(card_set: set).count).to eq(171)
    expect(PlayerCard.registrable.where(card_set: old_set)).to be_empty
  end

  it "2 枚持ち 9 人は同じ Player に投手カードと野手カードが 1 枚ずつ。二刀流（two_way_cost）・投手専念・野手専念を選べる" do
    PAIR_NAMES.each do |name|
      player = Player.find_by!("REPLACE(name, ' ', '') = ?", name.delete(" "))
      cards = player.player_cards.where(card_set: set)
      expect(cards.pluck(:card_type).sort).to eq(%w[batter pitcher]), name
      expect(player.available_cost_types).to include("two_way_cost", "pitcher_only_cost", "fielder_only_cost"), name
    end
  end

  it "2 枚持ちでない 153 人は THBIG2026 のカードが 1 枚" do
    singles = set.player_cards.group(:player_id).count.values
    expect(singles.count(1)).to eq(153)
    expect(singles.count(2)).to eq(9)
  end

  it "role つきの特徴が DB に入る: 針妙丸（599）は 野:対右 → batter・投:対左 → pitcher、九十九 伽奈（586）も同じ。ルーミア（590）は代打と対右がどちらも条件なし（AMB-61）" do
    roles = ->(seq) { PlayerCard.find_by!(card_seq: seq).player_card_traits.order(:sort_order).map { |t| [ t.trait_definition.name, t.condition&.name, t.role ] } }
    expect(roles.call(599)).to eq([ [ "対右", nil, "batter" ], [ "対左", nil, "pitcher" ] ])
    expect(roles.call(586)).to eq([ [ "対左", nil, "batter" ], [ "対右", nil, "pitcher" ] ])
    expect(roles.call(590)).to contain_exactly([ "代打", nil, nil ], [ "対右", nil, nil ])
    expect(PlayerCard.find_by!(card_seq: 599).unique_traits).to eq("【打ち出の小槌】先発出場時のみ試合出場可能")
    expect(PlayerCard.where(card_seq: [ 586, 590 ]).pluck(:unique_traits)).to eq([ nil, nil ])
  end

  it "コストの行は作らない: 新カードのコストは選手の既定の行から引かれ、2025THBIG の同じ種別のカードと同じ値（0 のカードは無い）" do
    list = create(:cost, start_date: Date.new(2020, 1, 1), end_date: nil)
    pitcher = set.player_cards.find_by!(card_seq: 596)
    pl = pitcher.player
    CostPlayer.create!(cost: list, player: pl, normal_cost: 8)
    expect(pl.cost_value_for_card(pitcher, list)).to eq(8)
    expect(CostPlayer.where(player_card_id: set.player_cards.select(:id))).to be_empty
  end

  it "取り込みを 2 回流しても変わらない（冪等）" do
    before_counts = [ PlayerCard.count, PlayerCardTrait.count, PlayerCardDefense.count, PlayerCardAbility.count, Player.count ]
    Rake::Task["import:card_data"].reenable
    run_quiet { Rake::Task["import:card_data"].invoke }
    expect([ PlayerCard.count, PlayerCardTrait.count, PlayerCardDefense.count, PlayerCardAbility.count, Player.count ]).to eq(before_counts)
  end
end
