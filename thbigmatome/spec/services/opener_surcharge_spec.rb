require "rails_helper"

# Test Basis: context/thbig-dugout-2027-prep-design.md Y27-INV07（role == opener だけ）・Y27-INV08（数える登板の範囲）・Y27-INV09（最も早い日程の日付）
RSpec.describe OpenerSurcharge do
  let(:team) { create(:team) }
  let(:season) { create(:season, team: team) }
  let(:pitcher) { create(:player, :pitcher) }

  def schedule(date, rules_year: 2027, season: self.season)
    create(:season_schedule, season: season, date: date, rules_year: rules_year)
  end

  def appear(row, role: "opener", pitcher: self.pitcher, team: self.team, is_opener: nil)
    create(:pitcher_game_state, pitcher: pitcher, team: team, role: role, season_schedule: row, is_opener: is_opener.nil? ? role == "opener" : is_opener)
  end

  def points(team: self.team, season: self.season)
    described_class.first_points(team: team, season: season)
  end

  it "既定の対象契約は中継ぎ契約だけ（Y27-P1）" do
    expect(described_class::APPLICABLE_COST_TYPES).to eq([ "relief_only_cost" ])
  end

  it "2027 の行の opener は、投手ごとに日程の日付を返す" do
    appear(schedule(Date.new(2026, 6, 3)))
    expect(points).to eq({ pitcher.id => Date.new(2026, 6, 3) })
  end

  it "legacy（rules_year が null）の行の opener は数えない" do
    appear(schedule(Date.new(2026, 6, 3), rules_year: nil))
    expect(points).to eq({})
  end

  it "reliever・starter は数えない" do
    appear(schedule(Date.new(2026, 6, 3)), role: "reliever")
    appear(schedule(Date.new(2026, 6, 4)), role: "starter")
    expect(points).to eq({})
  end

  it "role が opener でなければ is_opener が true でも数える対象にならない（role だけを見る）" do
    appear(schedule(Date.new(2026, 6, 3)), role: "reliever", is_opener: true)
    expect(points).to eq({})
  end

  it "role が opener なら is_opener が false でも数える" do
    appear(schedule(Date.new(2026, 6, 3)), role: "opener", is_opener: false)
    expect(points.keys).to eq([ pitcher.id ])
  end

  it "他チームの登板は数えない" do
    other = create(:team)
    appear(schedule(Date.new(2026, 6, 3)), team: other)
    expect(points).to eq({})
  end

  it "season_schedule_id が null の登板は数えない" do
    create(:pitcher_game_state, pitcher: pitcher, team: team, role: "opener", is_opener: true, season_schedule: nil)
    expect(points).to eq({})
  end

  it "別のシーズンの行の登板は数えない" do
    other_season = create(:season, team: create(:team))
    appear(schedule(Date.new(2026, 6, 3), season: other_season))
    expect(points).to eq({})
  end

  it "複数回オープナーで出ても、最も早い日付 1 件" do
    appear(schedule(Date.new(2026, 6, 10)))
    appear(schedule(Date.new(2026, 6, 3)))
    expect(points).to eq({ pitcher.id => Date.new(2026, 6, 3) })
  end

  it "season が nil なら空" do
    appear(schedule(Date.new(2026, 6, 3)))
    expect(described_class.first_points(team: team, season: nil)).to eq({})
  end

  it "問い合わせは 1 回" do
    appear(schedule(Date.new(2026, 6, 3)))
    count = 0
    callback = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { points }
    expect(count).to eq(1)
  end
end
