# コスト表（costs）の版を、時点から 1 つ引く道具（cmd_3000。設計: context/thbig-dugout-cost-version-impl-design.md §1・§2）。
# DB を持たない値の道具（RuleSet と同じ置き場）。コスト表は数行なので、作る時に全部読み込み、以後は問い合わせない。
# 1 回のリクエスト・1 回の保存・1 回の rake で 1 つ作って使い回す（マスタの画面で版は変わるので、クラスには覚えさせない）。
#
# 版の決め方（costs.rules_year の印で引く）:
#   - 日程の行のルールの年（試合日のある処理）: for_rules_year(year)。nil は legacy
#   - 作成日（試合日の無い処理。シーズンの無いチームの所属の行）: for_created_at(time)。日本時間の日付にして、印の付いた版の start_date と比べる
# 印の無い版の start_date・end_date では決めない（end_date の穴や重なりで答えが変わらないようにする。CV-R04）。
class CostVersionResolver
  JST = "Asia/Tokyo"

  def initialize(costs = Cost.all.to_a)
    @costs = costs
    @stamped = costs.select(&:rules_year)
    @by_year = @stamped.index_by(&:rules_year)
  end

  # CV-R01・CV-R02。year が nil なら legacy。その年の版が無ければ、それより前の年の版、最後は legacy
  def for_rules_year(year)
    return legacy if year.nil?

    @by_year[year] || for_rules_year(@by_year.keys.select { |y| y < year }.max)
  end

  # CV-R03。印の無い版のうち、最初の印の版より前に始まるものから、start_date が最新のもの（同じなら id が大きい方）。
  # 印の無い版が無ければ、印の版のうち最も古いもの。版が 1 つも無ければ nil
  def legacy
    return @legacy if defined?(@legacy)

    first_stamped = @stamped.filter_map(&:start_date).min
    pool = @costs.reject(&:rules_year).select { |c| first_stamped.nil? || c.start_date.nil? || c.start_date < first_stamped }
    @legacy = pool.max_by { |c| [ c.start_date || Date.new(0), c.id.to_i ] } ||
              @stamped.min_by { |c| [ c.start_date || Date.new(0), c.id.to_i ] }
  end

  # CV-R04。作成日（実際の時刻）から版を引く。シーズンの無いチームの所属の行だけが使う。time が nil なら今の時刻（まだ保存していない行）
  def for_created_at(time)
    for_rules_year(rules_year_on_real_date((time || Time.current).in_time_zone(JST).to_date))
  end

  # CV-R05。シーズンがあれば日程の経路だけ（date を省くと現在日）、無ければ作成日の経路だけ。日程の行が無い日付は legacy（CV-R06）
  def for_membership(team:, created_at:, date: nil)
    season = team.season
    return for_created_at(created_at) unless season

    for_rules_year(season.rule_set_on(date || season.current_date).year)
  end

  private

  # 実際の日付と costs.start_date を比べるのはここだけ（CV-INV03）
  def rules_year_on_real_date(date)
    @stamped.select { |c| c.start_date && c.start_date <= date }.map(&:rules_year).max
  end
end
