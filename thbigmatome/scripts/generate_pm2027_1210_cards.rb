# frozen_string_literal: true

# PM2027.pdf の 2026-12-10 版への追従（cmd_2007 / subtask_2007a）。
# 11/13 版の取り込み（scripts/generate_pm2027_cards.rb。card_seq 433〜576）の上に、次を足す。
#   1. 12/10 版にだけあるカード 18 枚と、中身が変わった 智夜 の新版 1 枚（card_seq 577〜595）の CSV 行
#   2. 既存行へのパッチ 3 件（db/import/pm2027/pm2027_1210_cards.json の patches）
#        - 440 智夜（旧版）は variant「旧」・名前「智夜 (旧)」を付けて、558 おくでら まさし は印だけ、公式戦使用不可（official_use_prohibited）にする。行は消さない
#        - 501 有原 翼（里ヶ浜）の背番号 10→6（取り込みが背番号として持つのは irc_macro_name）
#
# 使い方（thbigmatome/ で）:
#   ruby scripts/generate_pm2027_1210_cards.rb            # 5 本の CSV に書く（何度流しても同じ結果）
#   ruby scripts/generate_pm2027_1210_cards.rb --report   # 書かずに、パッチ・語彙に無い記述の一覧を出す
#
# 触るのは card_seq 577〜595 の行とパッチの 3 行だけ。433〜576 のその他の行と、596 以降（THBIG2026）は読み書きともに変えない。
# 旧の generate_pm2027_cards.rb は、CSV に team_label 列が増えた（cmd_1901）後は往復検査で止まるので、そのままでは流れない。
# 流すと 433〜576 を作り直してこのパッチを消すことにもなるため、流さないこと。

require "csv"
require "json"
require_relative "generate_pm2027_cards"

