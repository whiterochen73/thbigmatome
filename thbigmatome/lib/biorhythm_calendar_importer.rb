require "csv"

# バイオリズムの暦の表（biorhythms）の取り込み（cmd_2020。rake import:biorhythm_calendars と db/seeds.rb が使う）。
# 入力は db/import/biorhythm/biorhythm_calendars.csv（scripts/generate_biorhythm_calendars.rb が出どころから作る）。
#
# 鍵は (calendar_year, name)。何度流しても同じ結果になる。CSV に無い既存の行（2025 年の旧マスタなど）には触れない（消すのは rake biorhythm:purge_legacy）。
# CSV の中身を全部検査してから書く（kind・名前・日付・暦の年・同じ暦の名前の重複・同じ種別の期間の重なり。既存の行との重なりも）。
# 1 行ずつ更新すると途中で重なる入れ替えも、最終の表が正しければ通す（行ごとの検証を通さずに書く。検査は上で済ませている）。
# apply: false は transaction で流して戻す（件数は実適用と同じ）。
class BiorhythmCalendarImporter
  DEFAULT_PATH = "db/import/biorhythm/biorhythm_calendars.csv".freeze
  REQUIRED_COLUMNS = %w[calendar_year kind name start_date end_date].freeze
  Result = Struct.new(:created, :updated, :unchanged, :applied, keyword_init: true)

  # CSV を取り込めない時（何も書かない）
  class InvalidCalendar < StandardError; end

  def self.call(path: nil, apply: true, out: $stdout)
    new(path: path, apply: apply, out: out).call
  end

  def initialize(path: nil, apply: true, out: $stdout)
    @path = (path.presence || Rails.root.join(DEFAULT_PATH)).to_s
    @apply = apply
    @out = out
  end

  def call
    rows = parse(@path)
    validate!(rows)
    result = Result.new(created: 0, updated: 0, unchanged: 0, applied: @apply)
    ActiveRecord::Base.transaction(requires_new: true) do
      rows.each { |r| write(r, result) }
      raise ActiveRecord::Rollback unless @apply
    end
    @out.puts "# biorhythm calendars: #{rows.size} 行 created=#{result.created} updated=#{result.updated} unchanged=#{result.unchanged}"
    result
  end

  private

  Row = Struct.new(:line, :calendar_year, :kind, :name, :start_date, :end_date, keyword_init: true) do
    def label = "#{line} 行目 #{calendar_year}/#{name}"
  end

  def parse(path)
    raise InvalidCalendar, "CSV が見つからない: #{path}" unless File.file?(path)

    table = CSV.read(path, headers: true, encoding: "UTF-8")
    missing = REQUIRED_COLUMNS - table.headers.compact
    raise InvalidCalendar, "CSV に必要な列が無い: #{missing.join(', ')}" unless missing.empty?

    table.each_with_index.map do |r, i|
      line = i + 2
      Row.new(line: line, calendar_year: Integer(r["calendar_year"].to_s, 10, exception: false), kind: r["kind"].to_s.strip,
              name: Biorhythm.canonical_name(r["name"]), start_date: date(r["start_date"], line), end_date: date(r["end_date"], line))
    end
  end

  def date(value, line)
    Date.iso8601(value.to_s.strip)
  rescue ArgumentError, Date::Error
    raise InvalidCalendar, "#{line} 行目: 日付を読めない（YYYY-MM-DD）: #{value.inspect}"
  end

  def validate!(rows)
    names = { "sekki" => Biorhythm::CALENDAR_SEKKI_NAMES, "doyo" => Biorhythm::DOYO_NAMES }
    rows.each do |r|
      raise InvalidCalendar, "#{r.label}: calendar_year が整数でない" unless r.calendar_year
      raise InvalidCalendar, "#{r.label}: kind は sekki か doyo（#{r.kind.inspect}）" unless Biorhythm::KINDS.include?(r.kind)
      raise InvalidCalendar, "#{r.label}: name が空" if r.name.blank?
      raise InvalidCalendar, "#{r.label}: 知らない名前 #{r.name}（#{r.kind} の名前: #{names[r.kind].join('・')}）" unless names[r.kind].include?(r.name)
      raise InvalidCalendar, "#{r.label}: 終了日が開始日より前（#{r.name} #{r.start_date}〜#{r.end_date}）" if r.start_date > r.end_date
      unless r.start_date.year == r.calendar_year && r.end_date.year == r.calendar_year
        raise InvalidCalendar, "#{r.label}: calendar_year #{r.calendar_year} と日付の年が合わない（#{r.start_date}〜#{r.end_date}）"
      end
    end
    dup = rows.group_by { |r| [ r.calendar_year, r.name ] }.find { |_, v| v.size > 1 }
    raise InvalidCalendar, "同じ暦に同じ名前が重複: #{dup[0].join('/')}（#{dup[1].map(&:line).join('・')} 行目）" if dup

    keys = rows.to_h { |r| [ [ r.calendar_year, r.name ], true ] }
    untouched = Biorhythm.all.reject { |b| keys.key?([ b.calendar_year, b.name ]) }
    rows.group_by(&:kind).each do |kind, same|
      spans = same.map { |r| [ r.start_date, r.end_date, r.label ] } + untouched.select { |b| b.kind == kind }.map { |b| [ b.start_date, b.end_date, "既存の #{b.calendar_year}/#{b.name}" ] }
      spans.sort_by(&:first).each_cons(2) do |a, b|
        raise InvalidCalendar, "同じ種別（#{kind}）で期間が重なる: #{a[2]}（〜#{a[1]}）と #{b[2]}（#{b[0]}〜）" if b[0] <= a[1]
      end
    end
  end

  def write(r, result)
    record = Biorhythm.find_by(calendar_year: r.calendar_year, name: r.name)
    if record.nil?
      Biorhythm.new(calendar_year: r.calendar_year, name: r.name, kind: r.kind, start_date: r.start_date, end_date: r.end_date).save!(validate: false)
      result.created += 1
    elsif record.kind == r.kind && record.start_date == r.start_date && record.end_date == r.end_date
      result.unchanged += 1
    else
      record.assign_attributes(kind: r.kind, start_date: r.start_date, end_date: r.end_date)
      record.save!(validate: false)
      result.updated += 1
    end
  end
end
