require "rails_helper"
require "tempfile"

# Test Basis: cmd_2008 / subtask_2008a（Operator 指示 2026-12-11「新日程が発表された。これは 2026 年のコスト会議以降に始動するチームから適用される。
# 今のチームは現行日程表。レギュラーシーズンは 10/9 までで、それ以降は特記事項に追加で書いているところにプレーオフ日を設定して」）。
# 一次情報は 2026日程.xls の「日程表」シート（写しは db/import/schedule_2027/schedule_2026_xls.csv）。既存マスタの付け方は db/seeds.rb。
# 規定の 143 は AMB-11（ScheduleMasterCheck）。rules_year 2027 は cmd_2000（config/rule_sets.yml）。
RSpec.describe ScheduleMasterImporter do
  let(:rows) { described_class.convert }
  let(:by_date) { rows.index_by { |r| r.date.iso8601 } }
  def types(*dates) = dates.map { |d| by_date.fetch(d).date_type }
  def dates_of(type) = rows.select { |r| r.date_type == type }.map { |r| r.date.iso8601 }

  describe ".convert（xls の記載 → date_type・priority）" do
    it "xls の範囲 2026-03-27〜2026-11-11 の 230 日を 1 日も欠かさず返す" do
      expect(rows.size).to eq(230)
      expect(rows.first.date).to eq(Date.new(2026, 3, 27))
      expect(rows.last.date).to eq(Date.new(2026, 11, 11))
      expect(rows.each_cons(2).all? { |a, b| b.date == a.date + 1 }).to be(true)
    end

    it "レギュラー（通常 125 + 交流戦 18）の試合日が 143 で、xls の試合数 1〜143 の日と一致する" do
      expect(dates_of("game_day").size).to eq(125)
      expect(dates_of("interleague_game_day").size).to eq(18)
      numbered = CSV.read(described_class::CSV_PATH, headers: true).select { |r| r["game_no"].present? }
      expect(numbered.size).to eq(143)
      expect(numbered.map { |r| r["date"] }).to eq((dates_of("game_day") + dates_of("interleague_game_day")).sort)
    end

    it "交流戦は 5/26〜6/14 の 18 日。交流戦予備日 1〜5 は 6/1・6/8・6/15・6/16・6/17 で priority が番号どおり" do
      expect(dates_of("interleague_game_day").first).to eq("2026-05-26")
      expect(dates_of("interleague_game_day").last).to eq("2026-06-14")
      reserves = rows.select { |r| r.date_type == "interleague_reserve_day" }
      expect(reserves.map { |r| [ r.date.iso8601, r.priority ] }).to eq(
        [ [ "2026-06-01", 1 ], [ "2026-06-08", 2 ], [ "2026-06-15", 3 ], [ "2026-06-16", 4 ], [ "2026-06-17", 5 ] ]
      )
    end

    it "予備日 1〜10 は reserve_day で priority が番号どおり（印の無い 6/25・7/2 も予備日）" do
      first_ten = rows.select { |r| r.date_type == "reserve_day" && r.date <= Date.new(2026, 9, 26) }
      expect(first_ten.map { |r| [ r.date.iso8601, r.priority ] }).to eq(
        [ [ "2026-04-23", 1 ], [ "2026-05-14", 2 ], [ "2026-05-20", 3 ], [ "2026-06-25", 4 ], [ "2026-07-02", 5 ],
          [ "2026-09-03", 6 ], [ "2026-09-11", 7 ], [ "2026-09-17", 8 ], [ "2026-09-25", 9 ], [ "2026-09-26", 10 ] ]
      )
    end

    it "予備日程期間 9/29〜10/9 は reserve_day 11 日で、priority は予備日 10 の次の 11 から日付順" do
      period = rows.select { |r| r.date.between?(Date.new(2026, 9, 29), Date.new(2026, 10, 9)) }
      expect(period.map(&:date_type).uniq).to eq([ "reserve_day" ])
      expect(period.map(&:priority)).to eq((11..21).to_a)
    end

    it "オールスター 7/28〜7/30 は no_game_day（既存マスタのオールスター休みと同じ）。それ以外に no_game_day は無い" do
      expect(dates_of("no_game_day")).to eq(%w[2026-07-28 2026-07-29 2026-07-30])
    end

    it "休日・通常日程終了（9/28）・交流戦の前後・再調整免除期間・土用の日は travel_day。土用は日の種類に影響しない" do
      expect(types("2026-03-30", "2026-05-25", "2026-06-18", "2026-07-13", "2026-09-28")).to all(eq("travel_day"))
      # 土用の特記事項が付いた試合日は試合日のまま
      expect(types("2026-04-17", "2026-07-20")).to all(eq("game_day"))
    end

    it "10/9 までにプレーオフ日は無い" do
      expect(rows.select { |r| r.date <= Date.new(2026, 10, 9) && r.date_type == "playoff_day" }).to be_empty
    end

    it "10/10 以降のプレーオフ日は特記事項に書かれた 22 日だけ。10/20（冬土用）は含まない" do
      expect(dates_of("playoff_day")).to eq(
        %w[2026-10-10 2026-10-11 2026-10-12 2026-10-17 2026-10-18 2026-10-19
           2026-10-21 2026-10-22 2026-10-23 2026-10-24 2026-10-25 2026-10-26 2026-10-27
           2026-10-31 2026-11-01 2026-11-03 2026-11-04 2026-11-05 2026-11-07 2026-11-08 2026-11-10 2026-11-11]
      )
      expect(by_date.fetch("2026-10-20").date_type).to eq("travel_day")
    end

    it "プレーオフの合間の空き日は travel_day（既存マスタのプレーオフ期間の空きと同じ）" do
      expect(types("2026-10-13", "2026-10-16", "2026-10-28", "2026-10-30", "2026-11-02", "2026-11-06", "2026-11-09")).to all(eq("travel_day"))
    end

    it "全日が既存マスタの語彙に収まり、通常（レギュラー）の試合日は ScheduleMasterCheck の規定に合う" do
      vocabulary = %w[game_day interleague_game_day reserve_day interleague_reserve_day travel_day no_game_day playoff_day]
      expect(rows.map(&:date_type) - vocabulary).to be_empty
      expect(rows.map(&:date_type).tally.values.sum).to eq(230)
    end

    it "表に無い特記事項は黙って流さず止める（xls が変わった時の検知）" do
      Tempfile.create([ "sched", ".csv" ]) do |f|
        src = File.read(described_class::CSV_PATH).sub("オールスター第１戦", "謎の行事")
        f.write(src)
        f.flush
        expect { described_class.convert(f.path) }.to raise_error(described_class::UnknownRow, /2026-07-28/)
      end
    end
  end

  describe ".call（冪等な取り込み）" do
    let!(:old_master) do
      Schedule.create!(name: "ペナント日程表", start_date: "2016-03-25", end_date: "2016-11-01").tap do |s|
        s.schedule_details.create!(date: "2016-03-25", date_type: "game_day", priority: 1)
      end
    end

    def fingerprint(scope) = scope.order(:id).map { |r| r.attributes.values }.hash

    it "試運転（apply: false）は DB を書かない" do
      result = described_class.call(apply: false)

      expect(result.schedule_created).to be(true)
      expect(result.created).to eq(230)
      expect(Schedule.where(name: "新日程表")).to be_empty
    end

    it "apply で 230 行の日程マスタ「新日程表」ができ、rules_year 2027・期間は xls の範囲" do
      described_class.call(apply: true)

      s = Schedule.find_by!(name: "新日程表")
      expect([ s.rules_year, s.start_date, s.end_date ]).to eq([ 2027, Date.new(2026, 3, 27), Date.new(2026, 11, 11) ])
      expect(s.schedule_details.count).to eq(230)
      expect { ScheduleMasterCheck.verify!(s) }.not_to raise_error
    end

    it "2 回目は created / updated / deleted が 0 で、行も updated_at も変わらない" do
      described_class.call(apply: true)
      s = Schedule.find_by!(name: "新日程表")
      before = [ fingerprint(s.schedule_details), fingerprint(Schedule.where(id: s.id)) ]

      second = described_class.call(apply: true)

      expect([ second.created, second.updated, second.deleted, second.unchanged ]).to eq([ 0, 0, 0, 230 ])
      expect([ fingerprint(s.schedule_details), fingerprint(Schedule.where(id: s.id)) ]).to eq(before)
    end

    it "既存のマスタ（ペナント日程表）と、その写しのシーズンには触れない" do
      season_team = create(:team)
      season = Season.create!(team: season_team, current_date: "2016-03-25", team_type: season_team.team_type)
      season.season_schedules.create!(date: "2016-03-25", date_type: "game_day")
      before = [ fingerprint(Schedule.where(id: old_master.id)), fingerprint(old_master.schedule_details), fingerprint(SeasonSchedule.all) ]

      described_class.call(apply: true)
      described_class.call(apply: true)

      expect([ fingerprint(Schedule.where(id: old_master.id)), fingerprint(old_master.schedule_details), fingerprint(SeasonSchedule.all) ]).to eq(before)
      expect(Schedule.count).to eq(2)
    end

    it "手で崩された行は戻し、CSV に無い日は消す（この日程マスタの中だけ）" do
      described_class.call(apply: true)
      s = Schedule.find_by!(name: "新日程表")
      s.schedule_details.find_by!(date: "2026-10-20").update!(date_type: "playoff_day")
      s.schedule_details.create!(date: "2027-01-01", date_type: "game_day")

      result = described_class.call(apply: true)

      expect([ result.updated, result.deleted ]).to eq([ 1, 1 ])
      expect(s.schedule_details.find_by!(date: "2026-10-20").date_type).to eq("travel_day")
      expect(s.schedule_details.count).to eq(230)
    end
  end

  describe "新日程表からシーズンを作る（POST /api/v1/seasons）", type: :request do
    include_context "authenticated commissioner"
    let(:team) { create(:team, team_type: "normal") }

    it "230 日分の日程が rules_year 2027 で写り、日付の年は 2026" do
      described_class.call(apply: true)
      schedule = Schedule.find_by!(name: "新日程表")

      post "/api/v1/seasons", params: { team_id: team.id, schedule_id: schedule.id }, as: :json

      expect(response).to have_http_status(:created)
      season = Season.find_by!(team_id: team.id)
      expect(season.current_date).to eq(Date.new(2026, 3, 27))
      expect(response.parsed_body["schedule_count"]).to eq(230)
      expect(season.season_schedules.pluck(:rules_year).uniq).to eq([ 2027 ])
      expect(season.season_schedules.where(date_type: "playoff_day").count).to eq(22)
    end
  end
end
