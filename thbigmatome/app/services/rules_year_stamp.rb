require "csv"

# 各チームの「現在日以降」の日程の行に、ルールの年の印（rules_year）を付ける（cmd_2010 / subtask_2010b。契約の切り替えの設計 §5 の J1）。
#
# 今のチームの日程の行は全部 null（2026 までのルール）で、新しい日程表の行にしか 2027 の印は付かない。コスト会議の後、各チームの次の試合から
# 契約・DH 常時あり・オープナー +1 を 2027 のルールで動かすために、現在日（DATE で上書き）以降の行へ印を付ける（Operator 2026-12-11）。
#   - 現在日より前の行は触れない（2026 のまま）。印以外の列（designated_hitter_enabled など）は書き換えない
#   - 既に同じ印の行・別の印の行は付け直さない（印が違う行は一覧に出す）。印を付けるのは null の行だけ
#   - 有効なチーム（teams.is_active）でシーズンのあるものだけ
# dry-run は同じ経路を流して巻き戻す。戻す（revert）は戻し用 CSV の行 id の印を、まだ付けた値のままのものだけ元（null）へ戻す
class RulesYearStamp
  Row = Struct.new(:team_id, :team_name, :season_id, :schedule_id, :date, :from_rules_year, :to_rules_year, :status, :reason, keyword_init: true)

  PLAN_HEADERS = %w[team_id team season_id schedule_id date from to status reason].freeze
  REVERT_HEADERS = %w[team_id season_id schedule_id date from to].freeze

  def initialize(year: nil, team_ids: nil, date: nil)
    @year = Integer(year || RuleSet.latest.year)
    raise ArgumentError, "unknown rules year: #{@year}" unless RuleSet.years.include?(@year)

    @team_ids = Array(team_ids).presence&.map(&:to_i)
    @date = date&.to_date
  end

  # 印を付ける行（読むだけ）。status は "stamp"（付ける）か "skip"（付けない。理由つき）
  def plan
    teams.flat_map do |team|
      season = team.season
      from_date = @date || season.current_date
      season.season_schedules.where("date >= ?", from_date).order(:date, :id).map do |schedule|
        row = Row.new(team_id: team.id, team_name: team.name, season_id: season.id, schedule_id: schedule.id, date: schedule.date,
                      from_rules_year: schedule.rules_year, to_rules_year: @year)
        if schedule.rules_year.nil?
          row.status = "stamp"
        elsif schedule.rules_year == @year
          row.status = "skip"
          row.reason = "already_stamped"
        else
          row.status = "skip"
          row.reason = "other_rules_year (#{schedule.rules_year})"
        end
        row
      end
    end
  end

  def apply!(dry_run: true)
    rows = plan
    ActiveRecord::Base.transaction do
      ids = rows.select { |r| r.status == "stamp" }.map(&:schedule_id)
      SeasonSchedule.where(id: ids, rules_year: nil).update_all(rules_year: @year) # 検証・コールバックを通さない（印以外の列に触れない）
      rows.each { |r| r.status = dry_run ? "dry_run_ok" : "applied" if r.status == "stamp" }
      raise ActiveRecord::Rollback if dry_run
    end
    rows
  end

  def self.revert!(entries, dry_run: true)
    results = []
    ActiveRecord::Base.transaction do
      entries.each do |entry|
        schedule = SeasonSchedule.find_by(id: entry["schedule_id"])
        to = entry["to"].presence&.to_i
        from = entry["from"].presence&.to_i
        results << if schedule.nil?
          { schedule_id: entry["schedule_id"], status: "skip", reason: "schedule_missing" }
        elsif schedule.rules_year != to
          { schedule_id: schedule.id, status: "skip", reason: "rules_year_changed_since (now #{schedule.rules_year.inspect})" }
        else
          schedule.update_columns(rules_year: from)
          { schedule_id: schedule.id, status: "restored", reason: nil }
        end
      end
      raise ActiveRecord::Rollback if dry_run
    end
    results
  end

  def self.plan_csv(rows, io)
    csv = CSV.new(io)
    csv << PLAN_HEADERS
    rows.each { |r| csv << [ r.team_id, r.team_name, r.season_id, r.schedule_id, r.date, r.from_rules_year, r.to_rules_year, r.status, r.reason ] }
  end

  def self.revert_csv(rows, io)
    csv = CSV.new(io)
    csv << REVERT_HEADERS
    rows.select { |r| %w[applied dry_run_ok].include?(r.status) }.each do |r|
      csv << [ r.team_id, r.season_id, r.schedule_id, r.date, r.from_rules_year, r.to_rules_year ]
    end
  end

  private

  def teams
    scope = Team.where(is_active: true).includes(:season)
    scope = scope.where(id: @team_ids) if @team_ids
    scope.order(:id).select(&:season)
  end
end
