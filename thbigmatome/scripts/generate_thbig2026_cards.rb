# frozen_string_literal: true

# THBIG2026.pdf（171 枚・19 ページ）の CSV 行を作って db/import/*.csv の末尾に足す（cmd_2009 / subtask_2009b）。
# card_seq は 596〜766（PDF 上の位置の順。596 + idx）、出典は THBIG2026。
#
# 使い方（thbigmatome/ で）:
#   ruby scripts/generate_thbig2026_cards.rb            # 5 本の CSV に書く（何度流しても同じ結果。596 以降だけを毎回作り直す）
#   ruby scripts/generate_thbig2026_cards.rb --report   # 書かずに、変更・訂正・語彙に無い記述の一覧を出す
#
# 入力: db/import/thbig2026/thbig2026_cards.json（PDF の文字層から作った 171 枚。README.md 参照）と、現行の CSV の 2025THBIG 行。
#
# 作り方（2 通り）:
#   - copy（158 枚）: 2025THBIG の同じ選手（背番号と名前が一致）の行と子表を写し、card_seq と出典だけ変える。
#     PDF から取り直して上書きするのは打撃表・投球表・走力・バント・盗塁・けが・疲労 P・バイオリズムの日付だけ。
#     読み直しで直した特徴・条件・けがの文などを失わないため。針妙丸だけは特徴が変わったので特徴の行を作り直す。
#   - build（13 枚）: 2 枚持ちの 9 人のうち、旧に無かったカード（野手 9 枚）と、旧で 1 枚に両方を持っていた 4 人の投手カード。
#     PDF の JSON から作る（Pm2027::Builder を共用）。語彙に無い記述は定義を作らず unique_traits に生テキストで残す。
#   - 2 枚持ちは同じ背番号・名前で card_type が pitcher と batter の 2 行（variant 空）。ハチナイの二刀流と同じ形。
#   - 野手カードの position は PDF の印字のまま（投手）。取り込みは position を使わない（守備位置は defenses から入る）。
#
# 触るのは card_seq 596 以降の行だけ。1〜595 は読み書きともに変えない。
# 577〜595（PM2027 の 12/10 版）は scripts/generate_pm2027_1210_cards.rb が書く（こちらも 596 以降は触らない）。

require "csv"
require "json"
require_relative "generate_pm2027_1210_cards"

