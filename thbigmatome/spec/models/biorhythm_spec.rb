require "rails_helper"
require "csv"

# Test Basis: context/thbig-dugout-biorhythm-display-design.md（承認済み 2026-12-15）
#   INV-B01 暦の表の範囲内の 1 日には節気がちょうど 1 つ / INV-B02 土用は 0 か 1 つ / INV-B05 表の範囲外は「節気なし」（近い行で埋めない）/
#   INV-B08 「冬土用」と「秋の土用」は同じ期間 / §1.3 旧日程（マクロの表）と新日程（xls の表）で 1 日ずれる境 /
#   §6 段 1 受け入れ基準「xls の節気列との全日照合」「表の範囲外の日」
RSpec.describe Biorhythm do
  def fixture_dir = Rails.root.join("spec/fixtures/files/biorhythm")

  def attrs(**o) = { name: "清明", kind: "sekki", calendar_year: 2016, start_date: Date.new(2016, 4, 4), end_date: Date.new(2016, 4, 20) }.merge(o)

  describe "検証" do
    it "正しい行は保存できる" do
      expect(Biorhythm.new(attrs)).to be_valid
    end

    it "kind は sekki か doyo だけ（誤入力・空）" do
      expect(Biorhythm.new(attrs(kind: "winter"))).not_to be_valid
      expect(Biorhythm.new(attrs(kind: nil))).not_to be_valid
      expect(Biorhythm.new(attrs(kind: "doyo", name: "春の土用"))).to be_valid
    end

    it "calendar_year・name・日付が要る" do
      %i[calendar_year name start_date end_date].each do |k|
        expect(Biorhythm.new(attrs(k => nil))).not_to be_valid
      end
    end

    it "名前の一意は暦ごと: 別の暦に同じ名前は置ける、同じ暦には置けない" do
      Biorhythm.create!(attrs)
      expect(Biorhythm.new(attrs(calendar_year: 2026, start_date: Date.new(2026, 4, 5), end_date: Date.new(2026, 4, 19)))).to be_valid
      expect(Biorhythm.new(attrs(start_date: Date.new(2016, 5, 1), end_date: Date.new(2016, 5, 2)))).not_to be_valid
    end

    it "end_date が start_date より前は不可、同じ日は可" do
      expect(Biorhythm.new(attrs(end_date: Date.new(2016, 4, 3)))).not_to be_valid
      expect(Biorhythm.new(attrs(end_date: Date.new(2016, 4, 4)))).to be_valid
    end

    it "同じ種別で期間が重なる行は作れない（INV-B01/B02: 1 日に当たる行を 1 つに保つ）。種別が違えば重なってよい" do
      Biorhythm.create!(attrs)
      expect(Biorhythm.new(attrs(name: "穀雨", start_date: Date.new(2016, 4, 20), end_date: Date.new(2016, 5, 4)))).not_to be_valid
      expect(Biorhythm.new(attrs(name: "穀雨", start_date: Date.new(2016, 4, 21), end_date: Date.new(2016, 5, 4)))).to be_valid
      expect(Biorhythm.new(attrs(name: "春の土用", kind: "doyo", start_date: Date.new(2016, 4, 17), end_date: Date.new(2016, 5, 4)))).to be_valid
    end

    it "自分自身を更新する時は重なりと見なさない" do
      b = Biorhythm.create!(attrs)
      expect(b.update(end_date: Date.new(2016, 4, 19))).to be(true)
    end
  end

  describe ".canonical_name（INV-B08）" do
    it "xls の「春土用・夏土用・冬土用」を「春の土用・夏の土用・秋の土用」に揃える。ほかはそのまま" do
      expect(Biorhythm.canonical_name("冬土用")).to eq("秋の土用")
      expect(Biorhythm.canonical_name("春土用")).to eq("春の土用")
      expect(Biorhythm.canonical_name("夏土用")).to eq("夏の土用")
      expect(Biorhythm.canonical_name("秋の土用")).to eq("秋の土用")
      expect(Biorhythm.canonical_name("清明")).to eq("清明")
      expect(Biorhythm.canonical_name(" 清明 ")).to eq("清明")
    end
  end

  describe ".on（暦の表の実物）" do
    before { load_biorhythm_calendars }

    def names(date) = Biorhythm.on(date).names

    it "取り込み後は 2016 と 2026 の暦が 19 行ずつ（節気 16・土用 3）" do
      expect(Biorhythm.group(:calendar_year, :kind).count).to eq(
        [ 2016, 2026 ].product([ "sekki", "doyo" ]).to_h { |y, k| [ [ y, k ], k == "sekki" ? 16 : 3 ] }
      )
    end

    [ [ 2016, Date.new(2016, 3, 20), Date.new(2016, 11, 21) ], [ 2026, Date.new(2026, 3, 20), Date.new(2026, 11, 21) ] ].each do |year, first, last|
      it "INV-B01/B02: #{year} 年の暦の全日（#{first}〜#{last}）で、節気はちょうど 1 つ・土用は 0 か 1 つ。行の側でも同じ数" do
        (first..last).each do |date|
          sekki_rows = Biorhythm.where(kind: "sekki").where("start_date <= ? AND end_date >= ?", date, date).count
          doyo_rows = Biorhythm.where(kind: "doyo").where("start_date <= ? AND end_date >= ?", date, date).count
          expect(sekki_rows).to eq(1), "#{date} の節気の行が #{sekki_rows} 行"
          expect(doyo_rows).to be_between(0, 1), "#{date} の土用の行が #{doyo_rows} 行"
          day = Biorhythm.on(date)
          expect(day.sekki).to be_present
          expect(day.sekki.kind).to eq("sekki")
          expect(day.doyo.nil? || day.doyo.kind == "doyo").to be(true)
        end
      end
    end

    it "新日程（2026）: xls の日程表シートの節気列と 230 日すべて一致する（§6 段 1 受け入れ基準）" do
      rows = CSV.read(fixture_dir.join("xls_2026_schedule_sekki.csv"), headers: true)
      expect(rows.size).to eq(230)
      mismatches = rows.reject { |r| Biorhythm.on(Date.iso8601(r["date"])).sekki&.name == r["sekki"] }
      expect(mismatches.map(&:to_h)).to eq([])
    end

    it "旧日程（2016）: マクロが実際に出した（月日, 季節名）のすべてが表に含まれる（土用の日はマクロが 2 つ並べる）" do
      rows = CSV.read(fixture_dir.join("macro_observed_days.csv"), headers: true)
      expect(rows.size).to be > 150
      mismatches = rows.reject { |r| Biorhythm.on(Date.new(2016, r["month"].to_i, r["day"].to_i)).names.include?(r["name"]) }
      expect(mismatches.map(&:to_h)).to eq([])
    end

    it "旧日程: マクロの表示と同じ。土用の日は節気と土用が並ぶ（4/17 清明・春の土用）" do
      expect(names(d2016(4, 16))).to eq([ "清明" ])
      expect(names(d2016(4, 17))).to eq([ "清明", "春の土用" ])
      expect(names(d2016(4, 20))).to eq([ "清明", "春の土用" ])
      expect(names(d2016(4, 21))).to eq([ "穀雨", "春の土用" ])
    end

    describe "旧と新で 1 日ずれる境（§1.3）" do
      it "清明: 旧は 4/4 から、新は 4/5 から（前日・当日）" do
        expect(names(d2016(4, 3))).to eq([ "春分" ])
        expect(names(d2016(4, 4))).to eq([ "清明" ])
        expect(names(d2026(4, 4))).to eq([ "春分" ])
        expect(names(d2026(4, 5))).to eq([ "清明" ])
      end

      it "穀雨: 旧は 4/21 から、新は 4/20 から" do
        expect(Biorhythm.on(d2016(4, 20)).sekki.name).to eq("清明")
        expect(Biorhythm.on(d2016(4, 21)).sekki.name).to eq("穀雨")
        expect(Biorhythm.on(d2026(4, 19)).sekki.name).to eq("清明")
        expect(Biorhythm.on(d2026(4, 20)).sekki.name).to eq("穀雨")
      end

      it "芒種: 旧は 6/5 から、新は 6/6 から" do
        expect(Biorhythm.on(d2016(6, 4)).sekki.name).to eq("小満")
        expect(Biorhythm.on(d2016(6, 5)).sekki.name).to eq("芒種")
        expect(Biorhythm.on(d2026(6, 5)).sekki.name).to eq("小満")
        expect(Biorhythm.on(d2026(6, 6)).sekki.name).to eq("芒種")
      end

      it "夏の土用: 旧は 7/19 から、新は 7/20 から。最終日 8/6 は同じ" do
        expect(names(d2016(7, 18))).to eq([ "小暑" ])
        expect(names(d2016(7, 19))).to eq([ "小暑", "夏の土用" ])
        expect(names(d2026(7, 19))).to eq([ "小暑" ])
        expect(names(d2026(7, 20))).to eq([ "小暑", "夏の土用" ])
        [ d2016(8, 6), d2026(8, 6) ].each { |d| expect(names(d)).to eq([ "大暑", "夏の土用" ]) }
        [ d2016(8, 7), d2026(8, 7) ].each { |d| expect(names(d)).to eq([ "立秋" ]) }
      end

      it "大暑は旧新とも 7/23 から（旧マスタの 7/19 は誤記。土用の初日を入れていた）" do
        [ d2016(7, 22), d2026(7, 22) ].each { |d| expect(Biorhythm.on(d).sekki.name).to eq("小暑") }
        [ d2016(7, 23), d2026(7, 23) ].each { |d| expect(Biorhythm.on(d).sekki.name).to eq("大暑") }
      end
    end

    describe "土用の重なり（隠岐奈の 3 つの土用）" do
      it "春の土用 4/17〜5/4（旧新とも）。重なる節気は清明・穀雨" do
        [ d2016(4, 16), d2026(4, 16) ].each { |d| expect(Biorhythm.on(d).doyo).to be_nil }
        [ d2016(4, 17), d2026(4, 17), d2016(5, 4), d2026(5, 4) ].each { |d| expect(Biorhythm.on(d).doyo.name).to eq("春の土用") }
        [ d2016(5, 5), d2026(5, 5) ].each { |d| expect(names(d)).to eq([ "立夏" ]) }
      end

      it "秋の土用 10/20〜11/6（xls の「冬土用」。旧日程でも同じ）。重なる節気は寒露・霜降" do
        [ d2016(10, 19), d2026(10, 19) ].each { |d| expect(names(d)).to eq([ "寒露" ]) }
        [ d2016(10, 20), d2026(10, 20) ].each { |d| expect(names(d)).to eq([ "寒露", "秋の土用" ]) }
        [ d2016(11, 6), d2026(11, 6) ].each { |d| expect(names(d)).to eq([ "霜降", "秋の土用" ]) }
        [ d2016(11, 7), d2026(11, 7) ].each { |d| expect(names(d)).to eq([ "立冬" ]) }
      end

      it "表に「冬土用」「春土用」「夏土用」の名前は無い（INV-B08）" do
        expect(Biorhythm.where(name: %w[冬土用 春土用 夏土用])).to be_empty
        expect(Biorhythm.where(kind: "doyo").distinct.pluck(:name)).to match_array(%w[春の土用 夏の土用 秋の土用])
      end
    end

    describe "表の範囲外（INV-B05: 何も出さず、近い行で埋めない）" do
      it "表の最初の日の前日と最後の日の翌日は空" do
        [ d2016(3, 19), d2016(11, 22), d2026(3, 19), d2026(11, 22) ].each do |d|
          day = Biorhythm.on(d)
          expect(day.sekki).to be_nil
          expect(day.doyo).to be_nil
          expect(day.names).to eq([])
          expect(day).to be_empty
        end
      end

      it "表の最初と最後の日は節気が当たる" do
        expect(names(d2016(3, 20))).to eq([ "春分" ])
        expect(names(d2016(11, 21))).to eq([ "立冬" ])
        expect(names(d2026(3, 20))).to eq([ "春分" ])
        expect(names(d2026(11, 21))).to eq([ "立冬" ])
      end

      it "どの暦にも無い年の日付（2025・2027）や nil は空。nil で例外にならない" do
        expect(Biorhythm.on(Date.new(2025, 4, 4))).to be_empty
        expect(Biorhythm.on(Date.new(2027, 4, 4))).to be_empty
        expect(Biorhythm.on(nil)).to be_empty
      end

      it "文字列・時刻でも日付として引ける" do
        expect(Biorhythm.on("2016-04-17").names).to eq([ "清明", "春の土用" ])
        expect(Biorhythm.on(Time.zone.local(2026, 7, 20, 12, 0)).names).to eq([ "小暑", "夏の土用" ])
      end
    end

    it "表が壊れて同じ日に節気が 2 行当たる時は黙って 1 つ選ばず例外にする" do
      Biorhythm.insert_all!([ { name: "重複", kind: "sekki", calendar_year: 2016, start_date: "2016-04-10", end_date: "2016-04-12", created_at: Time.current, updated_at: Time.current } ])
      expect { Biorhythm.on(d2016(4, 11)) }.to raise_error(Biorhythm::AmbiguousCalendar)
      expect(Biorhythm.on(d2016(4, 13)).sekki.name).to eq("清明")
    end
  end

  # Test Basis: cmd_2021（画面の日程全日分を 1 回の問い合わせで引く。on と同じ答えを返すこと）
  describe ".days（日の並びをまとめて引く）" do
    before { load_biorhythm_calendars }

    it "どの日も .on と同じ答え。表の範囲外の日は空の Day、重複した日付は 1 つにまとめる" do
      dates = [ d2016(4, 3), d2016(4, 4), d2016(4, 20), d2016(4, 21), d2016(4, 17), d2016(4, 17), Date.new(2016, 12, 25) ]

      result = Biorhythm.days(dates)

      expect(result.keys).to match_array(dates.uniq)
      result.each { |date, day| expect(day.names).to eq(Biorhythm.on(date).names) }
      expect(result[d2016(4, 17)].names).to eq([ "清明", "春の土用" ])
      expect(result[Date.new(2016, 12, 25)]).to be_empty
    end

    it "空の並びは空のハッシュ。壊れた表（同じ日に節気が 2 行）は .on と同じく例外" do
      expect(Biorhythm.days([])).to eq({})
      Biorhythm.insert_all!([ { name: "重複", kind: "sekki", calendar_year: 2016, start_date: "2016-04-10", end_date: "2016-04-12", created_at: Time.current, updated_at: Time.current } ])
      expect { Biorhythm.days([ d2016(4, 11) ]) }.to raise_error(Biorhythm::AmbiguousCalendar)
    end
  end

  describe "§2 データの前提（暦の CSV の実物）" do
    it "CSV は 38 行で、旧新とも節気 16・土用 3。basis 列で観測できなかった行が分かる" do
      rows = CSV.read(Rails.root.join("db/import/biorhythm/biorhythm_calendars.csv"), headers: true)
      expect(rows.size).to eq(38)
      expect(rows.map { |r| r["calendar_year"] }.tally).to eq("2016" => 19, "2026" => 19)
      expect(rows.select { |r| r["calendar_year"] == "2026" }.map { |r| r["basis"] }.uniq).to eq([ "xls" ])
      filled = rows.select { |r| r["basis"] == "macro_filled" }.map { |r| r["name"] }
      expect(filled).to match_array(%w[春分 寒露 霜降 立冬 夏の土用 秋の土用])
    end
  end
end
