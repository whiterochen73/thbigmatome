require "csv"

# コスト表の版に、ルールの年の印（costs.rules_year）を付ける（cmd_3000。設計: context/thbig-dugout-cost-version-impl-design.md §4.2）。
#
# 名前（「2026年12月コスト改定」）では決めない（本番の行の名前が seed と同じとは限らない）。印が空で start_date >= FROM の行が 1 行に決まる時だけ書く。
#   - COST_ID を指定すればその行だけ（印が空でなければ止める）
#   - 候補が 0 行なら何も書かず「その年の版がまだ無い」と返す。2 行以上なら何も書かずに止め、候補の id を返す
#   - 同じ年の印が付いた行がすでにあれば、何もしない（2 回流しても同じ）
# FROM は版を引く処理の外で、値を書く時に 1 回だけ使う実際の日付（その年のルールが始まった日。既定 2026-12-19）。dry-run は書かずに結果だけを返す。
class CostRulesYearStamp
  DEFAULT_FROM = Date.new(2026, 12, 19)
  Result = Struct.new(:status, :year, :cost_id, :cost_name, :candidate_ids, keyword_init: true)

  REVERT_HEADERS = %w[cost_id name from to].freeze

  # コスト表の版が、ルールが始まった日（DEFAULT_FROM）以後に始まる版か。コスト検索ツールの書き出しが前の年の版を断るために使う。
  # costs.start_date と日付を比べる場所を増やさないため、ここに置く（CV-INV03）
  def self.started_from_default?(cost)
    cost&.start_date.present? && cost.start_date >= DEFAULT_FROM
  end

  # 断る理由に出す、版の名前と開始日
  def self.describe_version(cost)
    "#{cost.name}・開始日 #{cost.start_date || 'なし'}"
  end

  def initialize(year: nil, from: nil, cost_id: nil)
    @year = Integer(year || RuleSet.latest.year)
    raise ArgumentError, "unknown rules year: #{@year}" unless RuleSet.years.include?(@year)

    @from = from ? from.to_date : DEFAULT_FROM
    @cost_id = cost_id.presence&.to_i
  end

  # status: applied / dry_run_ok（書いた・書ける）、no_candidate / ambiguous / already_stamped / already_stamped_cost / cost_not_found（書かない）
  def apply!(dry_run: true)
    if @cost_id
      cost = Cost.find_by(id: @cost_id)
      return result("cost_not_found") unless cost
      return result("already_stamped_cost", cost) if cost.rules_year

      candidates = [ cost ]
    else
      candidates = Cost.where(rules_year: nil).where("start_date >= ?", @from).order(:start_date, :id).to_a
    end
    return result("already_stamped", Cost.find_by(rules_year: @year)) if Cost.exists?(rules_year: @year)
    return result("no_candidate") if candidates.empty?
    return result("ambiguous", nil, ids: candidates.map(&:id)) if candidates.size > 1

    cost = candidates.first
    Cost.where(id: cost.id, rules_year: nil).update_all(rules_year: @year) unless dry_run # 検証・コールバックを通さない（印以外の列に触れない）
    result(dry_run ? "dry_run_ok" : "applied", cost)
  end

  def self.revert!(entries, dry_run: true)
    results = []
    ActiveRecord::Base.transaction do
      entries.each do |entry|
        cost = Cost.find_by(id: entry["cost_id"])
        to = entry["to"].presence&.to_i
        from = entry["from"].presence&.to_i
        results << if cost.nil?
          { cost_id: entry["cost_id"], status: "skip", reason: "cost_missing" }
        elsif cost.rules_year != to
          { cost_id: cost.id, status: "skip", reason: "rules_year_changed_since (now #{cost.rules_year.inspect})" }
        else
          cost.update_columns(rules_year: from)
          { cost_id: cost.id, status: "restored", reason: nil }
        end
      end
      raise ActiveRecord::Rollback if dry_run
    end
    results
  end

  def self.revert_csv(result, io)
    csv = CSV.new(io)
    csv << REVERT_HEADERS
    csv << [ result.cost_id, result.cost_name, nil, result.year ] if %w[applied dry_run_ok].include?(result.status)
  end

  private

  def result(status, cost = nil, ids: nil)
    Result.new(status: status, year: @year, cost_id: cost&.id, cost_name: cost&.name, candidate_ids: ids)
  end
end
