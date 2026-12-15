#!/usr/bin/env ruby
# frozen_string_literal: true

# 暦の表（biorhythms）の取り込み CSV を、出どころから作る（cmd_2020 / 設計書 context/thbig-dugout-biorhythm-display-design.md §5.1）。
# Rails は読まない単体のスクリプト。出力は 2 つ:
#   db/import/biorhythm/biorhythm_calendars.csv                        … 取り込み rake（import:biorhythm_calendars）の入力
#   spec/fixtures/files/biorhythm/xls_2026_schedule_sekki.csv          … 新日程表の xls の日程表シートの「節気」列（全日照合の spec 用）
#   spec/fixtures/files/biorhythm/macro_observed_days.csv              … マクロが実際に出した（月日, 季節名）の組（旧日程の照合の spec 用。IRC ログの個人名・時刻は入れない）
#
# 出どころ（パスは環境変数で渡す。リポジトリには入れない）:
#   XLS_BIO_CSV       新日程表の xls「バイオリズム」シートの CSV（Windows の LibreOffice で xls を CSV へ出したもの）
#   XLS_SCHEDULE_CSV  同じ xls の「日程表」シートの CSV
#   IRC_LOG_DIR       IRC ログのフォルダ（試合ルールのマクロの応答「設定【M月D日】季節【節気：…】」を読む）
#
# xls を CSV にする手順（Windows の LibreOffice。全シートが「<入力名>-<シート名>.csv」で出る）:
#   soffice.exe --headless --convert-to 'csv:Text - txt - csv (StarCalc):44,34,76,1,,0,false,true,false,false,false,-1' --outdir <出力先> <xls>
#
# 使い方:
#   XLS_BIO_CSV=... XLS_SCHEDULE_CSV=... IRC_LOG_DIR=... ruby scripts/generate_biorhythm_calendars.rb          # 2 つの CSV を書く
#   同上 ruby scripts/generate_biorhythm_calendars.rb --check                                                    # 書かず、今の CSV と一致するかだけ見る
#
# 旧日程（2016 年の日付）の表は「試合ルールのマクロの表」。マクロの応答から節気ごとの最初の日を取り、観測できない所は下の FILLED で埋める。
#   節気の最終日 = 次の節気の初日の前日。土用の最終日 = 立夏・立秋・立冬の前日（新日程の xls と同じ関係）。
#   観測できない行（basis が macro_filled）は未確認として CSV に残す。
# 新日程（2026 年の日付）の表は xls の「バイオリズム」シートの開始日・最終日をそのまま使う。名前は「春の土用・夏の土用・秋の土用」に揃える（xls の「冬土用」は秋の土用）。

require "csv"
require "date"
require "fileutils"
require "set"

