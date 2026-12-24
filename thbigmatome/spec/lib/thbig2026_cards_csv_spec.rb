require "rails_helper"
require "csv"
require "json"

# THBIG2026.pdf（171 枚）の取り込み用 CSV（cmd_2009 / subtask_2009b）。CSV の行を確かめる（DB には入れない。取り込み後は import_thbig2026_spec）。
#
# Test Basis:
#   - 調査 context/thbig-2026thbig-diff.md（ハーネス側）: 171 枚・2025THBIG の 162 枚と背番号・名前で 1 対 1・2 枚持ち 9 人（同じ背番号・名前で投手と野手の 2 行）
#   - Operator の決定（2026-12-11）: 印の 9 人を二刀流選手とする（印のための列は足さない）。庭渡 久侘歌の投手カードの印抜けは印字漏れ
#   - Operator の決定（2026-12-11）: PDF の誤植の訂正。さとりのけがは投手・野手とも 4、白蓮は 5（PDF は投手・野手とも 5 で訂正なし）
#   - タスク指示: card_seq は 596 以降。1〜595 は変えない。二刀流の「野:X / 投:Y」は role つきの trait 行で持つ（既存 20・29・33・240・564・565 と同じ）。
#     PR #110 の指摘 2 件（586 の「野:対左 / 投:対右」・590 の「(代打)」）も同じ規約に揃える
#   - 構造化データ db/import/thbig2026/thbig2026_cards.json（PDF の文字層。card_seq = 596 + PDF 上の位置）
RSpec.describe "THBIG2026 の取り込み用 CSV" do
  IMPORT_T26 = Rails.root.join("db/import")
  def t26_table(name) = CSV.read(IMPORT_T26.join("#{name}.csv"), headers: true, encoding: "UTF-8")

  let(:cards) { t26_table("player_cards") }
  let(:by_seq) { cards.to_h { |r| [ r["card_seq"].to_i, r ] } }
  let(:new_rows) { cards.select { |r| r["card_source"] == "THBIG2026" } }
  let(:old_rows) { cards.select { |r| r["card_source"] == "2025THBIG" } }
  let(:json) { JSON.parse(File.read(IMPORT_T26.join("thbig2026/thbig2026_cards.json"))) }
  let(:child_names) { %w[player_card_defenses player_card_traits player_card_abilities player_card_exclusive_catchers] }

  # 2 枚持ちの 9 人: 背番号 => 名前
  PAIRS_T26 = {
    "1" => "霧雨 魔理沙", "129" => "天弓 千亦", "15" => "比那名居 天子", "138" => "飯綱丸 龍", "41" => "古明地 さとり",
    "76" => "聖 白蓮", "143" => "宮出口 瑞霊", "118" => "玉造 魅須丸", "120" => "庭渡 久侘歌"
  }.freeze

  it "171 枚で card_seq は 596〜766 を 1 枚ずつ。全体は 1〜766 が欠けも重複もなく、2025THBIG は 162 枚のまま" do
    expect(new_rows.map { |r| r["card_seq"].to_i }).to eq((596..766).to_a)
    expect(cards.map { |r| r["card_seq"].to_i }).to eq((1..766).to_a)
    expect(old_rows.map { |r| r["card_seq"].to_i }).to eq((1..162).to_a)
    expect(new_rows.count { |r| r["card_type"] == "pitcher" }).to eq(78)
    expect(new_rows.count { |r| r["card_type"] == "batter" }).to eq(93)
  end

  it "2025THBIG の 162 枚と背番号・名前が 1 対 1 で、新しい名前・背番号は無い（Player は全て既存に付く）" do
    key = ->(r) { [ r["number"], r["name"] ] }
    expect(new_rows.map(&key).uniq.sort).to eq(old_rows.map(&key).sort)
  end

  it "2 枚持ち 9 人は同じ背番号・名前で card_type が pitcher と batter の 2 行（variant 空・マクロは背番号のまま）。ほかの 153 人は 1 枚" do
    groups = new_rows.group_by { |r| [ r["number"], r["name"] ] }
    expect(groups.select { |_, v| v.size > 1 }.keys.to_h).to eq(PAIRS_T26)
    groups.each do |_, rows|
      next if rows.size == 1

      expect(rows.map { |r| r["card_type"] }.sort).to eq(%w[batter pitcher])
      expect(rows.map { |r| r["variant"].to_s }.uniq).to eq([ "" ])
      expect(rows.map { |r| r["irc_macro_name"] }.uniq.size).to eq(1)
    end
    expect(groups.values.count { |v| v.size == 1 }).to eq(153)
  end

  it "投手カードは 4 列の打撃表と 20 行の投球表、野手カードは 5 列の打撃表で投球表は null。どちらも 20 行" do
    new_rows.each do |r|
      bt = JSON.parse(r["batting_table"])
      pt = JSON.parse(r["pitching_table"])
      expect(bt.size).to eq(20)
      expect(pt.size).to eq(20)
      if r["card_type"] == "pitcher"
        expect(bt.map(&:size).uniq).to eq([ 4 ])
        expect(pt.compact.size).to eq(20), "card_seq=#{r['card_seq']}"
      else
        expect(bt.map(&:size).uniq).to eq([ 5 ])
        expect(pt.compact).to be_empty, "card_seq=#{r['card_seq']}"
      end
    end
  end

  it "2025THBIG から写した 158 枚は、PDF から取り直す項目（走力・バント・盗塁・けが・疲労 P・表・バイオリズムの日付・利き手）以外が旧の行と同じ" do
    refetched = %w[card_seq card_source batting_table pitching_table speed bunt steal_start steal_end injury_rate starter_stamina relief_stamina
                   is_relief_only is_closer biorhythm_date_ranges throwing_hand batting_hand]
    old_by = old_rows.to_h { |r| [ r["card_seq"].to_i, r ] }
    json.select { |c| c["mode"] == "copy" }.each do |c|
      n = by_seq.fetch(c["card_seq"])
      o = old_by.fetch(c["old_seq"])
      (cards.headers - refetched).each do |col|
        next if c["rebuild"] == "traits" && col == "unique_traits"

        expect(n[col]).to eq(o[col]), "card_seq=#{c['card_seq']} #{col}"
      end
    end
  end

  it "PDF から取り直した値: 投手カードの走力・バント・盗塁は 1 に揃う（針妙丸のバントだけ 10）。2 枚持ちの野手カードは旧の値を引き継ぐ" do
    pit = new_rows.select { |r| r["card_type"] == "pitcher" }
    expect(pit.reject { |r| r["card_seq"] == "599" }.map { |r| r.values_at("speed", "bunt", "steal_start", "steal_end") }.uniq).to eq([ %w[1 1 1 1] ])
    expect(by_seq[599].values_at("name", "bunt")).to eq([ "少名 針妙丸", "10" ])
    expect(by_seq[758].values_at("name", "card_type", "speed", "bunt", "steal_start", "steal_end")).to eq([ "霧雨 魔理沙", "batter", "4", "1", "9", "15" ])
  end

  it "けがの訂正（Operator 2026-12-11）: さとりは投手・野手とも 4（野手の PDF は 5）、白蓮は投手・野手とも 5（PDF のまま）" do
    sat = new_rows.select { |r| r["name"] == "古明地 さとり" }
    bya = new_rows.select { |r| r["name"] == "聖 白蓮" }
    expect(sat.map { |r| [ r["card_type"], r["injury_rate"] ] }.sort).to eq([ %w[batter 4], %w[pitcher 4] ])
    expect(bya.map { |r| [ r["card_type"], r["injury_rate"] ] }.sort).to eq([ %w[batter 5], %w[pitcher 5] ])
    expect(JSON.parse(File.read(IMPORT_T26.join("thbig2026/thbig2026_cards.json"))).select { |c| c["number"] == "41" }.map { |c| c["injury_rate"] }.sort).to eq([ 4, 5 ])
  end

  it "投球表の誤植の訂正（Operator 2026-12-11）: 村紗 水蜜（678）の 13 行目は PDF の「#3」でなく「3」。JSON は PDF のまま" do
    table = JSON.parse(by_seq[678]["pitching_table"])
    expect(by_seq[678]["name"]).to eq("村紗 水蜜")
    expect(table[12]).to eq("3")
    expect(table.flatten.grep(/\A#/)).to be_empty
    pdf = json.find { |c| c["number"] == "63" }
    expect(pdf["pitching_table"][12]).to eq("#3")
  end

  it "疲労 P: メルラン・プリズムリバーは先発 5（Operator 2026-12-15: 12/12 版 PDF が 5。12/11 版の 6 は誤り）。千亦の投手カードは救援専用 1R。ほか 1 枚の疲労 P は旧のまま" do
    mer = new_rows.find { |r| r["name"] == "メルラン・プリズムリバー" }
    expect(mer.values_at("starter_stamina", "relief_stamina")).to eq([ "5", nil ])
    tm = new_rows.find { |r| r["name"] == "天弓 千亦" && r["card_type"] == "pitcher" }
    expect(tm.values_at("is_relief_only", "relief_stamina", "starter_stamina")).to eq([ "true", "1", nil ])
  end

  it "バイオリズムの日付 4 枚（チルノ・エタニティラルバ・摩多羅 隠岐奈・藤原 妹紅）が PDF の新しい日付" do
    ranges = new_rows.select { |r| %w[チルノ エタニティラルバ 摩多羅\ 隠岐奈 藤原\ 妹紅].include?(r["name"]) }.to_h { |r| [ r["name"], JSON.parse(r["biorhythm_date_ranges"]) ] }
    expect(ranges["チルノ"]).to include("7/20~8/6")
    expect(ranges["エタニティラルバ"]).to include("7/20~8/6")
    expect(ranges["摩多羅 隠岐奈"]).to include("7/20~8/6")
    expect(ranges["藤原 妹紅"]).to eq([ "6/6~7/22" ])
  end

  describe "二刀流の特徴は role つきの trait 行" do
    let(:traits) { t26_table("player_card_traits") }
    def tr(seq) = traits.select { |r| r["card_seq"].to_i == seq }.map { |r| r.values_at("trait_definition_name", "condition_name", "role", "sort_order") }

    it "少名 針妙丸（599）: 野:対右 → batter、投:対左 → pitcher。「打ち出の小槌」の文は生テキスト（語彙に無い）" do
      expect(tr(599)).to eq([ %w[対右] + [ nil, "batter", "0" ], %w[対左] + [ nil, "pitcher", "1" ] ])
      expect(by_seq[599]["unique_traits"]).to eq("【打ち出の小槌】先発出場時のみ試合出場可能")
    end

    it "PR #110 の指摘: 九十九 伽奈（586）の「野:対左 / 投:対右」は role つき、ルーミア（590）の「(代打)」は条件なしの特徴「代打」（AMB-61。107 と同じ形）" do
      expect(tr(586)).to eq([ %w[対左] + [ nil, "batter", "0" ], %w[対右] + [ nil, "pitcher", "1" ] ])
      expect(by_seq[586]["unique_traits"]).to be_nil
      expect(tr(590)).to eq([ [ "代打", nil, nil, "0" ], [ "対右", nil, nil, "1" ] ])
      expect(by_seq[590]["unique_traits"]).to be_nil
      expect(tr(107).first(2)).to eq(tr(590))
    end

    it "比那名居 天子の野手カードの「三振抗議退場」は語彙に無いので生テキスト（旧の「暴言退場」と同じ扱い）" do
      row = new_rows.find { |r| r["name"] == "比那名居 天子" && r["card_type"] == "batter" }
      expect(row["unique_traits"]).to eq("三振抗議退場")
    end
  end

  it "野手カードの position は PDF の印字のまま（8 枚は「投手」、千亦だけ「内野手」）。守備の無い野手カード 3 枚（さとり・白蓮・久侘歌）は defenses が 0 行" do
    batters = new_rows.select { |r| PAIRS_T26.key?(r["number"]) && r["card_type"] == "batter" }
    expect(batters.map { |r| [ r["name"], r["position"] ] }.reject { |_, p| p == "投手" }).to eq([ [ "天弓 千亦", "内野手" ] ])
    defs = t26_table("player_card_defenses").map { |r| r["card_seq"].to_i }
    none = batters.select { |r| defs.exclude?(r["card_seq"].to_i) }.map { |r| r["name"] }
    expect(none).to match_array(%w[古明地\ さとり 聖\ 白蓮 庭渡\ 久侘歌])
  end

  it "5 本の CSV の子の行は、全て CSV にある card_seq を指す" do
    seqs = cards.map { |r| r["card_seq"] }.to_set
    child_names.each do |name|
      expect(t26_table(name).map { |r| r["card_seq"] }.reject { |s| seqs.include?(s) }).to be_empty, name
    end
  end

  it "生成器の語彙に無い記述は 2 件だけ（針妙丸の小槌の文・天子の三振抗議退場）" do
    out = IO.popen([ "ruby", Rails.root.join("scripts/generate_thbig2026_cards.rb").to_s, "--report" ], &:read)
    unknown = out.lines.grep(/\AUNKNOWN/)
    expect(unknown.size).to eq(2), unknown.join
    expect(out).to include("rows=171")
  end
end
