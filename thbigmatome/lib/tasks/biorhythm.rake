require "csv"

namespace :import do
  desc <<~DESC
    バイオリズムの暦の表（旧日程 2016・新日程 2026 の 2 本）を取り込む（cmd_2020）。db/import/biorhythm/biorhythm_calendars.csv の中身を (calendar_year, name) を鍵に入れる。何度流しても同じ結果になる。
    CSV に無い既存の行（2025 年の旧マスタ）には触れない。既定は試運転（DB を書かない）。APPLY=1 の時だけ書く。CSV は BIORHYTHM_CSV で替えられる。
      bundle exec rake import:biorhythm_calendars            # 試運転
      APPLY=1 bundle exec rake import:biorhythm_calendars    # 実際に書く
  DESC
  task biorhythm_calendars: :environment do
    apply = ENV["APPLY"] == "1"
    puts "# mode: #{apply ? 'APPLY (DB updated)' : 'DRY-RUN (DB unchanged)'}"
    BiorhythmCalendarImporter.call(path: ENV["BIORHYTHM_CSV"], apply: apply)
  end
end

namespace :biorhythm do
  desc <<~DESC
    暦の表に入っていない年の行（2025 年の旧マスタ 16 行など）を一覧し、APPLY=1 の時だけ消す（cmd_2020。設計書 §5.1）。
    暦の表の年は db/import/biorhythm/biorhythm_calendars.csv の calendar_year（2016・2026）。既定は試運転で、消す行を CSV 形式で出力するだけ。
    本番では出力を取って残してから APPLY=1 を流す（本番の中身が開発と同じかは未確認のため）。DUMP_PATH=<file> で消す前の行をそのファイルにも書く。
      bundle exec rake biorhythm:purge_legacy
      DUMP_PATH=/tmp/biorhythms_legacy.csv APPLY=1 bundle exec rake biorhythm:purge_legacy
  DESC
  task purge_legacy: :environment do
    apply = ENV["APPLY"] == "1"
    keep_years = CSV.read(Rails.root.join(BiorhythmCalendarImporter::DEFAULT_PATH), headers: true).map { |r| r["calendar_year"].to_i }.uniq
    rows = Biorhythm.where.not(calendar_year: keep_years).order(:calendar_year, :start_date, :id)
    puts "# mode: #{apply ? 'APPLY (DB updated)' : 'DRY-RUN (DB unchanged)'}"
    puts "# 暦の表の年 #{keep_years.sort.join('・')} に無い行: #{rows.size} 行"
    header = %w[id calendar_year kind name start_date end_date]
    lines = rows.map { |b| header.map { |h| b.public_send(h) } }
    text = CSV.generate { |c| c << header; lines.each { |l| c << l } }
    puts text
    File.write(ENV["DUMP_PATH"], text) if ENV["DUMP_PATH"].present?
    deleted = 0
    deleted = rows.delete_all if apply && rows.any?
    puts "# deleted=#{deleted}"
  end
end
