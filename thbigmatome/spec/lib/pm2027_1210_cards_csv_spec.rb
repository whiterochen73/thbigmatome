require "rails_helper"
require "csv"
require "json"
require "digest"

# PM2027.pdf の 2026-12-10 版への追従（cmd_2007 / subtask_2007a）。CSV の行を確かめる（DB には入れない。取り込み後の振る舞いは import_pm2027_spec）。
#
# Test Basis:
#   - Operator の裁定（2026-12-10）:「ここにないカードは廃止ということになり、コスト会議以降は使えない」。PDF が 12/10 版に差し替わった
#   - 差分の正本 context/thbig-pm2027-1210-diff.md（ハーネス側）: 新カード 18 枚・智夜の差し替え・おくでら まさしの廃止・有原 翼（里ヶ浜）の背番号 10→6
#   - Operator 了承済みの決め事: 新カードは card_seq 577 から。智夜の新版は別カード（新しい card_seq）で素の名前、旧版（440）は残して variant「旧」・名前「智夜 (旧)」と印を付ける（Operator 2026-12-11）。
#     廃止は既存の official_use_prohibited を使う。コストは入れない。塚原 雫（南都）の 2 枚目の印刷は既存カードと同一なので足さない
#   - 構造化データ db/import/pm2027/pm2027_1210_cards.json（PDF の文字層。位置は 12/10 版の PDF 上の位置）
RSpec.describe "PM2027 の 12/10 版への追従（CSV）" do
  IMPORT_1210 = Rails.root.join("db/import")
  PATCHED_SEQS = [ 440, 501, 558 ].freeze
  NEW_SEQS = (577..595).to_a.freeze

  def table(name) = CSV.read(IMPORT_1210.join("#{name}.csv"), headers: true, encoding: "UTF-8")

  let(:cards) { table("player_cards") }
  let(:by_seq) { cards.to_h { |r| [ r["card_seq"].to_i, r ] } }
  let(:pm27) { cards.select { |r| r["card_source"] == "PM2027" } }
  let(:child_tables) { %w[player_card_defenses player_card_traits player_card_abilities player_card_exclusive_catchers] }

  # 12/10 版で足した 19 枚: card_seq => [背番号, 位置, 名前, variant, 元の名前, 種別, 印]
  NEW_CARDS = {
    577 => [ "016", "外野手", "智夜", nil, nil, "batter", false ],
    578 => [ "017", "投手", "Aal (3)", nil, nil, "pitcher", false ],
    579 => [ "042", "外野手", "pontiti (2)", nil, nil, "batter", false ],
    580 => [ "059", "外野手", "メア", nil, nil, "batter", false ],
    581 => [ "087", "外野手", "れもん (2)", nil, nil, "batter", false ],
    582 => [ "216", "投手", "soruti", nil, nil, "pitcher", false ],
    583 => [ "219", "投手", "ひいらぎ (2)", nil, nil, "pitcher", false ],
    584 => [ "304", "外野手", "マゼラン (3)", nil, nil, "batter", false ],
    585 => [ "319", "投手", "きゅりさ", nil, nil, "pitcher", false ],
    586 => [ "13", "外野手", "九十九 伽奈", "五島", "九十九 伽奈", "pitcher", false ], # 二刀流（既存の二刀流と同じく card_type は pitcher）
    587 => [ "104", "内野手", "わかさぎ姫", "命懸", "わかさぎ姫", "batter", false ],
    588 => [ "25", "外野手", "火焔猫 燐", "長与", "火焔猫 燐", "batter", false ],
    589 => [ "109", "捕手", "純狐 (杠葉)", "杠葉", "純狐", "batter", false ],
    590 => [ "10", "外野手", "ルーミア", "磐田", "ルーミア", "batter", false ],
    591 => [ "124", "投手", "依神 女苑 (洗苫)", "洗苫", "依神 女苑", "pitcher", false ],
    592 => [ "15", "大関", "自分 勝手", nil, nil, "batter", true ],
    593 => [ "029", "投手", "takky (2)", nil, nil, "pitcher", false ],
    594 => [ "130", "投手", "武田 詠深 (貴船)", "貴船", "武田 詠深", "pitcher", false ],
    595 => [ "21", "投手", "秋 静葉", "湘南", "秋 静葉", "pitcher", true ]
  }.freeze

  it "新しいカードは 19 枚で、card_seq は今の最大（576）の次の 577 から 595 まで 1 枚ずつ。PM2027 は 163 枚になる" do
    expect(pm27.map { |r| r["card_seq"].to_i }).to eq((433..595).to_a)
    expect(cards.map { |r| r["card_seq"].to_i }.select { |s| s <= 595 }.max).to eq(595) # 596 以降は THBIG2026（thbig2026_cards_csv_spec）
    expect(cards.count { |r| r["card_seq"].to_i <= 595 }).to eq(595)
    expect(NEW_SEQS.map { |s| by_seq[s]["card_source"] }.uniq).to eq([ "PM2027" ])
  end

  it "19 枚の背番号・位置・名前・variant・元の名前・種別・印が決めたとおり" do
    NEW_CARDS.each do |seq, (number, position, name, variant, base, type, prohibited)|
      r = by_seq.fetch(seq)
      expect(r.values_at("number", "position", "name", "card_type")).to eq([ number, position, name, type ]), "card_seq=#{seq}"
      expect(r["variant"].presence).to eq(variant), "card_seq=#{seq} variant"
      expect(r["base_player_name"].presence).to eq(base), "card_seq=#{seq} base"
      expect(r["official_use_prohibited"]).to eq(prohibited.to_s), "card_seq=#{seq} 印"
      expect(r["irc_macro_name"]).to eq(number), "card_seq=#{seq} 背番号と IRC マクロ名"
      expect(r["parse_status"]).to eq("ok")
    end
  end

  it "公式戦で使えない印は PDF の注記どおり: 既存 18 枚 + 旧智夜 440・おくでら 558 + 新カードの 自分 勝手 592・秋 静葉 595 で 22 枚。新カード 17 枚と智夜の新版には付かない" do
    expect(pm27.count { |r| r["official_use_prohibited"] == "true" }).to eq(22)
    expect(pm27.select { |r| r["official_use_prohibited"] == "true" && r["card_seq"].to_i >= 577 }.map { |r| r["card_seq"].to_i }).to eq([ 592, 595 ])
    expect(NEW_SEQS.reject { |s| [ 592, 595 ].include?(s) }.map { |s| by_seq[s]["official_use_prohibited"] }.uniq).to eq([ "false" ])
  end

  it "智夜: 旧版（440）は行も背番号も残して variant「旧」（名前は 智夜 (旧)）と印が付き、新版（577）は別の card_seq で素の名前・印なし。打撃表・盗塁・バント・守備・成績が旧版と違う" do
    old = by_seq[440]
    new = by_seq[577]
    expect(old.values_at("number", "name", "variant", "base_player_name", "official_use_prohibited")).to eq([ "016", "智夜 (旧)", "旧", "智夜", "true" ])
    expect(new.values_at("name", "variant", "base_player_name")).to eq([ "智夜", nil, nil ])
    expect(new["official_use_prohibited"]).to eq("false")
    expect(old.values_at("steal_start", "steal_end", "bunt")).to eq(%w[6 13 2])
    expect(new.values_at("steal_start", "steal_end", "bunt", "speed", "injury_rate")).to eq(%w[1 1 1 3 4])
    expect(JSON.parse(new["batting_table"]).flatten.zip(JSON.parse(old["batting_table"]).flatten).count { |a, b| a != b }).to eq(62) # 11/13 版の文字層・12/10 版の文字層・CSV の 3 通りで数えて 62（差分調査の文書の「64 マス」は数え方が違う）
    defs = ->(seq) { table("player_card_defenses").select { |d| d["card_seq"] == seq.to_s }.map { |d| d.values_at("position", "range_value", "error_rank", "throwing") } }
    expect(defs.call(440)).to eq([ %w[OF 3 D C], [ "1B", "2", "C", nil ] ])
    expect(defs.call(577)).to eq([ [ "1B", "3", "B", nil ], %w[OF 3 C C] ])
  end

  it "おくでら まさし（558）は行を残して印だけ。ほかの項目は変えない" do
    r = by_seq[558]
    expect(r.values_at("number", "position", "name", "starter_stamina", "official_use_prohibited")).to eq([ "069", "投手", "おくでら まさし", "7", "true" ])
  end

  it "有原 翼（里ヶ浜）（501）は背番号が 10→6（IRC マクロ名も 6）。ほかの項目は変えない" do
    r = by_seq[501]
    expect(r.values_at("number", "irc_macro_name", "name", "variant", "base_player_name", "official_use_prohibited")).to eq([ "6", "6", "有原 翼 (里ヶ浜)", "里ヶ浜", "有原 翼", "false" ])
    expect(r.values_at("speed", "bunt", "steal_start", "steal_end")).to eq(%w[5 1 8 18])
  end

  # 433〜576 の 141 行（440・501・558 以外）と子表の行の指紋（12/10 版の追従の前の状態）。1 行でも変えると変わる
  # cmd_2020: 隠岐奈（548）の「ホームラン」の特徴の行を消した分（traits 165 → 164 行）だけ指紋を取り直した。旧い指紋 1eebdc4c… は旧い CSV から隠岐奈の行を除いても今の指紋になる。
  #   player_cards の biorhythm_effect 列は指紋の外
  # cmd_3048: 特徴「代打」の読みの直し（AMB-61。440 に 1 行足して条件を外し、527 に 1 行足した）の分だけ指紋と行数を取り直した（traits 164 → 165・440 等の子の行 7 → 8）。
  #   直す前の CSV は旧い指紋 08a79d01…・0d262f8c… になる
  # cmd_3056: 写し漏れの特徴 2 行（519 の対左・564 の代打。traits 165 → 167 行）の分だけ EXISTING_DIGEST を取り直した。直す前の CSV は旧い指紋 40d3d77a… になる
  EXISTING_DIGEST = "c27b4bdcce1e1622c7745261d8078f6df9892c9f13971643529153fcef59641c".freeze
  PATCHED_ROWS_DIGEST = "cdb88502e2d86866f1c472ea304bc3cca42f06b8fefd4d76e1fa23f1b89232f8".freeze # 440・501・558 の行から、パッチで変えた 6 列（印・背番号・IRC マクロ名・名前・variant・元の名前）を除いたもの
  PATCHED_CHILDREN_DIGEST = "4988f26c22bf0447a5a10341d5a347893b3ea6b298e0b8f6c0d41cdd12d064b1".freeze

  it "433〜576 のうち 440・501・558 以外の行と子表の行は、追従の前と 1 文字も変わっていない" do
    seqs = (433..576).to_a - PATCHED_SEQS
    parts = %w[player_cards] .concat(child_tables).map { |f| table(f).select { |r| seqs.include?(r["card_seq"].to_i) }.map { |r| JSON.generate(r.to_h.except("biorhythm_effect", "original_kind").to_a) } }
    expect(parts.map(&:size)).to eq([ 141, 260, 167, 11, 7 ])
    expect(Digest::SHA256.hexdigest(parts.flatten.join("\n"))).to eq(EXISTING_DIGEST)
  end

  it "440・501・558 は、パッチで変えた列（印・背番号・IRC マクロ名・440 の名前と variant）以外が変わっていない。子表の行も同じ" do
    rows = table("player_cards").select { |r| PATCHED_SEQS.include?(r["card_seq"].to_i) }
                                .map { |r| JSON.generate(r.to_h.reject { |k, _| %w[official_use_prohibited number irc_macro_name name variant base_player_name biorhythm_effect original_kind].include?(k) }.to_a) }
    expect(Digest::SHA256.hexdigest(rows.join("\n"))).to eq(PATCHED_ROWS_DIGEST)
    ch = child_tables.flat_map { |f| table(f).select { |r| PATCHED_SEQS.include?(r["card_seq"].to_i) }.map { |r| JSON.generate(r.to_h.to_a) } }
    expect(ch.size).to eq(8)
    expect(Digest::SHA256.hexdigest(ch.join("\n"))).to eq(PATCHED_CHILDREN_DIGEST)
  end

  it "塚原 雫（南都）の 2 枚目の印刷は足していない（31 番の投手は 552 の 1 枚だけ）" do
    expect(pm27.select { |r| r["name"].start_with?("塚原 雫") && r["card_type"] == "pitcher" }.map { |r| r["card_seq"].to_i }).to eq([ 552 ])
  end

  it "新カードの表: 打撃表は 20 行（投手は 4 列・野手と二刀流は 5 列）、投手と二刀流は投球表も 20 マス。takky の先頭と末尾など数枚を PDF の文字層どおりに固定" do
    NEW_SEQS.each do |s|
      r = by_seq[s]
      bt = JSON.parse(r["batting_table"])
      expect(bt.size).to eq(20), s
      expect(bt.map(&:size).uniq).to eq([ r["card_type"] == "pitcher" && s != 586 ? 4 : 5 ]), s
      expect(bt.flatten.count(&:blank?)).to eq(0), s
      pt = JSON.parse(r["pitching_table"])
      expect(pt.size).to eq(20), s
      expect(pt.compact.size).to eq(r["card_type"] == "pitcher" ? 20 : 0), s # 野手の投球表は [null × 20]（既存と同じ）
    end
    expect(JSON.parse(by_seq[586]["batting_table"]).map(&:last)).to eq(%w[IH5 G3f G4f G4a G5a G6f G6a] + [ "K" ] * 12 + [ "UP" ]) # 二刀流の 5 列目は 564 などと同じ作り
    takky = by_seq[593]
    expect(JSON.parse(takky["batting_table"]).first).to eq(%w[2H8 H8 2B H7])
    expect(JSON.parse(takky["batting_table"]).last).to eq(%w[UP UP UP UP])
    expect(JSON.parse(takky["pitching_table"]).first(2)).to eq(%w[1 1])
    expect(takky.values_at("throwing_hand", "batting_hand", "steal_start", "steal_end", "bunt", "speed", "injury_rate", "starter_stamina", "relief_stamina")).to eq(%w[left left 1 1 1 1 5 5 1])
  end

  it "秋 静葉（595）は 疲労P 1R（救援専任・救援 1）・バイオリズム 白露・秋分（9/7〜10/7）・無走者は対右 / 有走者は WP。印あり" do
    r = by_seq[595]
    expect(r.values_at("is_relief_only", "relief_stamina", "biorhythm_period", "biorhythm_date_ranges")).to eq([ "true", "1", "白露・秋分", "[\"9/7~10/7\"]" ])
    traits = table("player_card_traits").select { |t| t["card_seq"] == "595" }.map { |t| t.values_at("trait_definition_name", "condition_name") }
    expect(traits).to eq([ %w[対右 無走者], %w[WP 有走者] ])
  end

  it "武田 詠深（貴船）（594）の専属捕手は 山崎 珠姫。印は付かない（注記は右隣の 秋 静葉 のもの）" do
    expect(by_seq[594]["official_use_prohibited"]).to eq("false")
    expect(table("player_card_exclusive_catchers").select { |t| t["card_seq"] == "594" }.map { |t| t["catcher_name_raw"] }).to eq([ "山崎 珠姫" ])
  end

  it "二刀流の 九十九 伽奈（586）は card_type pitcher・is_pitcher true（既存の二刀流の 新田 美奈子 などと同じ）。疲労P 5 は先発 5（先発は 4〜9・救援は 0〜3 の検査に合う側）" do
    r = by_seq[586]
    expect(r.values_at("card_type", "is_pitcher", "starter_stamina", "relief_stamina", "variant")).to eq([ "pitcher", "true", "5", nil, "五島" ])
    expect(table("player_card_defenses").select { |d| d["card_seq"] == "586" }.map { |d| d["position"] }).to eq(%w[RF LF CF SS P])
  end

  it "自分 勝手（592）の帯は 戦犯番付。variant の無い GLADIATS 以外の行にだけ team_label が入る規則のまま（variant つきの新カードには入れない）" do
    expect(by_seq[592]["team_label"]).to eq("戦犯番付")
    expect((NEW_SEQS - [ 592 ]).map { |s| by_seq[s]["team_label"] }.compact).to eq([])
  end

  it "語彙に無い記述（(するごと) など）は定義を作らず unique_traits に生テキストで残す。「野:対左 / 投:対右」は role つきの特徴、「(代打)」は条件なしの特徴「代打」（AMB-61。cmd_3048）。定義の語彙はそれ以外増えていない" do
    expect(by_seq[590]["unique_traits"]).to be_nil
    expect(by_seq[586]["unique_traits"]).to be_nil
    traits = table("player_card_traits")
    expect(traits.select { |t| t["card_seq"] == "586" }.map { |t| t.values_at("trait_definition_name", "role") }).to eq([ %w[対左 batter], %w[対右 pitcher] ])
    expect(traits.select { |t| t["card_seq"] == "590" }.map { |t| t.values_at("trait_definition_name", "condition_name") }).to eq([ [ "代打", nil ], [ "対右", nil ] ])
    expect(by_seq[593]["unique_traits"]).to eq("(するごと)")
    expect(by_seq[593]["injury_traits"]).to eq('[{"type": "standard", "days": null, "exemptions": 0, "repeating": true}]')
    expect(table("player_card_traits").map { |r| r["trait_definition_name"] }.uniq - %w[代打 対右 対左 DB チャンス WP ホームラン 内野安打 三振 三振振り逃げ ボーク 1C5 1P5]).to eq([])
    expect(table("player_card_abilities").map { |r| r["ability_definition_name"] }.uniq - %w[代打可 オープナー可 クイック○ WPしない クイック× 牽制○ 暴投追加 ボークしない 要中10日 牽制死 指名打者 代打]).to eq([])
  end

  it "PM2027 の中で (名前, 種別) も (元の名前, 種別, variant) も重複しない（取込が黙って 1 枚にまとめる事故の防止）。智夜の旧版は variant「旧」で区別する" do
    names = pm27.map { |r| [ r["name"].gsub(/[\s　]+/, ""), r["card_type"] ] }
    expect(names.tally.select { |_, n| n > 1 }.keys).to eq([])
    keys = pm27.map { |r| [ (r["base_player_name"].presence || r["name"]).gsub(/[\s　]+/, ""), r["card_type"], r["variant"].to_s ] }
    expect(keys.tally.select { |_, n| n > 1 }.keys).to eq([])
  end

  it "専属捕手の名前は既存の Player 名と一致する（空白の違いで取込が飛ばさない）" do
    known = cards.flat_map { |r| [ r["name"], r["base_player_name"] ] }.compact.map { |n| n.sub(/\s*[（(][^()（）]+[）)]\z/, "") }.uniq
    names = table("player_card_exclusive_catchers").select { |r| NEW_SEQS.include?(r["card_seq"].to_i) }.map { |r| r["catcher_name_raw"] }
    expect(names - known).to eq([])
  end

  it "パッチ・追加の元データ（pm2027_1210_cards.json）と CSV が食い違わない: 19 枚・card_seq 連番・名前" do
    doc = JSON.parse(File.read(IMPORT_1210.join("pm2027/pm2027_1210_cards.json")))
    expect(doc["cards"].map { |c| c["card_seq"] }).to eq(NEW_SEQS)
    expect(doc["cards"].map { |c| c["csv"]["name"] }).to eq(NEW_SEQS.map { |s| by_seq[s]["name"] })
    expect(doc["patches"].map { |p| p["card_seq"] }).to eq([ 440, 558, 501 ])
  end
end