module BiorhythmCalendarGenerator
  ROOT = File.expand_path("..", __dir__)
  OUT_CSV = File.join(ROOT, "db/import/biorhythm/biorhythm_calendars.csv")
  OUT_XLS_SCHEDULE = File.join(ROOT, "spec/fixtures/files/biorhythm/xls_2026_schedule_sekki.csv")
  OUT_MACRO_DAYS = File.join(ROOT, "spec/fixtures/files/biorhythm/macro_observed_days.csv")
  HEADERS = %w[calendar_year kind name start_date end_date basis].freeze

  SEKKI = %w[春分 清明 穀雨 立夏 小満 芒種 夏至 小暑 大暑 立秋 処暑 白露 秋分 寒露 霜降 立冬].freeze
  DOYO = %w[春の土用 夏の土用 秋の土用].freeze
  XLS_DOYO_NAMES = { "春土用" => "春の土用", "夏土用" => "夏の土用", "冬土用" => "秋の土用" }.freeze

  OLD_YEAR = 2016 # ペナント日程表の日付の年
  NEW_YEAR = 2026 # 新日程表の日付の年

  # マクロで観測できない初日。春分は日程の初日（3/25）で切れて見えるだけ、寒露・霜降・立冬・秋の土用はマクロの応答が無い
  # （寒露・霜降・立冬は 2016 年の天文計算の値と新日程の xls が同じ、秋の土用は旧マスタ・カード・xls が同じ 10/20）。
  FILLED_STARTS = {
    "春分" => [ 3, 20 ], "寒露" => [ 10, 8 ], "霜降" => [ 10, 23 ], "立冬" => [ 11, 7 ], "秋の土用" => [ 10, 20 ]
  }.freeze
  # 土用の最終日を決める節気（その節気の初日の前日まで）
  DOYO_ENDS_BEFORE = { "春の土用" => "立夏", "夏の土用" => "立秋", "秋の土用" => "立冬" }.freeze
  # 立冬の最終日（xls の立冬は 11/7〜11/21 の 15 日。旧日程は 11/1 まで）
  LAST_SEKKI_DAYS = 15

  module_function

  # ---- 旧日程: マクロの応答 ----
  # 「設定【M月D日(補足)】」の後に「季節【節気：該当】」が 1 つ以上並ぶ行。土用の日は季節【】が 2 つ並ぶ
  LINE = /設定【(\d{1,2})月(\d{1,2})日[^】]*】(?:\([^)]*\))?((?:季節【[^】]*】)+)/
  SEASON = /季節【([^：】]+)：/

  def macro_observations(log_dir)
    obs = Hash.new { |h, k| h[k] = Set.new }
    lines = 0
    Dir.glob(File.join(log_dir, "**", "*.txt")).sort.each do |f|
      File.foreach(f, encoding: "UTF-8") do |line|
        line = line.scrub
        next unless (m = LINE.match(line))
        lines += 1
        m[3].scan(SEASON) { |(name)| obs[name] << [ m[1].to_i, m[2].to_i ] }
      end
    end
    raise "IRC ログに設定【】季節【】の行が無い: #{log_dir}" if lines.zero?
    [ obs, lines ]
  end

  def macro_days_rows(log_dir)
    obs, = macro_observations(log_dir)
    obs.flat_map { |name, set| set.map { |m, d| [ m, d, name ] } }.sort_by { |m, d, name| [ m, d, name ] }
  end

  def old_rows(log_dir)
    obs, lines = macro_observations(log_dir)
    unknown = obs.keys - SEKKI - DOYO
    raise "知らない季節名: #{unknown.inspect}" unless unknown.empty?
    starts = {}
    basis = {}
    (SEKKI + DOYO).each do |name|
      seen = obs[name].min
      if FILLED_STARTS.key?(name)
        starts[name] = FILLED_STARTS[name]
        basis[name] = "macro_filled"
        # 観測できているのに食い違うなら、埋め方が間違っている（春分は日程の初日で切れるので、観測の最初の日が埋めた日より後なのは正常）
        raise "#{name}: マクロの観測 #{seen.inspect} が埋めた初日 #{starts[name].inspect} より前" if seen && (seen <=> starts[name]) < 0
      else
        raise "#{name}: マクロの観測が無く FILLED_STARTS にも無い" unless seen
        starts[name] = seen
        basis[name] = "macro_observed"
      end
    end
    date = ->(md) { Date.new(OLD_YEAR, md[0], md[1]) }
    rows = []
    SEKKI.each_with_index do |name, i|
      s = date.call(starts[name])
      e = i + 1 < SEKKI.size ? date.call(starts[SEKKI[i + 1]]) - 1 : s + LAST_SEKKI_DAYS - 1
      rows << [ OLD_YEAR, "sekki", name, s, e, basis[name] ]
    end
    DOYO.each do |name|
      s = date.call(starts[name])
      e = date.call(starts[DOYO_ENDS_BEFORE.fetch(name)]) - 1
      # 土用の最終日はマクロで確かめられた日（最大）以上であること。8/6 はマクロの観測が無いので埋めた値になる
      last_seen = obs[name].max
      raise "#{name}: 最終日 #{e} がマクロの観測 #{last_seen.inspect} より前" if last_seen && date.call(last_seen) > e
      b = (basis[name] == "macro_observed" && !(last_seen && date.call(last_seen) == e)) ? "macro_filled" : basis[name]
      rows << [ OLD_YEAR, "doyo", name, s, e, b ]
    end
    [ rows, lines ]
  end

  # ---- 新日程: xls ----
  def parse_xls_date(s)
    Date.strptime(s.to_s.strip, "%Y/%m/%d")
  end

  def new_rows(bio_csv)
    rows = []
    CSV.foreach(bio_csv, encoding: "UTF-8") do |r|
      name = r[1].to_s.strip
      next if name.empty? || name == "雨季" # 雨季は天候チェック（11.07）の話でバイオリズムではない
      if SEKKI.include?(name)
        rows << [ NEW_YEAR, "sekki", name, parse_xls_date(r[2]), parse_xls_date(r[3]), "xls" ]
      elsif XLS_DOYO_NAMES.key?(name)
        rows << [ NEW_YEAR, "doyo", XLS_DOYO_NAMES[name], parse_xls_date(r[2]), parse_xls_date(r[3]), "xls" ]
      else
        raise "xls の知らない行: #{r.inspect}"
      end
    end
    missing = (SEKKI + DOYO) - rows.map { |r| r[2] }
    raise "xls に無い名前: #{missing.inspect}" unless missing.empty?
    rows
  end

  # xls の日程表シート（日付は M/D、節気名は 3 列目。年は 1 行目の A 列）
  def xls_schedule_rows(schedule_csv)
    csv = CSV.read(schedule_csv, encoding: "UTF-8")
    year = csv[0][0].to_i
    raise "日程表の年が読めない: #{csv[0][0].inspect}" unless year == NEW_YEAR
    csv.drop(1).filter_map do |r|
      next unless r[1].to_s =~ %r{\A(\d{1,2})/(\d{1,2})\z}
      [ Date.new(year, $1.to_i, $2.to_i).iso8601, r[2].to_s.strip ]
    end
  end

  def csv_text(headers, rows)
    CSV.generate { |c| c << headers; rows.each { |r| c << r.map { |v| v.is_a?(Date) ? v.iso8601 : v } } }
  end

  def build
    env = ->(k) { ENV[k].to_s.empty? ? abort("環境変数 #{k} が要る（冒頭のコメントを読む）") : ENV[k] }
    old, lines = old_rows(env.call("IRC_LOG_DIR"))
    new_ = new_rows(env.call("XLS_BIO_CSV"))
    sched = xls_schedule_rows(env.call("XLS_SCHEDULE_CSV"))
    macro = macro_days_rows(env.call("IRC_LOG_DIR"))
    [ csv_text(HEADERS, old + new_), csv_text(%w[date sekki], sched), csv_text(%w[month day name], macro), lines ]
  end
end

if $PROGRAM_NAME == __FILE__
  cal, sched, macro, lines = BiorhythmCalendarGenerator.build
  if ARGV.include?("--check")
    ok = File.read(BiorhythmCalendarGenerator::OUT_CSV) == cal && File.read(BiorhythmCalendarGenerator::OUT_XLS_SCHEDULE) == sched &&
         File.read(BiorhythmCalendarGenerator::OUT_MACRO_DAYS) == macro
    puts ok ? "一致（マクロの応答 #{lines} 行）" : "不一致"
    exit(ok ? 0 : 1)
  end
  [ [ BiorhythmCalendarGenerator::OUT_CSV, cal ], [ BiorhythmCalendarGenerator::OUT_XLS_SCHEDULE, sched ], [ BiorhythmCalendarGenerator::OUT_MACRO_DAYS, macro ] ].each do |path, text|
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, text)
    puts "wrote #{path.sub("#{BiorhythmCalendarGenerator::ROOT}/", '')}"
  end
  puts "マクロの応答 #{lines} 行を読んだ"
end
