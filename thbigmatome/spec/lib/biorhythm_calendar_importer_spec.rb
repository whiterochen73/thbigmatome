require "rails_helper"
require "csv"
require "tmpdir"

# Test Basis: context/thbig-dugout-biorhythm-display-design.md §5.1（暦の表を日程ごとに持つ）・§6 段 1（取り込み rake と CSV を db/import に置く）・
#   INV-B01/B02（1 日に節気 1・土用 0〜1）・INV-B08（冬土用 = 秋の土用）・§5.1「2025 年の 16 行は消す。本番の中身を出力してから」
RSpec.describe "BiorhythmCalendarImporter（lib/biorhythm_calendar_importer.rb）" do
  let(:dir) { Dir.mktmpdir }
  let(:out) { StringIO.new }
  after { FileUtils.rm_rf(dir) }

  HEAD = %w[calendar_year kind name start_date end_date basis].freeze

  def write_csv(rows, name: "cal.csv")
    path = File.join(dir, name)
    CSV.open(path, "w") { |c| c << HEAD; rows.each { |r| c << r } }
    path
  end

  def row(year, kind, name, s, e, basis = "xls") = [ year, kind, name, s, e, basis ]

  describe "実物の CSV（db/import/biorhythm/biorhythm_calendars.csv）" do
    it "既定のパスから 38 行を作り、2 回目は何も変えない（冪等）" do
      first = BiorhythmCalendarImporter.call(apply: true, out: out)
      expect(first).to have_attributes(created: 38, updated: 0, unchanged: 0)
      second = BiorhythmCalendarImporter.call(apply: true, out: out)
      expect(second).to have_attributes(created: 0, updated: 0, unchanged: 38)
      expect(Biorhythm.count).to eq(38)
    end

    it "試運転（apply: false）は DB を書かず、同じ件数を報告する" do
      result = BiorhythmCalendarImporter.call(apply: false, out: out)
      expect(result).to have_attributes(created: 38)
      expect(Biorhythm.count).to eq(0)
    end

    it "CSV の basis 列は DB に入れない（列が無くても落ちない）" do
      BiorhythmCalendarImporter.call(apply: true, out: out)
      expect(Biorhythm.column_names).not_to include("basis")
    end
  end

  describe "取り込みの規則" do
    it "既存の行の日付が違えば更新する（calendar_year・name が鍵）" do
      Biorhythm.create!(name: "清明", kind: "sekki", calendar_year: 2016, start_date: "2016-04-01", end_date: "2016-04-02")
      r = BiorhythmCalendarImporter.call(path: write_csv([ row(2016, "sekki", "清明", "2016-04-04", "2016-04-20") ]), apply: true, out: out)
      expect(r).to have_attributes(created: 0, updated: 1, unchanged: 0)
      expect(Biorhythm.find_by!(name: "清明", calendar_year: 2016).start_date).to eq(Date.new(2016, 4, 4))
    end

    it "取り込みに無い既存の行（2025 年の旧マスタ）には触れない。消すのは別の rake（purge_legacy）" do
      legacy = Biorhythm.create!(name: "清明", kind: "sekki", calendar_year: 2025, start_date: "2025-04-04", end_date: "2025-04-20")
      BiorhythmCalendarImporter.call(path: write_csv([ row(2016, "sekki", "清明", "2016-04-04", "2016-04-20") ]), apply: true, out: out)
      expect(Biorhythm.exists?(legacy.id)).to be(true)
      expect(Biorhythm.count).to eq(2)
    end

    it "xls の名前「冬土用」は「秋の土用」として入る（INV-B08）" do
      BiorhythmCalendarImporter.call(path: write_csv([ row(2026, "doyo", "冬土用", "2026-10-20", "2026-11-06") ]), apply: true, out: out)
      expect(Biorhythm.pluck(:name)).to eq([ "秋の土用" ])
    end

    it "行を 1 つずつ更新すると途中で重なる入れ替え（清明を伸ばし穀雨を縮める）も、最終の表が正しければ通る" do
      Biorhythm.create!(name: "清明", kind: "sekki", calendar_year: 2016, start_date: "2016-04-04", end_date: "2016-04-20")
      Biorhythm.create!(name: "穀雨", kind: "sekki", calendar_year: 2016, start_date: "2016-04-21", end_date: "2016-05-04")
      rows = [ row(2016, "sekki", "清明", "2016-04-04", "2016-04-22"), row(2016, "sekki", "穀雨", "2016-04-23", "2016-05-04") ]
      expect(BiorhythmCalendarImporter.call(path: write_csv(rows), apply: true, out: out)).to have_attributes(updated: 2)
    end
  end

  describe "壊れた CSV は何も書かずに止まる（transaction ごと戻る）" do
    def expect_rejected(rows, message)
      expect { BiorhythmCalendarImporter.call(path: write_csv(rows), apply: true, out: out) }.to raise_error(BiorhythmCalendarImporter::InvalidCalendar, message)
      expect(Biorhythm.count).to eq(0)
    end

    it "知らない kind" do
      expect_rejected([ row(2016, "sekki", "清明", "2016-04-04", "2016-04-20"), row(2016, "season", "夏", "2016-06-01", "2016-08-31") ], /kind/)
    end

    it "日付が読めない・終了が開始より前" do
      expect_rejected([ row(2016, "sekki", "清明", "4/4", "2016-04-20") ], /日付/)
      expect_rejected([ row(2016, "sekki", "清明", "2016-04-20", "2016-04-04") ], /清明/)
    end

    it "同じ暦で同じ名前が 2 行" do
      expect_rejected([ row(2016, "sekki", "清明", "2016-04-04", "2016-04-10"), row(2016, "sekki", "清明", "2016-04-11", "2016-04-20") ], /重複/)
    end

    it "同じ種別で期間が重なる（INV-B01）" do
      expect_rejected([ row(2016, "sekki", "清明", "2016-04-04", "2016-04-20"), row(2016, "sekki", "穀雨", "2016-04-20", "2016-05-04") ], /重な/)
    end

    it "年が日付と合わない（暦の年と開始日の年が違う）" do
      expect_rejected([ row(2016, "sekki", "清明", "2026-04-04", "2026-04-20") ], /calendar_year/)
    end

    it "知らない名前・空の名前" do
      expect_rejected([ row(2016, "sekki", "雨季", "2016-06-01", "2016-07-20") ], /雨季/)
      expect_rejected([ row(2016, "sekki", "", "2016-06-01", "2016-07-20") ], /name/)
    end

    it "必要な列が無い CSV" do
      path = File.join(dir, "bad.csv")
      File.write(path, "name,start_date\n清明,2016-04-04\n")
      expect { BiorhythmCalendarImporter.call(path: path, apply: true, out: out) }.to raise_error(BiorhythmCalendarImporter::InvalidCalendar, /列/)
    end

    it "ファイルが無い" do
      expect { BiorhythmCalendarImporter.call(path: File.join(dir, "none.csv"), apply: true, out: out) }.to raise_error(BiorhythmCalendarImporter::InvalidCalendar, /見つから/)
    end
  end

  describe "実物の CSV と出どころの一致" do
    it "生成スクリプトが載せる名前の語彙は Biorhythm のものと同じ" do
      load Rails.root.join("scripts/generate_biorhythm_calendars.rb")
      expect(BiorhythmCalendarGenerator::SEKKI).to eq(Biorhythm::CALENDAR_SEKKI_NAMES)
      expect(BiorhythmCalendarGenerator::DOYO).to eq(Biorhythm::DOYO_NAMES)
    end
  end
end
