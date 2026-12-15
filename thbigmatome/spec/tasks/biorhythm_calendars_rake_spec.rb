require "rails_helper"
require "rake"
require "tmpdir"

# Test Basis: context/thbig-dugout-biorhythm-display-design.md §5.1「今の 2025 年の 16 行は消す。本番の行が開発と同じかは未確認なので、消す前に本番の中身を出力して残す」
#   → 試運転が既定。出力してから消す。暦の表に入っている行（2016・2026）は消さない。
RSpec.describe "biorhythm rake" do
  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?("import:biorhythm_calendars") }
  after { ENV.delete("APPLY"); ENV.delete("DUMP_PATH") }

  def run_task(name)
    Rake::Task[name].reenable
    out = StringIO.new
    original = $stdout
    $stdout = out
    Rake::Task[name].invoke
    out.string
  ensure
    $stdout = original
  end

  def legacy_rows
    %w[春分 清明].each_with_index.map do |n, i|
      Biorhythm.create!(name: n, kind: "sekki", calendar_year: 2025, start_date: Date.new(2025, 3 + i, 20), end_date: Date.new(2025, 3 + i, 25))
    end
  end

  describe "import:biorhythm_calendars" do
    it "既定は試運転（DB を書かない）。APPLY=1 で書く" do
      text = run_task("import:biorhythm_calendars")
      expect(text).to include("DRY-RUN")
      expect(Biorhythm.count).to eq(0)
      ENV["APPLY"] = "1"
      text = run_task("import:biorhythm_calendars")
      expect(text).to include("created=38")
      expect(Biorhythm.count).to eq(38)
    end
  end

  describe "biorhythm:purge_legacy" do
    before { load_biorhythm_calendars }

    it "既定は試運転。消す行を CSV 形式で出力するだけで消さない" do
      legacy_rows
      text = run_task("biorhythm:purge_legacy")
      expect(text).to include("DRY-RUN")
      expect(text).to include("2025,sekki,春分,2025-03-20,2025-03-25")
      expect(Biorhythm.where(calendar_year: 2025).count).to eq(2)
    end

    it "APPLY=1 で暦の表に無い年の行だけを消す。2016・2026 の 38 行は残る" do
      legacy_rows
      ENV["APPLY"] = "1"
      text = run_task("biorhythm:purge_legacy")
      expect(text).to include("deleted=2")
      expect(Biorhythm.where(calendar_year: 2025).count).to eq(0)
      expect(Biorhythm.count).to eq(38)
    end

    it "DUMP_PATH を渡すと、消す前の行をそのファイルへも書く" do
      legacy_rows
      Dir.mktmpdir do |dir|
        ENV["DUMP_PATH"] = File.join(dir, "legacy.csv")
        ENV["APPLY"] = "1"
        run_task("biorhythm:purge_legacy")
        lines = File.read(ENV["DUMP_PATH"]).lines
        expect(lines.first).to start_with("id,calendar_year,kind,name,start_date,end_date")
        expect(lines.size).to eq(3)
      end
    end

    it "消す行が無ければ何もしない" do
      text = run_task("biorhythm:purge_legacy")
      expect(text).to include("0 行")
      expect(Biorhythm.count).to eq(38)
    end
  end
end
