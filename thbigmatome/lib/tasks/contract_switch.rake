require "csv"

# 2027 の契約の切り替え（cmd_2010）。設計: context/thbig-dugout-2027-contract-switch-design.md §6.5・§6.7
# 本番の順: THBIG2026 の取り込み → 新しいコスト表 → contract:stamp_rules_year → contract:switch_two_way → カードの付け替え
namespace :contract do
  list = ->(key) { ENV[key].to_s.split(",").map(&:strip).reject(&:empty?).presence }

  desc <<~DESC
    各チームの現在日以降の日程の行に、ルールの年の印（rules_year）を付ける（null の行だけ。ほかの列には触れない）。
    既定は dry-run（何行に付けるかを出すだけ。DB は変わらない）。
      bundle exec rake contract:stamp_rules_year
      OUT=/path/plan.csv bundle exec rake contract:stamp_rules_year
      APPLY=1 REVERT_OUT=/path/revert.csv bundle exec rake contract:stamp_rules_year   # 実行。戻し用 CSV（REVERT_OUT）が必須
    絞り込み（任意）: TEAM_IDS=1,2,3  DATE=YYYY-MM-DD（既定は各チームのシーズンの現在日）  YEAR=2027（既定は最新の年）
    戻す: bundle exec rake contract:revert_rules_year_stamp   （REVERT_CSV=戻し用 CSV。APPLY=1 で実行、無ければ dry-run）
  DESC
  task stamp_rules_year: :environment do
    apply = ENV["APPLY"] == "1"
    abort "APPLY=1 には REVERT_OUT=<戻し用 CSV のパス> が必要です（元の印を残すため）" if apply && ENV["REVERT_OUT"].blank?

    rows = RulesYearStamp.new(year: ENV["YEAR"].presence, team_ids: list.call("TEAM_IDS"), date: ENV["DATE"].presence).apply!(dry_run: !apply)
    File.open(ENV["REVERT_OUT"], "w") { |f| RulesYearStamp.revert_csv(rows, f) } if apply
    File.open(ENV["OUT"], "w") { |f| RulesYearStamp.plan_csv(rows, f) } if ENV["OUT"].present?

    puts "# contract:stamp_rules_year (#{apply ? 'APPLY' : 'dry-run。DB は変わっていない'})"
    puts "戻し用 CSV: #{ENV['REVERT_OUT']}" if apply
    puts "対象のチーム: #{rows.map(&:team_id).uniq.size} / 行: #{rows.size}"
    rows.group_by(&:status).sort.each { |status, group| puts "  #{status}: #{group.size}" }
    rows.reject { |r| %w[applied dry_run_ok].include?(r.status) }.group_by { |r| [ r.team_id, r.reason ] }.each do |(team_id, reason), group|
      puts "  skip: team=#{team_id} #{reason} #{group.size} 行"
    end
  end

  desc "contract:stamp_rules_year の戻し用 CSV（REVERT_CSV）で印を戻す。APPLY=1 で実行、無ければ dry-run"
  task revert_rules_year_stamp: :environment do
    path = ENV["REVERT_CSV"].presence or abort "REVERT_CSV=<戻し用 CSV のパス> が必要です"
    apply = ENV["APPLY"] == "1"
    results = RulesYearStamp.revert!(CSV.read(path, headers: true).map(&:to_h), dry_run: !apply)

    puts "# contract:revert_rules_year_stamp (#{apply ? 'APPLY' : 'dry-run。DB は変わっていない'})"
    puts "対象: #{results.size}"
    results.group_by { |r| r[:status] }.sort.each { |status, group| puts "  #{status}: #{group.size}" }
    results.reject { |r| r[:status] == "restored" }.each { |r| puts "  #{r[:status]}: schedule=#{r[:schedule_id]} #{r[:reason]}" }
  end

  desc <<~DESC
    二刀流選手の契約を二刀流契約へ一括で切り替える（各チームの現在日・試合前。カードは今のまま）。
    対象: 天弓 千亦・涼宮 ハルヒ（PM 以外のカードで登録している行）の二刀流以外の契約と、THBIG2026 で新たに二刀流になった 5 人の通常契約。
    魔理沙相当（2025 から両方を持つ扱い）の通常契約は書かず、現行契約を残す対象として一覧に出す。二刀流コストが空の行も書かず一覧に出す。
    既定は dry-run（同じ経路を流して巻き戻す。DB は変わらない）。
      bundle exec rake contract:switch_two_way
      OUT=/path/plan.csv bundle exec rake contract:switch_two_way
      APPLY=1 OUT=/path/plan.csv REVERT_OUT=/path/revert.csv bundle exec rake contract:switch_two_way   # 実行。戻し用 CSV（REVERT_OUT）が必須
    絞り込み（任意）: TEAM_IDS=1,2,3  MEMBERSHIP_IDS=10,11  DATE=YYYY-MM-DD（既定は各チームのシーズンの現在日）
                     CHARACTER_KEYS=古明地さとり,聖白蓮,...（新たに二刀流になった選手の一覧を差し替える）
    戻す: bundle exec rake contract:revert_two_way   （REVERT_CSV=戻し用 CSV。APPLY=1 で実行、無ければ dry-run）
  DESC
  task switch_two_way: :environment do
    apply = ENV["APPLY"] == "1"
    abort "APPLY=1 には REVERT_OUT=<戻し用 CSV のパス> が必要です（元の契約を残すため）" if apply && ENV["REVERT_OUT"].blank?

    rows = TwoWayContractSwitch.new(
      team_ids: list.call("TEAM_IDS"), membership_ids: list.call("MEMBERSHIP_IDS"), date: ENV["DATE"].presence, character_keys: list.call("CHARACTER_KEYS")
    ).apply!(dry_run: !apply)
    File.open(ENV["REVERT_OUT"], "w") { |f| TwoWayContractSwitch.revert_csv(rows, f) } if apply
    File.open(ENV["OUT"], "w") { |f| TwoWayContractSwitch.plan_csv(rows, f) } if ENV["OUT"].present?

    puts "# contract:switch_two_way (#{apply ? 'APPLY' : 'dry-run。DB は変わっていない'})"
    puts "戻し用 CSV: #{ENV['REVERT_OUT']}" if apply
    puts "対象の所属: #{rows.size}"
    rows.group_by(&:status).sort.each { |status, group| puts "  #{status}: #{group.size}" }
    rows.reject { |r| %w[applied dry_run_ok].include?(r.status) }.each do |r|
      puts "  #{r.status}: team=#{r.team_id} membership=#{r.membership_id} #{r.player_name} #{r.from_cost_type} -> #{r.reason}"
    end
    rows.select { |r| %w[applied dry_run_ok].include?(r.status) }.each do |r|
      puts "  切り替え: team=#{r.team_id} membership=#{r.membership_id} #{r.player_name} #{r.from_cost_type} cost #{r.cost_before}->#{r.cost_after} warnings=#{Array(r.warnings).join(' / ')}"
    end
  end

  desc "contract:switch_two_way の戻し用 CSV（REVERT_CSV）で契約を戻す。APPLY=1 で実行、無ければ dry-run"
  task revert_two_way: :environment do
    path = ENV["REVERT_CSV"].presence or abort "REVERT_CSV=<戻し用 CSV のパス> が必要です"
    apply = ENV["APPLY"] == "1"
    results = TwoWayContractSwitch.revert!(CSV.read(path, headers: true).map(&:to_h), dry_run: !apply)

    puts "# contract:revert_two_way (#{apply ? 'APPLY' : 'dry-run。DB は変わっていない'})"
    puts "対象: #{results.size}"
    results.group_by { |r| r[:status] }.sort.each { |status, group| puts "  #{status}: #{group.size}" }
    results.reject { |r| r[:status] == "restored" }.each { |r| puts "  #{r[:status]}: membership=#{r[:membership_id]} #{r[:reason]}" }
  end
end
