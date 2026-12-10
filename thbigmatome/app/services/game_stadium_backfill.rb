# 既存の試合日の stadium_code・local_stadium_name を埋める（cmd_2006。設計: context/thbig-dugout-stadium-selection-design.md §4）。
#
# 元の stadium（自由記述）は書き換えない。stadium_code が空で、stadium に値があるか game_log にマクロの球場の出力がある行が対象。
# stadium_code が入っている行には触らない（何度流しても同じ結果）。判定の順:
#   1. log      game_log にマクロの `球場【…】` の出力があれば、それを使う（対応表より優先）。地方球場は次の `球場【名前】` が地方球場名
#   2. table    stadium の文字列を GameStadium の名前・略称・球団名・地方球場名の一覧で引く
#   3. inferred 都市名など（東京・広島・市民・神戸 …）から推定して引く
#   4. skipped  どの一覧にも無い値（北海道・埼玉・未知の地方球場など）は埋めない。未知の値を地方球場にしない
# 書き込みは update_columns（updated_at を動かさない）。全体で 1 トランザクション。
class GameStadiumBackfill
  SOURCES = %w[log table inferred skipped].freeze
  LOG_PATTERN = /球場【([^】]*)】/

  # source: SOURCES のどれか。stadium_code / local_stadium_name: 入れる値（skipped は nil）。
  # log_code: ログから読んだ球場（無ければ nil）、table_code: 対応表で引いた球場（無ければ nil）。
  # conflict: ログと対応表がどちらも球場を決めていて、コードが食い違う。note: 補足（blank / unknown / log_ambiguous）
  Row = Struct.new(:id, :season_id, :team_id, :date, :original, :source, :stadium_code, :local_stadium_name,
                   :log_code, :table_code, :conflict, :note, keyword_init: true) do
    def skipped?
      source == "skipped"
    end

    def to_csv_h
      to_h.merge(conflict: conflict ? "yes" : "")
    end
  end

  attr_reader :rows

  def initialize(team_id: nil)
    @team_id = team_id.presence&.to_i
    @rows = []
  end

  # 対象を判定する（DB は書かない）
  def call
    scope = SeasonSchedule.where(stadium_code: nil)
                          .where("season_schedules.stadium IS NOT NULL OR season_schedules.game_log LIKE ?", "%球場【%")
                          .includes(:season).order(:id)
    scope = scope.joins(:season).where(seasons: { team_id: @team_id }) if @team_id
    @rows = scope.map { |schedule| judge(schedule) }
    self
  end

  def fills
    rows.reject(&:skipped?)
  end

  def skips
    rows.select(&:skipped?)
  end

  # { log:, table:, inferred:, skipped:, conflict: }（件数。0 の項目も出す）
  def summary
    SOURCES.index_with { |s| rows.count { |r| r.source == s } }.symbolize_keys.merge(conflict: rows.count(&:conflict))
  end

  # 書く（全体で 1 トランザクション）。stadium_code が空の行にだけ書く
  def apply!
    written = 0
    ActiveRecord::Base.transaction do
      fills.each do |row|
        schedule = SeasonSchedule.find(row.id)
        next if schedule.stadium_code.present?

        schedule.update_columns(stadium_code: row.stadium_code, local_stadium_name: row.local_stadium_name)
        written += 1
      end
    end
    written
  end

  # game_log のマクロの球場の出力を、順に [コード, 地方球場名] の並びで返す（読めたものだけ）
  def self.stadiums_in_log(log)
    return [] if log.blank?

    found = []
    after_local = false
    log.scan(LOG_PATTERN).each do |(body)|
      name = macro_name(body)
      hit = GameStadium.lookup(name)
      if after_local && !(hit&.stadium&.local? && hit.local_name.nil?)
        # 地方球場ルーレットの結果。名前だけが出る（球場の名前に見えても地方球場名として読む）
        found[-1] = [ GameStadium::LOCAL_CODE, name.first(SeasonSchedule::LOCAL_STADIUM_NAME_MAX) ]
        after_local = false
      elsif hit
        found << [ hit.stadium.code, hit.local_name ]
        after_local = hit.stadium.local? && hit.local_name.nil?
      end
    end
    found
  end

  # 「球場【地方球場(天然芝) 1112：ＨＲ９ 1314：ＨＲ８ ※…】」「球場【那覇市営奥武山野球場(沖縄セルラースタジアム那覇) ※選ばれた場合は…】」から名前だけを取る。
  # 表記はログのまま（全角半角・括弧を変えない。地方球場名にそのまま入るため）。芝の括弧・1112 以降・※の注記は名前に含めない
  def self.macro_name(body)
    name = body.sub(/[[:space:]]*1112[:：].*\z/m, "").sub(/[[:space:]]*※.*\z/m, "")
    name = name.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "").sub(/[(（](?:天然|人工)芝[)）]\z/, "")
    name.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "") # 名前の後ろが全角空白のマクロ（エスコンフィールド）もある
  end

  private

  def judge(schedule)
    original = schedule.stadium
    table = original.to_s.strip.empty? ? nil : GameStadium.lookup(original)
    log_hits = self.class.stadiums_in_log(schedule.game_log)
    log_codes = log_hits.map(&:first).uniq
    note = nil

    chosen_log = nil
    if log_codes.size == 1
      chosen_log = log_hits.reverse.find { |code, name| code == log_codes.first && (name || code != GameStadium::LOCAL_CODE) } || log_hits.last
    elsif log_codes.size > 1
      # 1 つのログに別々の球場の出力が並ぶ（振り直し）。対応表が引いた球場がその中にあれば、それを採る。無ければログでは決めない
      agreed = table && log_codes.include?(table.stadium.code) ? table.stadium.code : nil
      if agreed
        chosen_log = log_hits.reverse.find { |code, _| code == agreed }
      else
        note = "log_ambiguous"
      end
    end

    base = { id: schedule.id, season_id: schedule.season_id, team_id: schedule.season&.team_id, date: schedule.date,
             original: original, log_code: chosen_log&.first, table_code: table&.stadium&.code }

    if chosen_log
      code, name = chosen_log
      name ||= table.local_name if code == GameStadium::LOCAL_CODE && table&.stadium&.code == code
      conflict = !table.nil? && table.stadium.code != code
      return Row.new(**base, source: "log", stadium_code: code, local_stadium_name: code == GameStadium::LOCAL_CODE ? name : nil,
                     conflict: conflict, note: note)
    end

    if table
      return Row.new(**base, source: table.inferred ? "inferred" : "table", stadium_code: table.stadium.code,
                     local_stadium_name: table.local_name, conflict: false, note: note)
    end

    Row.new(**base, source: "skipped", stadium_code: nil, local_stadium_name: nil, conflict: false,
            note: note || (original.to_s.strip.empty? ? "blank" : "unknown"))
  end
end
