# 二十四節気・土用の「暦の表」の 1 行（cmd_2020。設計書 context/thbig-dugout-biorhythm-display-design.md §5）。
#
# 表は日程ごとに持つ。calendar_year は暦の年で、日程表の日付の年（旧のペナント日程表は 2016、新日程表は 2026）。
# 旧日程の表は試合ルールのマクロの表、新日程の表は配布の xls の「バイオリズム」シート。取り込み元は db/import/biorhythm/biorhythm_calendars.csv
# （rake import:biorhythm_calendars。作り方は scripts/generate_biorhythm_calendars.rb）。
#
# INV-B01 表の範囲内の 1 日には節気がちょうど 1 つ / INV-B02 土用は 0 か 1 つ（kind ごとに期間の重なりを作らせない）
# INV-B05 表の範囲外の日は「節気なし」。近い行で埋めない / INV-B08 「冬土用」は「秋の土用」（名前を揃える）
class Biorhythm < ApplicationRecord
  KINDS = %w[sekki doyo].freeze
  # 表に載せる節気（春分〜立冬。日程の最後の日が 11/11 までなので立冬まで）
  CALENDAR_SEKKI_NAMES = %w[春分 清明 穀雨 立夏 小満 芒種 夏至 小暑 大暑 立秋 処暑 白露 秋分 寒露 霜降 立冬].freeze
  DOYO_NAMES = %w[春の土用 夏の土用 秋の土用].freeze
  # 二十四節気の全部。カードの記載として読める名前（表に行が無い節気は、表に無い日と同じく当たらないだけ）
  ALL_SEKKI_NAMES = %w[
    立春 雨水 啓蟄 春分 清明 穀雨 立夏 小満 芒種 夏至 小暑 大暑 立秋 処暑 白露 秋分 寒露 霜降 立冬 小雪 大雪 冬至 小寒 大寒
  ].freeze
  KNOWN_NAMES = (ALL_SEKKI_NAMES + DOYO_NAMES).freeze
  # xls・カードの別の書き方 → 表の名前（INV-B08）
  NAME_ALIASES = { "春土用" => "春の土用", "夏土用" => "夏の土用", "冬土用" => "秋の土用" }.freeze
  # 「春夏秋の土用」は 3 つの土用（INV-B06）
  DOYO_ALL_TERM = "春夏秋の土用".freeze

  # カードの biorhythm_period を読めない時（INV-B07）。取り込みは止め、表示は「読めない」と分かる形にする
  class UnreadablePeriod < StandardError; end
  # 同じ日に同じ種別の行が 2 行以上当たる時（表が壊れている。INV-B01/B02）
  class AmbiguousCalendar < StandardError; end

  # ある日の暦（保存しない）。sekki・doyo は Biorhythm か nil
  Day = Struct.new(:date, :sekki, :doyo) do
    def names = [ sekki&.name, doyo&.name ].compact
    def empty? = sekki.nil? && doyo.nil?
  end

  validates :name, presence: true, uniqueness: { scope: :calendar_year }
  validates :kind, inclusion: { in: KINDS }
  validates :calendar_year, presence: true
  validates :start_date, presence: true
  validates :end_date, presence: true
  validate :end_date_after_start_date
  validate :no_overlap_in_same_kind

  scope :covering, ->(date) { where("start_date <= ? AND end_date >= ?", date, date) }

  class << self
    # 表の名前に揃える（xls の「冬土用」→「秋の土用」。前後の空白は落とす）
    def canonical_name(name)
      n = name.to_s.strip
      NAME_ALIASES.fetch(n, n)
    end

    # date の日に当たる節気（1 つ）と土用（0 か 1 つ）。日付が表の範囲外・nil なら空の Day（近い行で埋めない）。
    # 当たる行が種別ごとに 2 行以上あれば表が壊れているので AmbiguousCalendar（黙って 1 つを選ばない）
    def on(date)
      date = coerce_date(date)
      return Day.new(date, nil, nil) if date.nil?

      rows = covering(date).order(:id).to_a.group_by(&:kind)
      %w[sekki doyo].each do |kind|
        next if rows.fetch(kind, []).size <= 1

        raise AmbiguousCalendar, "#{date} に当たる #{kind} の行が #{rows[kind].size} 行ある（#{rows[kind].map { |r| "#{r.calendar_year}/#{r.name}" }.join(', ')}）"
      end
      Day.new(date, rows.dig("sekki", 0), rows.dig("doyo", 0))
    end

    # 日付の並びをまとめて引く（日程の全日分を 1 回の問い合わせで）。{ Date => Day }。表の範囲外の日は空の Day。
    # 当たる行の数の扱いは on と同じ（種別ごとに 2 行以上なら AmbiguousCalendar）
    def days(dates)
      dates = dates.filter_map { |d| coerce_date(d) }.uniq
      return {} if dates.empty?

      rows = where("start_date <= ? AND end_date >= ?", dates.max, dates.min).order(:id).to_a
      dates.index_with do |date|
        hit = rows.select { |r| r.start_date <= date && date <= r.end_date }.group_by(&:kind)
        %w[sekki doyo].each do |kind|
          next if hit.fetch(kind, []).size <= 1

          raise AmbiguousCalendar, "#{date} に当たる #{kind} の行が #{hit[kind].size} 行ある（#{hit[kind].map { |r| "#{r.calendar_year}/#{r.name}" }.join(', ')}）"
        end
        Day.new(date, hit.dig("sekki", 0), hit.dig("doyo", 0))
      end
    end

    # カードの biorhythm_period を名前の並びにする（「・」区切り。「春夏秋の土用」は 3 つへ展開。xls の名前の別表記は揃える）。
    # 空なら []。知らない名前・知らない区切りは UnreadablePeriod（黙って空にしない）
    def term_names(period)
      text = period.to_s.strip
      return [] if text.empty?

      text.split("・", -1).flat_map do |token|
        raise UnreadablePeriod, "バイオリズムの期間を読めない: #{text.inspect}" if token.strip.empty?

        name = canonical_name(token)
        next DOYO_NAMES if name == DOYO_ALL_TERM

        raise UnreadablePeriod, "バイオリズムの期間を読めない: #{text.inspect}（知らない名前 #{name.inspect}）" unless KNOWN_NAMES.include?(name)

        [ name ]
      end
    end

    # memberships（player_card を持つ TeamMembership の並び）のうち、date の日に当たるカードの所属。
    # 判定に使う日付は呼び出し側が渡す（INV-B03: 自チームの season_schedules.date）。カード無し・記載なし・読めない記載は含めない
    def hit_memberships(memberships, date)
      day = date.is_a?(Day) ? date : on(date)
      memberships.select { |m| m.player_card&.biorhythm_status_on(day) == :hit }
    end

    private

    def coerce_date(value)
      case value
      when nil, "" then nil
      when Date then value
      when String then Date.iso8601(value)
      else value.to_date
      end
    end
  end

  private

  def end_date_after_start_date
    if start_date.present? && end_date.present? && start_date > end_date
      errors.add(:end_date, :after_start_date)
    end
  end

  # 同じ種別で期間が重なる行は作れない（1 日に当たる行を 1 つに保つ）
  def no_overlap_in_same_kind
    return if kind.blank? || start_date.blank? || end_date.blank? || start_date > end_date

    clash = Biorhythm.where(kind: kind).where.not(id: id).where("start_date <= ? AND end_date >= ?", end_date, start_date).first
    errors.add(:base, "期間が #{clash.calendar_year} 年の「#{clash.name}」（#{clash.start_date}〜#{clash.end_date}）と重なっている") if clash
  end
end
