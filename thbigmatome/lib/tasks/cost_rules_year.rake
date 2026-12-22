require "csv"

# コスト表の版に、ルールの年の印（costs.rules_year）を付ける（cmd_3000）。設計: context/thbig-dugout-cost-version-impl-design.md §4.2・§4.3
# 本番の順（推す）: contract:stamp_rules_year（日程の印）→ cost:stamp_rules_year（コストの印）。逆順だと、その間は今のチームの現在日以降が旧版で数えられる。
namespace :cost do
  desc <<~DESC
    新しいコスト表の版（印が空で start_date >= FROM の行が 1 行に決まる時だけ）に、ルールの年の印（rules_year）を付ける。名前では決めない。
    既定は dry-run（何を付けるかを出すだけ。DB は変わらない）。
      bundle exec rake cost:stamp_rules_year
      APPLY=1 REVERT_OUT=/path/revert.csv bundle exec rake cost:stamp_rules_year   # 実行。戻し用 CSV（REVERT_OUT）が必須
    絞り込み（任意）: YEAR=2027（既定は最新の年）  FROM=YYYY-MM-DD（既定 2026-12-19。その年のルールが始まった実際の日付）  COST_ID=（候補が 2 行以上の時の指定）
    戻す: bundle exec rake cost:revert_rules_year_stamp   （REVERT_CSV=戻し用 CSV。APPLY=1 で実行、無ければ dry-run）
  DESC
  task stamp_rules_year: :environment do
    apply = ENV["APPLY"] == "1"
    abort "APPLY=1 には REVERT_OUT=<戻し用 CSV のパス> が必要です（元の印を残すため）" if apply && ENV["REVERT_OUT"].blank?

    result = CostRulesYearStamp.new(year: ENV["YEAR"].presence, from: ENV["FROM"].presence, cost_id: ENV["COST_ID"].presence).apply!(dry_run: !apply)
    File.open(ENV["REVERT_OUT"], "w") { |f| CostRulesYearStamp.revert_csv(result, f) } if apply

    puts "# cost:stamp_rules_year (#{apply ? 'APPLY' : 'dry-run。DB は変わっていない'})"
    puts "戻し用 CSV: #{ENV['REVERT_OUT']}" if apply
    puts "結果: #{result.status} year=#{result.year} cost_id=#{result.cost_id.inspect} #{result.cost_name}"
    puts "  候補が 2 行以上です。COST_ID= で行を指定してください: #{result.candidate_ids.join(', ')}" if result.status == "ambiguous"
    puts "  その年の版がまだ無い（印が空で start_date >= FROM の行が無い）" if result.status == "no_candidate"
  end

  desc "cost:stamp_rules_year の戻し用 CSV（REVERT_CSV）で印を戻す。APPLY=1 で実行、無ければ dry-run"
  task revert_rules_year_stamp: :environment do
    path = ENV["REVERT_CSV"].presence or abort "REVERT_CSV=<戻し用 CSV のパス> が必要です"
    apply = ENV["APPLY"] == "1"
    results = CostRulesYearStamp.revert!(CSV.read(path, headers: true).map(&:to_h), dry_run: !apply)

    puts "# cost:revert_rules_year_stamp (#{apply ? 'APPLY' : 'dry-run。DB は変わっていない'})"
    puts "対象: #{results.size}"
    results.group_by { |r| r[:status] }.sort.each { |status, group| puts "  #{status}: #{group.size}" }
    results.reject { |r| r[:status] == "restored" }.each { |r| puts "  #{r[:status]}: cost=#{r[:cost_id]} #{r[:reason]}" }
  end
end