module Thbig2026
  SOURCE = "THBIG2026"
  OLD_SOURCE = "2025THBIG"
  BASE_SEQ = 596
  DATA = File.join(Pm2027::IMPORT_DIR, "thbig2026", "thbig2026_cards.json")
  FILES = Pm2027::FILES

  # PDF の誤植の訂正（Operator 2026-12-11「誤植：さとりは怪我特徴4、白蓮は6に統一される」→「白蓮は5でいいよ」）。
  # 白蓮は PDF の投手・野手とも 5 でそのままなので訂正は無い。さとりは投手カードが 4・野手カードが 5 と食い違い、4 に揃える。
  # { 背番号 => { 項目 => [PDF の値, 訂正後の値] } }。PDF の値が [PDF の値] と違う（すでに訂正後と同じを含む）時は、訂正後の値と同じなら何もせず、
  # どちらでもなければ止まる（PDF が別の版に変わった）。
  CORRECTIONS = {
    "41" => { "injury_rate" => [ 5, 4 ] },
    "12" => { "starter_stamina" => [ 6, 5 ] }
  }.freeze
  CORRECTION_SOURCE = "Operator 2026-12-11 誤植の訂正"
  # 背番号ごとの出典（無ければ CORRECTION_SOURCE）。メルランの疲労 P: 12/11 版 PDF は 6・12/12 版 PDF（THBIG2026 (4).pdf）は 5・2025THBIG も 5
  CORRECTION_SOURCES = {
    "12" => "Operator 2026-12-15 の判断「メルランは 5 が正解」。12/12 版 PDF は 5（取り込みに使った 12/11 版は 6）"
  }.freeze

  # 打撃表・投球表の 1 行の誤植の訂正（Operator 2026-12-11「村紗 水蜜の投球表 13 行目の #3 は誤植で 3」）。
  # { 背番号 => { 表の名前 => { 行（0 始まり）=> [PDF の値, 訂正後の値] } } }。構造化データ（JSON）は PDF のまま残し、CSV へ写す時に直す。
  TABLE_CORRECTIONS = {
    "63" => { "pitching_table" => { 12 => [ "#3", "3" ] } }
  }.freeze

  # 取り込み済みの CSV に既にある値と PDF の値で食い違った時に、PDF を正として書き換える項目
  OVERWRITE = %w[speed bunt steal_start steal_end injury_rate starter_stamina relief_stamina is_relief_only is_closer].freeze

  def self.fatigue(raw)
    return {} if raw.nil?

    if (m = raw.match(/\A(\d+)([RC]?)\z/))
      n = m[1].to_i
      case m[2]
      when "R" then { "starter" => nil, "relief" => n, "relief_only" => true, "closer" => false }
      when "C" then { "starter" => nil, "relief" => n, "relief_only" => false, "closer" => true }
      else
        # 疲労 P が 1 つの数字: 先発は 4〜9・救援は 0〜3（PlayerCard の検査）で振り分ける
        n <= 3 ? { "starter" => nil, "relief" => n, "relief_only" => false, "closer" => false } : { "starter" => n, "relief" => nil, "relief_only" => false, "closer" => false }
      end
    elsif (m = raw.match(%r{\A(\d+)/(\d+)\z}))
      { "starter" => m[1].to_i, "relief" => m[2].to_i, "relief_only" => false, "closer" => false }
    else
      raise "疲労 P が読めない: #{raw}"
    end
  end

  class Generator
    attr_reader :rows, :children, :report

    def initialize
      @cards = JSON.parse(File.read(DATA))
      @tables = FILES.keys.to_h { |k| [ k, Pm2027v1210.table(k) ] }
      @cards_rows = @tables[:cards][2]
      @old = @cards_rows.select { |r| r["card_source"] == OLD_SOURCE }.to_h { |r| [ r["card_seq"].to_i, r ] }
      known = @cards_rows.flat_map { |r| [ r["name"], r["base_player_name"] ] }.compact
      known += @cards_rows.map { |r| r["name"].to_s.sub(/\s*[（(][^()（）]+[）)]\z/, "") }
      @builder = Pm2027::Builder.new(known.uniq)
      @report = []
      @children = { defenses: [], traits: [], abilities: [], catchers: [] }
      @rows = []
    end

    def run
      raise "card_seq の数が合わない: #{@cards.size}" unless @cards.size == 171

      @cards.each_with_index do |card, i|
        seq = BASE_SEQ + i
        raise "card_seq 不一致: #{card['card_seq']} != #{seq}" unless card["card_seq"] == seq

        apply_table_corrections(card, seq)
        card["mode"] == "copy" ? build_copy(card, seq) : build_new(card, seq)
      end
      self
    end

    def old_children(key, old_seq) = @tables[key][2].select { |r| r["card_seq"] == old_seq.to_s }

    # ---- copy ----
    def build_copy(card, seq)
      @current_seq = seq
      old = @old.fetch(card["old_seq"])
      raise "背番号が違う: #{old['number']} #{card['number']}" unless old["number"].to_s == card["number"].to_s
      raise "card_type が違う: #{seq}" unless old["card_type"] == card["card_type"]

      row = old.dup
      row["card_seq"] = seq.to_s
      row["card_source"] = SOURCE
      row["team_label"] = nil
      throwing, batting = @builder.hands(card)
      @report << [ seq, "利き手が旧と違う" ] unless [ row["throwing_hand"], row["batting_hand"] ] == [ throwing, batting ]
      row["throwing_hand"] = throwing
      row["batting_hand"] = batting

      fat = Thbig2026.fatigue(card["fatigue_raw"])
      new_vals = {
        "speed" => card["speed"], "bunt" => card["bunt"], "steal_start" => card["steal"][0], "steal_end" => card["steal"][1],
        "injury_rate" => card["injury_rate"] || old["injury_rate"], # PDF にけがの数字が無いカード（渡里 ニナ。「けが100日」のみ）は旧の 0 のまま
        "starter_stamina" => fat["starter"], "relief_stamina" => fat["relief"],
        "is_relief_only" => (fat["relief_only"] ? true : false).to_s, "is_closer" => (fat["closer"] ? true : false).to_s
      }
      apply_corrections(card, seq, new_vals)
      new_vals.each do |col, val|
        next if Pm2027.blank_nil(row[col]) == Pm2027.blank_nil(val)

        @report << [ seq, "#{col}: #{row[col].inspect} → #{Pm2027.blank_nil(val).inspect}（PDF）" ]
        row[col] = val
      end
      row["batting_table"] = table_text(old["batting_table"], card["batting_table"])
      row["pitching_table"] = card["pitching_table"] ? table_text(old["pitching_table"], card["pitching_table"]) : old["pitching_table"]
      bio_ranges(card, row, seq)
      children = %i[defenses traits abilities catchers].to_h { |k| [ k, old_children(k, card["old_seq"]).map { |r| r.to_h.merge("card_seq" => seq.to_s) } ] }
      check_defenses(card, seq, children[:defenses])
      rebuild(card, row, children, seq) if card["rebuild"]
      @rows << row
      children.each { |k, list| @children[k].concat(list) }
    end

    # 旧と同じ値の表は旧の文字列を使う（書式まで同じに保つ）
    def table_text(old_text, rows)
      return old_text if old_text && JSON.parse(old_text) == rows

      @report << [ @current_seq, "打撃表・投球表が旧と違う" ] if old_text
      Pm2027.json_table(rows)
    end

    def check_defenses(card, seq, defs)
      cur = defs.map { |d| [ d["position"], d["range_value"].to_i, d["error_rank"], Pm2027.blank_nil(d["throwing"]) ] }.sort_by(&:to_s)
      pdf = card["defense"].map { |d| [ d["position"], d["range"], d["error_rank"], Pm2027.blank_nil(d["throwing"]) ] }.sort_by(&:to_s)
      raise "守備が旧と PDF で違う: card_seq=#{seq} #{cur.inspect} / #{pdf.inspect}" unless cur == pdf
    end

    # バイオリズム: 期間名は旧のまま。日付の範囲は PDF を正にする（チルノ・エタニティラルバ・摩多羅 隠岐奈・藤原 妹紅が 1 日ずれた）
    def bio_ranges(card, row, seq)
      lines = card["trait_lines"]
      i = lines.index("バイオリズム:")
      return unless i

      ranges = []
      j = i + 2
      while j < lines.size && lines[j] =~ %r{\A\((\d+/\d+~\d+/\d+)\)\z}
        ranges << Regexp.last_match(1)
        j += 1
      end
      period = lines[i + 1]
      raise "バイオリズムの期間名が旧と違う: #{seq} #{row['biorhythm_period']} #{period}" unless row["biorhythm_period"] == period

      cur = JSON.parse(row["biorhythm_date_ranges"].to_s.empty? ? "[]" : row["biorhythm_date_ranges"])
      return if cur == ranges

      @report << [ seq, "biorhythm_date_ranges: #{cur.inspect} → #{ranges.inspect}（PDF）" ]
      row["biorhythm_date_ranges"] = ranges.to_json
    end

    # 特徴・能力が変わった枚数だけ PDF から作り直す（守備・専属捕手・けがは旧のまま）
    #   "traits": 特徴・能力・生テキスト（針妙丸）。 "abilities": 能力だけ（野手カードができた 5 人の投手カードで「代打可」が消える。魅須丸は牽制○が付く）
    def rebuild(card, row, children, seq)
      t = @builder.traits_of(card)
      if card["rebuild"] == "abilities"
        old = children[:abilities].map { |r| r["ability_definition_name"] }
        children[:abilities] = t[:abilities].each_with_index.map { |name, j| { "card_seq" => seq.to_s, "ability_definition_name" => name, "condition_name" => nil, "role" => nil, "sort_order" => j.to_s } }
        @report << [ seq, "能力を作り直し: #{old.inspect} → #{t[:abilities].inspect}（PDF）" ]
        return
      end
      row["unique_traits"] = t[:unique].empty? ? nil : t[:unique].join("\n")
      children[:traits] = t[:traits].each_with_index.map { |(name, cond, _, role), j| { "card_seq" => seq.to_s, "trait_definition_name" => name, "condition_name" => cond, "role" => role, "sort_order" => j.to_s } }
      children[:abilities] = t[:abilities].each_with_index.map { |name, j| { "card_seq" => seq.to_s, "ability_definition_name" => name, "condition_name" => nil, "role" => nil, "sort_order" => j.to_s } }
      @report << [ seq, "特徴を作り直し: #{card['trait_lines'].inspect}" ]
    end

    def apply_table_corrections(card, seq)
      (TABLE_CORRECTIONS[card["number"].to_s] || {}).each do |table, rows|
        rows.each do |i, (pdf, fixed)|
          cell = card[table] && card[table][i]
          raise "表の訂正の前提が崩れた: #{seq} #{table}[#{i}] PDF=#{cell.inspect}" unless [ pdf, fixed ].include?(cell)
          next if cell == fixed

          @report << [ seq, "訂正 #{table}[#{i}]: PDF #{pdf} → #{fixed}（出典: #{CORRECTION_SOURCE}）" ]
          card[table] = card[table].dup.tap { |t| t[i] = fixed }
        end
      end
    end

    def apply_corrections(card, seq, vals)
      (CORRECTIONS[card["number"].to_s] || {}).each do |col, (pdf, fixed)|
        raise "訂正の前提が崩れた: #{seq} #{col} PDF=#{vals[col].inspect}" unless [ pdf, fixed ].include?(vals[col])
        next if vals[col] == fixed

        @report << [ seq, "訂正 #{col}: PDF #{vals[col]} → #{fixed}（出典: #{CORRECTION_SOURCES.fetch(card['number'].to_s, CORRECTION_SOURCE)}）" ]
        vals[col] = fixed
      end
    end

    # ---- build ----
    def build_new(card, seq)
      kind = card["card_type"]
      c = card.merge("kind" => kind, "fatigue" => Thbig2026.fatigue(card["fatigue_raw"]),
                     "defense" => card["defense"].map { |d| d.merge("range_value" => d["range"]) })
      b = @builder.base_row(c)
      row = @tables[:cards][0].to_h { |col| [ col, nil ] }.merge(b)
      vals = { "injury_rate" => card["injury_rate"] }
      apply_corrections(card, seq, vals)
      row["injury_rate"] = vals["injury_rate"]
      row["card_seq"] = seq.to_s
      row["card_source"] = SOURCE
      row["name"] = card["name"]
      row["official_use_prohibited"] = "false"
      if kind == "pitcher" && (f = c["fatigue"]) && f["starter"].nil? && f["relief"] && !f["relief_only"] && !f["closer"]
        row["starter_stamina"] = nil
      end
      t = @builder.traits_of(c)
      row["unique_traits"] = t[:unique].empty? ? nil : t[:unique].join("\n")
      @rows << row
      @builder.defenses(c).each { |d| @children[:defenses] << d.merge("card_seq" => seq.to_s) }
      t[:traits].each_with_index do |(name, cond, _, role), j|
        @children[:traits] << { "card_seq" => seq.to_s, "trait_definition_name" => name, "condition_name" => cond, "role" => role, "sort_order" => j.to_s }
      end
      t[:abilities].each_with_index do |name, j|
        @children[:abilities] << { "card_seq" => seq.to_s, "ability_definition_name" => name, "condition_name" => nil, "role" => nil, "sort_order" => j.to_s }
      end
      t[:catchers].each { |raw| @children[:catchers] << { "card_seq" => seq.to_s, "catcher_name_raw" => @builder.resolve_catcher(raw) } }
      @report << [ seq, "build: #{card['name']} #{kind} 守備#{card['defense'].size} 特徴#{t[:traits].size} 能力#{t[:abilities].size} 生テキスト#{t[:unique].inspect}" ]
    end

    # 596 以降を作り直した行に差し替えた本文（1〜595 は変えない）
    def merged(key)
      header, sep, existing = @tables[key]
      kept = existing.reject { |r| r["card_seq"].to_i >= BASE_SEQ }
      added = key == :cards ? @rows : @children.fetch(key)
      body = kept + added
      CSV.generate_line(header, row_sep: sep) + body.map { |r| Pm2027v1210.line(header, r, sep) }.join
    end
  end

  def self.main(argv)
    gen = Generator.new.run
    if argv.include?("--report")
      gen.report.each { |r| puts r.inspect }
      gen.instance_variable_get(:@builder).unknown.each { |r| puts "UNKNOWN #{r.inspect}" }
      puts "rows=#{gen.rows.size} " + gen.children.map { |k, v| "#{k}=#{v.size}" }.join(" ")
      return
    end
    outputs = FILES.keys.to_h { |k| [ k, gen.merged(k) ] } # 5 本とも組み立ててから書く
    outputs.each { |k, text| File.write(File.join(Pm2027::IMPORT_DIR, FILES[k]), text) }
    puts "wrote: cards=#{gen.rows.size} " + gen.children.map { |k, v| "#{k}=#{v.size}" }.join(" ")
  end
end

Thbig2026.main(ARGV) if $PROGRAM_NAME == __FILE__
