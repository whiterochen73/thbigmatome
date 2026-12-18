require "rails_helper"
require "csv"
require "stringio"

# Test Basis: context/thbig-dugout-2027-contract-switch-design.md §5（J1）・Operator の決定 2026-12-11 の 1。
# 各チームの現在日以降の日程の行（null の行だけ）に rules_year 2027 を付ける。現在日より前・印以外の列には触れない。
RSpec.describe RulesYearStamp do
  let(:today) { ContractSwitchHelper::BOUNDARY }

  def build_team_season(days_before: 2, days_after: 3, current: today, **attrs)
    team = create(:team, **attrs)
    season = create(:season, team: team, current_date: current)
    days_before.times { |i| create(:season_schedule, season: season, date: current - (days_before - i), rules_year: nil, score: 1, opponent_score: 0) }
    days_after.times { |i| create(:season_schedule, season: season, date: current + i, rules_year: nil, designated_hitter_enabled: false, real_date: Date.new(2026, 6, 1)) }
    [ team, season ]
  end

  def years(season)
    season.season_schedules.order(:date).pluck(:date, :rules_year).to_h
  end

  it "現在日（当日）以降の null の行に印を付け、前日までは付けない（境の日付）" do
    _team, season = build_team_season

    described_class.new.apply!(dry_run: false)

    result = years(season)
    expect(result.select { |d, _| d < today }.values).to all(be_nil)
    expect(result.select { |d, _| d >= today }.values).to all(eq(2027))
    expect(result.count { |_, y| y == 2027 }).to eq(3)
  end

  it "印以外の列（designated_hitter_enabled など）は書き換えない" do
    _team, season = build_team_season
    before = season.season_schedules.order(:id).map { |s| s.attributes.except("rules_year", "updated_at") }

    described_class.new.apply!(dry_run: false)

    expect(season.season_schedules.order(:id).map { |s| s.reload.attributes.except("rules_year", "updated_at") }).to eq(before)
    expect(season.season_schedules.where(rules_year: 2027).pluck(:designated_hitter_enabled)).to all(eq(false))
  end

  it "dry-run は DB を変えず、実行と同じ件数を出す" do
    _team, season = build_team_season

    rows = described_class.new.apply!(dry_run: true)

    expect(rows.count { |r| r.status == "dry_run_ok" }).to eq(3)
    expect(years(season).values).to all(be_nil)
  end

  it "再実行は付ける行が 0（付いた行は already_stamped で一覧に残る）" do
    build_team_season
    described_class.new.apply!(dry_run: false)

    rows = described_class.new.apply!(dry_run: false)

    expect(rows.map(&:status).uniq).to eq([ "skip" ])
    expect(rows.map(&:reason).uniq).to eq([ "already_stamped" ])
  end

  it "新しい日程表由来で既に 2027 の行（新しいチーム）は付け直さない" do
    _team, season = build_team_season
    season.season_schedules.order(:date).last.update_columns(rules_year: 2027)

    rows = described_class.new.apply!(dry_run: false)

    expect(rows.count { |r| r.status == "applied" }).to eq(2)
  end

  it "有効でないチームには付けず、TEAM_IDS と DATE で絞れる" do
    team, season = build_team_season
    _inactive, inactive_season = build_team_season(is_active: false)
    other, other_season = build_team_season

    described_class.new(team_ids: [ team.id ], date: today + 1).apply!(dry_run: false)

    expect(years(season).values_at(*years(season).keys.sort.last(2))).to eq([ 2027, 2027 ])
    expect(years(season)[today]).to be_nil
    expect(years(inactive_season).values).to all(be_nil)
    expect(years(other_season).values).to all(be_nil)
    expect(other).to be_present
  end

  it "戻し用 CSV で元（null）へ戻る。その後に印が変わった行は戻さない" do
    _team, season = build_team_season
    io = StringIO.new
    described_class.revert_csv(described_class.new.apply!(dry_run: false), io)
    entries = CSV.parse(io.string, headers: true).map(&:to_h)
    expect(entries.size).to eq(3)
    SeasonSchedule.find(entries.first["schedule_id"]).update_columns(rules_year: nil)

    results = described_class.revert!(entries, dry_run: false)

    expect(results.map { |r| r[:status] }.tally).to eq("restored" => 2, "skip" => 1)
    expect(years(season).values).to all(be_nil)
  end

  it "表に無い年は例外" do
    expect { described_class.new(year: 2030) }.to raise_error(ArgumentError)
  end
end