module Pm2027v1210
  DATA = File.join(Pm2027::DATA_DIR, "pm2027_1210_cards.json")
  FILES = Pm2027::FILES

  def self.read_text(key) = File.read(File.join(Pm2027::IMPORT_DIR, FILES[key]))

  # 既存 CSV をヘッダ込みで読み、往復して元の文字列に戻ることを確かめる（戻らないなら既存行を壊す恐れがあるので止まる）
  def self.table(key)
    text = read_text(key)
    sep = text.include?("\r\n") ? "\r\n" : "\n"
    header = CSV.parse_line(text.lines.first)
    rows = CSV.parse(text, headers: true).map(&:to_h)
    roundtrip = CSV.generate_line(header, row_sep: sep) + rows.map { |r| line(header, r, sep) }.join
    raise "#{FILES[key]}: 既存行を CSV で往復すると元と一致しない" unless roundtrip == text

    [ header, sep, rows ]
  end

  def self.line(header, hash, sep) = CSV.generate_line(header.map { |c| Pm2027.blank_nil(hash[c]) }, row_sep: sep)

  def self.json_hash_list(list)
    "[" + list.map { |h| "{" + h.map { |k, v| "#{k.to_json}: #{v.to_json}" }.join(", ") + "}" }.join(", ") + "]"
  end

  class Generator
    attr_reader :rows, :children, :report

    def initialize
      doc = JSON.parse(File.read(DATA))
      @cards = doc["cards"]
      @patches = doc["patches"]
      @base_seq = doc["base_seq"]
      @tables = FILES.keys.to_h { |k| [ k, Pm2027v1210.table(k) ] }
      @cards_rows = @tables[:cards][2]
      known = @cards_rows.flat_map { |r| [ r["name"], r["base_player_name"] ] }.compact
      known += @cards_rows.map { |r| r["name"].to_s.sub(/\s*[（(][^()（）]+[）)]\z/, "") }
      @builder = Pm2027::Builder.new(known.uniq)
      @report = []
      @children = { defenses: [], traits: [], abilities: [], catchers: [] }
      @rows = []
    end

    def run
      @cards.each_with_index do |card, i|
        seq = @base_seq + i
        raise "card_seq 不一致: #{card['card_seq']} != #{seq}" unless card["card_seq"] == seq

        build(card, seq)
      end
      self
    end

    def build(card, seq)
      meta = card["csv"]
      # 二刀流の打撃表は、5 列目の 8〜19 行が文字層では空（投球表の値だけが印字される）。既存の PM2027 の二刀流（564 など）と同じく K で埋める
      if card["kind"] == "twoway"
        card = card.merge("batting_table" => card["batting_table"].map { |r| r[4].to_s.empty? ? r[0, 4] + [ "K" ] : r })
      end
      b = @builder.base_row(card)
      row = @tables[:cards][0].to_h { |c| [ c, nil ] }.merge(b)
      row["card_seq"] = seq.to_s
      row["card_source"] = Pm2027::SOURCE
      row["name"] = meta["name"]
      row["variant"] = meta["variant"]
      row["base_player_name"] = meta["base_player_name"]
      row["team_label"] = meta["team_label"]
      row["official_use_prohibited"] = meta["official_use_prohibited"] ? "true" : "false"
      if row["injury_rate"].nil?
        row["injury_rate"] = "7" # PDF にけがの数字が印字されていないカードは 7（11/13 版と同じ扱い）
        @report << [ seq, "けがの数字の印字なし → 7" ]
      end
      twoway(card, row) if card["kind"] == "twoway"
      if card["biorhythm"]
        row["biorhythm_period"] = card["biorhythm"]["period"]
        row["biorhythm_date_ranges"] = card["biorhythm"]["ranges"].to_json
      end
      row["injury_traits"] = Pm2027v1210.json_hash_list(card["injury_traits"]) if card["injury_traits"]
      t = @builder.traits_of(card)
      row["unique_traits"] = t[:unique].empty? ? nil : t[:unique].join("\n")
      @rows << row
      @builder.defenses(card).each { |d| @children[:defenses] << d.merge("card_seq" => seq.to_s) }
      t[:traits].each_with_index do |(name, cond, _, role), j|
        @children[:traits] << { "card_seq" => seq.to_s, "trait_definition_name" => name, "condition_name" => cond, "role" => role, "sort_order" => j.to_s }
      end
      t[:abilities].each_with_index do |name, j|
        @children[:abilities] << { "card_seq" => seq.to_s, "ability_definition_name" => name, "condition_name" => nil, "role" => nil, "sort_order" => j.to_s }
      end
      t[:catchers].each { |raw| @children[:catchers] << { "card_seq" => seq.to_s, "catcher_name_raw" => @builder.resolve_catcher(raw) } }
    end

    # 二刀流（「1 2 3 4 5|P」の表）。既存の PM2027 の二刀流（新田 美奈子・初瀬 麻里安・真白 玲）と同じ作り:
    #   card_type は pitcher・is_pitcher は true。疲労 P が 1 つの数字なら、先発は 4〜9・救援は 0〜3（PlayerCard の検査）で振り分ける
    #   （新田 美奈子の 1・初瀬 麻里安の 2 は救援。「5/1」なら先発 5・救援 1）
    def twoway(card, row)
      row["is_pitcher"] = "true"
      row["card_type"] = "pitcher"
      fat = card["fatigue"] || {}
      if fat["starter"] && !fat["relief"] && fat["starter"] <= 3
        row["starter_stamina"] = nil
        row["relief_stamina"] = fat["starter"].to_s
      end
      @report << [ row["card_seq"], "二刀流: card_type pitcher・疲労P #{card['fatigue_raw']} → 先発 #{row['starter_stamina'].inspect}・救援 #{row['relief_stamina'].inspect}" ]
    end

    # パッチ（既存行の項目の書き換え）。変更前の値が想定どおりか確かめる（食い違うなら CSV が別の版なので止まる）
    def apply_patches
      @patches.each do |p|
        row = @cards_rows.find { |r| r["card_seq"] == p["card_seq"].to_s } or raise "パッチの対象が無い: #{p['card_seq']}"
        p["was"].each do |col, val| # 変更前（または適用済みの）行が想定した行か。名前と、書き換える項目の変更前の値
          ok = [ val, p["set"][col] ].include?(row[col])
          raise "パッチの対象が想定と違う: card_seq=#{p['card_seq']} #{col}=#{row[col].inspect}（想定 #{val.inspect}）" unless ok
        end
        p["set"].each do |col, val|
          @report << [ p["card_seq"], "#{col}: #{row[col].inspect} → #{val.inspect}" ]
          row[col] = val
        end
      end
    end

    # 新しい本文。433〜576 は変えず、577 以降を作り直した行に差し替える
    def merged(key)
      header, sep, existing = @tables[key]
      # 577〜595 だけを作り直す。596 以降（THBIG2026。scripts/generate_thbig2026_cards.rb）は読み書きともに変えない
      kept = existing.reject { |r| (@base_seq...(@base_seq + @cards.size)).cover?(r["card_seq"].to_i) }
      added = key == :cards ? @rows : @children.fetch(key)
      # original_kind（cmd_3106。コスト検索ツールの区分）はこの生成の対象外なので、今の CSV の値を引き継ぐ
      if key == :cards && header.include?("original_kind")
        kinds = existing.to_h { |r| [ r["card_seq"], r["original_kind"] ] }
        added = added.map { |r| r.merge("original_kind" => kinds[r["card_seq"]]) }
      end
      body = (kept + added).each_with_index.sort_by { |r, i| [ r["card_seq"].to_i, i ] }.map(&:first)
      CSV.generate_line(header, row_sep: sep) + body.map { |r| Pm2027v1210.line(header, r, sep) }.join
    end
  end

  def self.main(argv)
    gen = Generator.new.run
    gen.apply_patches
    if argv.include?("--report")
      gen.report.each { |r| puts r.inspect }
      gen.instance_variable_get(:@builder).unknown.each { |r| puts "UNKNOWN #{r.inspect}" }
      puts "rows=#{gen.rows.size} " + gen.children.map { |k, v| "#{k}=#{v.size}" }.join(" ")
      return
    end
    outputs = FILES.keys.to_h { |k| [ k, gen.merged(k) ] } # 5 本とも組み立ててから書く（途中で止まって半端な状態を残さない）
    outputs.each { |k, text| File.write(File.join(Pm2027::IMPORT_DIR, FILES[k]), text) }
    puts "wrote: cards=#{gen.rows.size} " + gen.children.map { |k, v| "#{k}=#{v.size}" }.join(" ")
  end
end

Pm2027v1210.main(ARGV) if $PROGRAM_NAME == __FILE__
