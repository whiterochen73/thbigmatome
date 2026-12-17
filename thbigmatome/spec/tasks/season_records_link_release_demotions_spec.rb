require "rails_helper"
require "rake"
require "tmpdir"

# Test Basis: context/thbig-dugout-roster-correction-design.md §2.1 RC-DATA-01 / §8.1（既存分を結ぶ rake）。
# 照合: 同じ team_membership_id・registered_on = effective_on・同じ phase・squad = second・列が空・作成時刻が放出の 5 秒前から放出まで。複数なら最後に作られたもの。
# 作法は season_records の他の rake と同じ（試運転が既定、APPLY=1 で書く、TEAM_ID= で絞る）。
RSpec.describe "season_records:link_release_demotions" do
  before(:all) do
    Rails.application.load_tasks unless Rake::Task.task_defined?("season_records:link_release_demotions")
  end

  let(:task) { Rake::Task["season_records:link_release_demotions"] }
  let(:team) { create(:team) }
  let!(:season) { create(:season, team: team, current_date: Date.new(2026, 5, 15)) }
  let(:day) { Date.new(2026, 5, 10) }
  let(:released_at) { Time.zone.local(2026, 12, 1, 12, 0, 0) }

  def run_task(env = {})
    task.reenable
    old = env.keys.to_h { |k| [ k, ENV[k] ] }
    env.each { |k, v| ENV[k] = v }
    output = StringIO.new
    original = $stdout
    $stdout = output
    begin
      task.invoke
    ensure
      $stdout = original
      old.each { |k, v| ENV[k] = v }
    end
    output.string
  end

  def release_of(tm, at: released_at, on: day, phase: "pre_game")
    create(:team_membership_change, team_membership: tm, season: season, kind: "release", effective_on: on, phase: phase, created_at: at)
  end

  def demotion_of(tm, at:, on: day, phase: "pre_game", squad: "second")
    create(:season_roster, season: season, team_membership: tm, squad: squad, registered_on: on, phase: phase, created_at: at)
  end

  # 放出の 3 秒前の同時点の降格（結ぶ候補）と、10 分前に手で入れた同時点の降格（候補ではない）
  let(:tm) { create(:team_membership, team: team) }
  let!(:release) { release_of(tm) }
  let!(:paired) { demotion_of(tm, at: released_at - 3.seconds) }
  let!(:manual) { demotion_of(tm, at: released_at - 10.minutes) }

  it "試運転(既定)は DB を書かず、候補 1 件を出す。10 分前の手の降格は候補に出ない" do
    output = nil
    expect { output = run_task }.not_to change { SeasonRoster.order(:id).pluck(:id, :team_membership_change_id) }

    expect(output).to include("DRY-RUN (DB unchanged)")
    expect(output).to include("結ぶ: 1 件")
    expect(output).to include("対の降格が見つからない放出: 0 件")
    expect(output).to include("すでに結んである放出: 0 件")
    expect(output).to include("候補が 2 件以上: 0 件")
  end

  it "APPLY=1 で 3 秒前の降格だけを放出の記録に結ぶ。手の降格は空のまま" do
    run_task("APPLY" => "1")

    expect(paired.reload.team_membership_change_id).to eq(release.id)
    expect(manual.reload.team_membership_change_id).to be_nil
  end

  it "APPLY=1 を 2 回流しても同じ結果（2 回目は結ぶ 0 件）" do
    run_task("APPLY" => "1")
    snapshot = SeasonRoster.order(:id).pluck(:id, :team_membership_change_id)

    output = run_task("APPLY" => "1")

    expect(SeasonRoster.order(:id).pluck(:id, :team_membership_change_id)).to eq(snapshot)
    expect(output).to include("結ぶ: 0 件")
    # 結んである放出は「見つからない」に数えない
    expect(output).to include("すでに結んである放出: 1 件").and include("対の降格が見つからない放出: 0 件")
  end

  describe "照合の境界（5 秒）" do
    it "放出のちょうど 5 秒前は結ぶ。6 秒前は結ばない" do
      edge_tm = create(:team_membership, team: team)
      release_of(edge_tm)
      edge = demotion_of(edge_tm, at: released_at - 5.seconds)
      far_tm = create(:team_membership, team: team)
      release_of(far_tm)
      far = demotion_of(far_tm, at: released_at - 6.seconds)

      output = run_task("APPLY" => "1")

      expect(edge.reload.team_membership_change_id).not_to be_nil
      expect(far.reload.team_membership_change_id).to be_nil
      expect(output).to include("対の降格が見つからない放出: 1 件")
    end

    it "放出より後に作られた降格は結ばない" do
      late_tm = create(:team_membership, team: team)
      release_of(late_tm)
      late = demotion_of(late_tm, at: released_at + 1.second)

      run_task("APPLY" => "1")

      expect(late.reload.team_membership_change_id).to be_nil
    end
  end

  describe "条件に合わないものは結ばない" do
    it "日付・区分・squad・選手が違う降格、すでに別の放出に結ばれた降格" do
      other_tm = create(:team_membership, team: team)
      release_of(other_tm)
      wrong_day = demotion_of(other_tm, at: released_at - 1.second, on: day - 1)
      wrong_phase = demotion_of(other_tm, at: released_at - 1.second, phase: "post_game")
      promotion = demotion_of(other_tm, at: released_at - 1.second, squad: "first")
      someone = create(:team_membership, team: team)
      wrong_player = demotion_of(someone, at: released_at - 1.second)
      taken = demotion_of(other_tm, at: released_at - 1.second)
      earlier_release = release_of(other_tm, at: released_at - 1.day, on: day)
      taken.update!(team_membership_change: earlier_release)

      output = run_task("APPLY" => "1")

      expect([ wrong_day, wrong_phase, promotion, wrong_player ].map { |r| r.reload.team_membership_change_id }).to all(be_nil)
      expect(taken.reload.team_membership_change_id).to eq(earlier_release.id)
      expect(output).to include("対の降格が見つからない放出")
    end
  end

  it "候補が 2 件以上なら最後に作られたものを結び、件数に数える" do
    multi_tm = create(:team_membership, team: team)
    multi_release = release_of(multi_tm)
    older = demotion_of(multi_tm, at: released_at - 4.seconds)
    newer = demotion_of(multi_tm, at: released_at - 2.seconds)

    output = run_task("APPLY" => "1")

    expect(newer.reload.team_membership_change_id).to eq(multi_release.id)
    expect(older.reload.team_membership_change_id).to be_nil
    expect(output).to include("候補が 2 件以上: 1 件")
  end

  it "放出時に 2軍だった選手（対の降格が無い放出）は、見つからない件数に数えるだけで何も書かない" do
    second_tm = create(:team_membership, team: team)
    release_of(second_tm)

    output = run_task("APPLY" => "1")

    expect(output).to include("対の降格が見つからない放出: 1 件")
    expect(SeasonRoster.where.not(team_membership_change_id: nil).count).to eq(1)
  end

  it "join・contract の記録は対象にしない" do
    join_tm = create(:team_membership, team: team)
    create(:team_membership_change, team_membership: join_tm, season: season, kind: "join", effective_on: day, created_at: released_at)
    d = demotion_of(join_tm, at: released_at - 1.second)

    run_task("APPLY" => "1")

    expect(d.reload.team_membership_change_id).to be_nil
  end

  it "TEAM_ID で絞る" do
    other = create(:team)
    other_season = create(:season, team: other)
    other_tm = create(:team_membership, team: other)
    other_release = create(:team_membership_change, team_membership: other_tm, season: other_season, kind: "release", effective_on: day, created_at: released_at)
    other_demotion = create(:season_roster, season: other_season, team_membership: other_tm, squad: "second", registered_on: day, created_at: released_at - 1.second)

    run_task("APPLY" => "1", "TEAM_ID" => other.id.to_s)

    expect(other_demotion.reload.team_membership_change_id).to eq(other_release.id)
    expect(paired.reload.team_membership_change_id).to be_nil
  end
end
