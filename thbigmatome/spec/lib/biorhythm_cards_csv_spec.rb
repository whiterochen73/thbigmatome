require "rails_helper"
require "csv"

# Test Basis: context/thbig-dugout-biorhythm-display-design.md §1.4（35 枚の結果の記載。原本 PDF との照合は設計書で済み）・§5.3（biorhythm_effect を CSV に足す。
#   隠岐奈の「ホームラン」は player_card_traits.csv の 4 行を消す）・INV-B07（取り込む記載は全部読める）・
#   タスク指示（subtask_2020a）: 値が入るのは 14 枚（隠岐奈 4・チルノ 4・ラルバ 2・椛 2・リグル 2）、残り 21 枚は空
RSpec.describe "db/import の バイオリズムの列" do
  let(:cards) { CSV.read(Rails.root.join("db/import/player_cards.csv"), headers: true) }
  let(:traits) { CSV.read(Rails.root.join("db/import/player_card_traits.csv"), headers: true) }

  EXPECTED_EFFECTS = {
    %w[65 336 548 660] => "ホームラン",          # 摩多羅 隠岐奈（投手）
    %w[23 355 490 618] => "ホームラン(HR9)",     # チルノ
    %w[26 621] => "ホームラン(HR7)",             # エタニティラルバ
    %w[45 640] => "2H9a",                        # 犬走 椛
    %w[155 750] => "IH1"                         # リグル・ナイトバグ
  }.freeze

  it "player_cards.csv は biorhythm_effect の後ろに original_kind（cmd_3106）。ほかの列の並びは変わらない" do
    expect(cards.headers.drop(36)).to eq(%w[biorhythm_effect original_kind])
    expect(cards.headers.first(36)).to eq(%w[
      card_seq player_id card_set_id number position name card_source parse_status throwing_hand batting_hand is_pitcher card_type
      speed bunt steal_start steal_end injury_rate is_relief_only starter_stamina relief_stamina batting_style_id pitching_style_id is_closer
      unique_traits injury_traits biorhythm_period biorhythm_date_ranges batting_table pitching_table card_label irc_macro_name irc_display_name
      variant base_player_name official_use_prohibited team_label
    ])
  end

  it "値が入るのは 14 枚で、原本の記載どおり。バイオリズムの欄が無いカードには入らない" do
    filled = cards.select { |r| r["biorhythm_effect"].to_s != "" }
    expect(filled.size).to eq(14)
    EXPECTED_EFFECTS.each do |seqs, effect|
      seqs.each { |s| expect(cards.find { |r| r["card_seq"] == s }["biorhythm_effect"]).to eq(effect), "card_seq #{s}" }
    end
    expect(filled.map { |r| r["biorhythm_period"].to_s }).not_to include("")
  end

  it "バイオリズムの欄がある 35 枚のうち、残りの 21 枚は結果が空（野手は 1 の球・投手は 5 の球になる）" do
    with_period = cards.select { |r| r["biorhythm_period"].to_s != "" }
    expect(with_period.size).to eq(35)
    expect(with_period.count { |r| r["biorhythm_effect"].to_s == "" }).to eq(21)
  end

  it "35 枚の biorhythm_period はすべて読める（INV-B07。知らない書式が混ざっていない）" do
    cards.select { |r| r["biorhythm_period"].to_s != "" }.each do |r|
      expect { Biorhythm.term_names(r["biorhythm_period"]) }.not_to raise_error, "card_seq #{r['card_seq']} #{r['biorhythm_period']}"
    end
  end

  it "隠岐奈 4 枚の「ホームラン」の特徴の行は消えた（対左だけが残る）。ほかのカードの「ホームラン」の行は 53 行のまま" do
    okina = %w[65 336 548 660]
    okina.each do |s|
      rows = traits.select { |r| r["card_seq"] == s }
      expect(rows.map { |r| [ r["trait_definition_name"], r["sort_order"] ] }).to eq([ [ "対左", "0" ] ]), "card_seq #{s}"
    end
    expect(traits.count { |r| r["trait_definition_name"] == "ホームラン" }).to eq(53)
    expect(traits.size).to eq(885) # 868 行 - 4 + 特徴「代打」の 17 行（cmd_3048・AMB-61）+ 写し漏れの 4 行（cmd_3056）
  end
end
