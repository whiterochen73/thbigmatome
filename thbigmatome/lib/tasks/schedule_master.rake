namespace :schedule_master do
  desc <<~DESC
    新日程表（2026 年発表。2026 年のコスト会議以降に始動するチームから適用。rules_year 2027）の日程マスタを取り込む（cmd_2008）。
    db/import/schedule_2027/schedule_2026_xls.csv を ScheduleMasterImporter の規則で変換し、日程マスタ「新日程表」1 本だけを作る・揃える。
    既存の日程マスタ（ペナント日程表）・既存のシーズンには触れない。何度流しても同じ結果になる（2 回目は created / updated / deleted が 0）。
    既定は試運転（DB を書かない）。APPLY=1 の時だけ書く。
      bundle exec rake schedule_master:import_2027            # 試運転
      APPLY=1 bundle exec rake schedule_master:import_2027    # 実際に書く
    書いた後に、レギュラーの試合日が 143 かを検算して出す（AMB-11。合わなければ例外で止まり、transaction ごと戻る）。
  DESC
  task import_2027: :environment do
    apply = ENV["APPLY"] == "1"
    puts "# mode: #{apply ? 'APPLY (DB updated)' : 'DRY-RUN (DB unchanged)'}"
    result = nil
    ActiveRecord::Base.transaction do
      result = ScheduleMasterImporter.call(apply: apply)
      ScheduleMasterCheck.verify!(Schedule.find_by!(name: ScheduleMasterImporter::SCHEDULE_NAME)) if apply
    end
    puts "# 日程マスタ「#{ScheduleMasterImporter::SCHEDULE_NAME}」#{result.schedule_created ? '新規' : '既存'}: " \
         "created=#{result.created} updated=#{result.updated} unchanged=#{result.unchanged} deleted=#{result.deleted}"
    if apply
      schedule = Schedule.find_by!(name: ScheduleMasterImporter::SCHEDULE_NAME)
      puts "# 検算（AMB-11）レギュラーの試合日 #{ScheduleMasterCheck.regular_game_days(schedule)} 日（規定 #{ScheduleMasterCheck::EXPECTED_REGULAR_GAME_DAYS}） OK"
      puts "# rules_year=#{schedule.rules_year} 期間 #{schedule.start_date}〜#{schedule.end_date} 行数 #{schedule.schedule_details.count}"
    end
  end
end
