require "rails_helper"
require Rails.root.join("db/migrate/20261218100000_add_result_registered_at_to_season_schedules")

# Test Basis: dh-registration-design DH-R02（埋めは LEAST(updated_at, 境目の 1 秒前)。境目の値は migration の中に持つ）
RSpec.describe AddResultRegisteredAtToSeasonSchedules do
  let(:season) { create(:season) }
  let(:jst) { ActiveSupport::TimeZone["Asia/Tokyo"] }

  def row(updated_at:, **attrs)
    create(:season_schedule, season: season, rules_year: nil, **attrs).tap do |ss|
      ss.update_columns(result_registered_at: nil, updated_at: updated_at)
    end
  end

  def backfill = described_class.new.backfill(ActiveRecord::Base.connection)

  # Test Basis: dh-registration-design DH-R02
  it "updated_at が境目より前の結果ありの行は updated_at で埋める" do
    ss = row(updated_at: jst.local(2026, 7, 2, 12, 0, 0), score: 3, opponent_score: 1)
    backfill
    expect(ss.reload.result_registered_at).to eq(jst.local(2026, 7, 2, 12, 0, 0))
  end

  # Test Basis: dh-registration-design DH-R02
  it "updated_at が境目以降の結果ありの行は境目の 1 秒前（2026-12-19 23:59:59 JST）で埋め、DH を選べるままにする" do
    ss = row(updated_at: jst.local(2026, 12, 25, 12, 0, 0), score: 3, opponent_score: 1)
    backfill
    expect(ss.reload.result_registered_at).to eq(jst.local(2026, 12, 19, 23, 59, 59))
    expect(ss.dh_selectable?).to be(true)
  end

  # Test Basis: dh-registration-design DH-R02
  it "no_game の行も同じ規則で埋める" do
    ss = row(updated_at: jst.local(2027, 1, 5, 9, 0, 0), no_game: true)
    backfill
    expect(ss.reload.result_registered_at).to eq(jst.local(2026, 12, 19, 23, 59, 59))
  end

  # Test Basis: dh-registration-design DH-R02
  it "結果なしの行は埋めない" do
    ss = row(updated_at: jst.local(2026, 7, 2, 12, 0, 0), designated_hitter_enabled: true)
    backfill
    expect(ss.reload.result_registered_at).to be_nil
  end

  # Test Basis: dh-registration-design DH-R02
  it "既に result_registered_at のある行は書き換えない" do
    ss = row(updated_at: jst.local(2026, 7, 2, 12, 0, 0), score: 1, opponent_score: 0)
    ss.update_columns(result_registered_at: jst.local(2026, 6, 1, 0, 0, 0))
    backfill
    expect(ss.reload.result_registered_at).to eq(jst.local(2026, 6, 1, 0, 0, 0))
  end
end
