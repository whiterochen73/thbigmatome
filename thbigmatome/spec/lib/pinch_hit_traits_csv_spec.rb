require "rails_helper"
require "csv"

# 特徴「代打」と「(代打)」の読み（cmd_3048 / subtask_3048a）。
#
# Test Basis:
#   - context/thbig-bench-rule-adjudications.md AMB-61（Operator 2026-12-24）: 「対右」「(代打)」の 2 行は、ふだんは対右（条件なし）で代打の時だけ 1 の球。「対左」「1C5」との組も同じ。
#     「代打」だけのカードは代打なら 1・それ以外は 5
#   - rulebook 11 §11.6 の注記
#   - カード画像（thbigmatome/tmp/card_images の切り出し）との照合。下の表の card_seq はすべて画像の特徴欄で確かめた
# データの形: 特徴の定義「代打」を条件なしで持ち、組になる特徴（対右など）も条件なしで持つ。
RSpec.describe "db/import の特徴「代打」" do
  def rows(file) = CSV.read(Rails.root.join("db/import", file), headers: true)

  def traits_of(seq)
    rows("player_card_traits.csv").select { |r| r["card_seq"] == seq.to_s }
      .sort_by { |r| r["sort_order"].to_i }.map { |r| [ r["trait_definition_name"], r["condition_name"], r["role"] ] }
  end

  # 「X」＋「(代打)」の 2 行で書かれたカード
  PAIR_CARDS = {
    43 => "1C5", 107 => "対右", 132 => "対左", 159 => "対右", 160 => "対左", 287 => "1C5", 440 => "1C5",
    590 => "対右", 638 => "1C5", 702 => "対右", 727 => "対左", 754 => "対右", 755 => "対左"
  }.freeze
  # 特徴欄が「代打」だけのカード（椎名 ゆかり 3 版と 芹澤 結）
  SOLE_CARDS = [ 213, 268, 325, 527 ].freeze
  # 野手の特徴欄が「代打」で、投手の特徴欄に「対右」があるカード（新田 美奈子 2 版。context/thbig-card-traits-gap-check.md §2、cmd_3056。根拠は印字の特徴欄の構造化 JSON で、カード画像は開いていない）
  TWO_ROLE_CARDS = [ 402, 564 ].freeze

  PAIR_CARDS.each do |seq, other|
    it "card_seq=#{seq}: 代打と#{other}の 2 行で、どちらも条件なし" do
      expect(traits_of(seq)).to eq([ [ "代打", nil, nil ], [ other, nil, nil ] ])
    end
  end

  SOLE_CARDS.each do |seq|
    it "card_seq=#{seq}: 特徴「代打」の 1 行" do
      expect(traits_of(seq)).to eq([ [ "代打", nil, nil ] ])
    end
  end

  TWO_ROLE_CARDS.each do |seq|
    it "card_seq=#{seq}: 投手側の対右と野手側の代打の 2 行で、どちらも条件なし" do
      expect(traits_of(seq)).to eq([ [ "対右", nil, "pitcher" ], [ "代打", nil, "batter" ] ])
    end
  end

  it "特徴「代打」を持つのは上の 19 枚だけで、対右・対左・1C5 に条件「代打」の行は無い" do
    all = rows("player_card_traits.csv")
    expect(all.select { |r| r["trait_definition_name"] == "代打" }.map { |r| r["card_seq"].to_i }.sort).to eq((PAIR_CARDS.keys + SOLE_CARDS + TWO_ROLE_CARDS).sort)
    expect(all.select { |r| %w[対右 対左 1C5].include?(r["trait_definition_name"]) && r["condition_name"] == "代打" }).to eq([])
  end

  it "代打の時だけホームラン（362・497）の条件は変えない" do
    [ 362, 497 ].each { |seq| expect(traits_of(seq)).to eq([ [ "ホームラン", "代打", nil ], [ "三振", nil, nil ] ]) }
  end

  it "守備欄の「代打」（能力）は変えない（特徴と取り違えない）" do
    seqs = rows("player_card_abilities.csv").select { |r| r["ability_definition_name"] == "代打" }.map { |r| r["card_seq"].to_i }.sort
    expect(seqs).to eq([ 54, 325, 527, 649, 762, 763, 766 ])
  end

  it "特徴の定義「代打」が master_traits にある" do
    load Rails.root.join("db/seeds/master_traits.rb")
    expect(TraitDefinition.find_by(name: "代打")).to have_attributes(typical_role: "batter")
  end
end
