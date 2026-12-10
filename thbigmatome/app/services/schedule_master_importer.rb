require "csv"

# 新日程表（2026 年発表の日程表。2026 年のコスト会議以降に始動するチームから適用）の日程マスタを取り込む（cmd_2008 / subtask_2008a）。
#
# 入力は xls の「日程表」シートを写した CSV（db/import/schedule_2027/schedule_2026_xls.csv。列は date / holiday（球場列の「休日」）/
# note（特記事項）/ game_no（試合数の通し番号））。xls は repo に置かない。変換の規則はここに 1 か所だけ書き、spec で固定する。
#
# 変換の規則（既存マスタ「ペナント日程表」（db/seeds.rb）と同じ語彙・付け方）
#   試合数が付いた日                         → game_day（交流戦の期間の中だけ interleague_game_day）
#   特記事項「予備日」「予備日N」              → reserve_day、priority は N（無印は 1）
#   特記事項「交流戦予備日N」                  → interleague_reserve_day、priority は N
#   特記事項「オールスター第１戦・第２戦・予備日」→ no_game_day（既存マスタのオールスター休みと同じ）
#   特記事項「予備日程期間」から最初のプレーオフ日の前日まで → reserve_day、priority は 11 から日付順（予備日 10 の次）
#   プレーオフの特記事項（予選B/TBG・WCPO/PO1st・PO2nd/3rd・チャンピオンシリーズ）→ playoff_day
#   上のどれでもない休日（「休日」・通常日程終了・交流戦日程終了・再調整免除期間・土用の日など）と、プレーオフの合間の空き日 → travel_day
# 土用は特記事項に出るが日の種類とは無関係（バイオリズム用）。表に無い特記事項・どれにも当たらない日は例外で止める（xls が変わったのに黙って流さない）。
class ScheduleMasterImporter
  SCHEDULE_NAME = "新日程表".freeze
  RULES_YEAR = 2027
  CSV_PATH = Rails.root.join("db/import/schedule_2027/schedule_2026_xls.csv")
  RESERVE_PERIOD_FIRST_PRIORITY = 11
  PLAYOFF_NOTES = [ "予選B/TBG", "WCPO/PO1st", "PO2nd/3rd", "チャンピオンシリーズ" ].freeze

  class UnknownRow < StandardError; end

  Row = Struct.new(:date, :date_type, :priority, :note, keyword_init: true)

  Result = Struct.new(:created, :updated, :unchanged, :deleted, :schedule_created, keyword_init: true)

  # CSV を読み、日付順の Row の配列にする（DB には触れない）
  def self.convert(path = CSV_PATH)
    raw = CSV.read(path, headers: true).map { |r| { date: Date.iso8601(r["date"]), holiday: r["holiday"].to_s, note: r["note"].to_s, game_no: r["game_no"].to_s } }
    interleague = interleague_range(raw)
    in_reserve_period = false
    next_reserve_priority = RESERVE_PERIOD_FIRST_PRIORITY
    raw.map do |r|
      note = r[:note]
      in_reserve_period = true if note == "予備日程期間"
      in_reserve_period = false if PLAYOFF_NOTES.include?(note)
      type, priority =
        if r[:game_no].present?
          [ interleague.cover?(r[:date]) ? "interleague_game_day" : "game_day", 1 ]
        elsif (m = note.match(/\A交流戦予備日([０-９0-9]+)\z/))
          [ "interleague_reserve_day", digits(m[1]) ]
        elsif (m = note.match(/\A予備日([０-９0-9]*)\z/))
          [ "reserve_day", m[1].empty? ? 1 : digits(m[1]) ]
        elsif note.start_with?("オールスター")
          [ "no_game_day", 1 ]
        elsif PLAYOFF_NOTES.include?(note)
          [ "playoff_day", 1 ]
        elsif in_reserve_period
          priority = next_reserve_priority
          next_reserve_priority += 1
          [ "reserve_day", priority ]
        elsif (r[:holiday] == "休日" && note.empty?) || trivial_note?(note)
          [ "travel_day", 1 ]
        elsif playoff_gap?(r, raw)
          [ "travel_day", 1 ]
        else
          raise UnknownRow, "分類できない日: #{r[:date]} 球場=#{r[:holiday].inspect} 特記=#{note.inspect}"
        end
      Row.new(date: r[:date], date_type: type, priority: priority, note: note)
    end
  end

  # 交流戦の期間（特記事項「M/D～交流戦日程」の日から「交流戦日程終了」の日まで）
  def self.interleague_range(raw)
    start_row = raw.find { |r| r[:note].match?(%r{\A\d+/\d+～交流戦日程\z}) } or raise UnknownRow, "交流戦の開始の印が無い"
    end_row = raw.find { |r| r[:note] == "交流戦日程終了" } or raise UnknownRow, "交流戦の終了の印が無い"
    (start_row[:date] + 1)..end_row[:date]
  end

  # 日付に影響しない特記事項（土用・再調整免除期間・通常日程終了・交流戦の開始/終了の印）
  def self.trivial_note?(note)
    note.include?("土用") || note == "AS前再調整免除期間" || note == "通常日程終了" || note == "交流戦日程終了" || note.match?(%r{\A\d+/\d+～交流戦日程\z})
  end

  # 最初のプレーオフ日より後で、何も書かれていない日（プレーオフの合間）
  def self.playoff_gap?(row, raw)
    first_playoff = raw.find { |r| PLAYOFF_NOTES.include?(r[:note]) }
    first_playoff && row[:date] > first_playoff[:date] && row[:note].empty? && row[:game_no].empty?
  end

  def self.digits(str)
    str.tr("０１２３４５６７８９", "0123456789").to_i
  end

  # 日程マスタ 1 本（名前で引く）を CSV の内容に揃える。冪等: 同じ内容なら何も書かない。他の日程マスタ・シーズンには触れない。
  # apply: false なら DB を書かず、書いたらどうなるかの件数だけ返す。
  def self.call(apply: false, path: CSV_PATH)
    rows = convert(path)
    attrs = { start_date: rows.first.date, end_date: rows.last.date, rules_year: RULES_YEAR }
    result = Result.new(created: 0, updated: 0, unchanged: 0, deleted: 0, schedule_created: false)
    ActiveRecord::Base.transaction do
      schedule = Schedule.find_by(name: SCHEDULE_NAME)
      result.schedule_created = schedule.nil?
      if schedule.nil?
        schedule = Schedule.new(name: SCHEDULE_NAME, **attrs)
        schedule.save! if apply
      elsif attrs.any? { |k, v| schedule[k] != v }
        schedule.update!(attrs) if apply
      end

      existing = schedule.persisted? ? schedule.schedule_details.index_by(&:date) : {}
      rows.each do |row|
        detail = existing.delete(row.date)
        if detail.nil?
          result.created += 1
          schedule.schedule_details.create!(date: row.date, date_type: row.date_type, priority: row.priority) if apply
        elsif detail.date_type == row.date_type && detail.priority == row.priority
          result.unchanged += 1
        else
          result.updated += 1
          detail.update!(date_type: row.date_type, priority: row.priority) if apply
        end
      end
      # CSV に無い日（この日程マスタの中だけ）
      result.deleted = existing.size
      existing.each_value(&:destroy!) if apply
    end
    result
  end
end
