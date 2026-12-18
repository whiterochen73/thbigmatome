require "rails_helper"

# Test Basis: dh-registration-design DH-R01〜R05（context/thbig-dugout-dh-registration-design.md）
RSpec.describe SeasonSchedule, "DH を選べるか" do
  include ActiveSupport::Testing::TimeHelpers

  let(:season) { create(:season) }
  let(:jst) { ActiveSupport::TimeZone["Asia/Tokyo"] }

  # 既定の「今日」は境目の前（2026-12-10）に固定する（実時計に依存させない）。時刻を指定するテストは at を使う（travel_to の入れ子は Rails が許さない）
  let(:today) { jst.local(2026, 12, 10, 12, 0, 0) }
  before { travel_to(today) }
  after { travel_back }

  def at(time)
    travel_back
    travel_to(time) { yield }
    travel_to(today)
  end

  def sched(**attrs)
    create(:season_schedule, season: season, rules_year: nil, **attrs)
  end

  describe "result_registered_at（DH-R01）" do
    # Test Basis: dh-registration-design DH-R01
    it "結果が無い行は nil" do
      expect(sched.result_registered_at).to be_nil
    end

    # Test Basis: dh-registration-design DH-R01
    it "score が初めて入った保存の時刻が入る" do
      ss = sched
      at(jst.local(2026, 12, 20, 12, 0, 0)) { ss.update!(score: 3) }
      expect(ss.reload.result_registered_at).to eq(jst.local(2026, 12, 20, 12, 0, 0))
    end

    # Test Basis: dh-registration-design DH-R01
    it "opponent_score だけでも入る" do
      ss = sched
      ss.update!(opponent_score: 0)
      expect(ss.reload.result_registered_at).to be_present
    end

    # Test Basis: dh-registration-design DH-R01
    it "no_game が true になった保存でも入る" do
      ss = sched
      ss.update!(no_game: true)
      expect(ss.reload.result_registered_at).to be_present
    end

    # Test Basis: dh-registration-design DH-R01
    it "作成時に結果がある行にも入る" do
      expect(sched(score: 1, opponent_score: 2).result_registered_at).to be_present
    end

    # Test Basis: dh-registration-design DH-R01
    it "一度入れたら書き換えない" do
      ss = sched
      first = jst.local(2026, 12, 20, 12, 0, 0)
      travel_to(first) { ss.update!(score: 3) }
      at(jst.local(2027, 2, 1, 9, 0, 0)) { ss.update!(score: 4) }
      expect(ss.reload.result_registered_at).to eq(first)
    end

    # Test Basis: dh-registration-design DH-R01
    it "save(validate: false) でも入る（どの保存経路でも）" do
      ss = sched
      ss.score = 5
      ss.save!(validate: false)
      expect(ss.reload.result_registered_at).to be_present
    end

    # Test Basis: dh-registration-design DH-R01
    it "DH だけの保存では入らない" do
      ss = sched
      ss.update!(designated_hitter_enabled: true)
      expect(ss.reload.result_registered_at).to be_nil
    end
  end

  describe "dh_selectable?（DH-R03）" do
    # Test Basis: dh-registration-design DH-R03
    it "real_date 2026-12-19 は選べる" do
      expect(sched(real_date: Date.new(2026, 12, 19)).dh_selectable?).to be(true)
    end

    # Test Basis: dh-registration-design DH-R03
    it "real_date 2026-12-20 は選べない" do
      expect(sched(real_date: Date.new(2026, 12, 20)).dh_selectable?).to be(false)
    end

    # Test Basis: dh-registration-design DH-R03
    it "real_date があれば result_registered_at より優先する（2027 登録でも real_date 2026 なら選べる）" do
      ss = sched(real_date: Date.new(2026, 6, 1))
      at(jst.local(2027, 3, 1, 10, 0, 0)) { ss.update!(score: 1) }
      expect(ss.dh_selectable?).to be(true)
    end

    # Test Basis: dh-registration-design DH-R03
    it "real_date 無し・初回保存 2026-12-19 23:59:59 JST は選べる" do
      ss = sched
      at(jst.local(2026, 12, 19, 23, 59, 59)) { ss.update!(score: 1) }
      expect(ss.reload.dh_selectable?).to be(true)
    end

    # Test Basis: dh-registration-design DH-R03
    it "real_date 無し・初回保存 2026-12-20 00:00:00 JST は選べない" do
      ss = sched
      at(jst.local(2026, 12, 20, 0, 0, 0)) { ss.update!(score: 1) }
      expect(ss.reload.dh_selectable?).to be(false)
    end

    # Test Basis: dh-registration-design DH-R03
    it "UTC では 2026-12-19 15:00 は日本時間の 2026-12-20 なので選べない" do
      ss = sched
      at(Time.utc(2026, 12, 19, 15, 0, 0)) { ss.update!(score: 1) }
      expect(ss.reload.dh_selectable?).to be(false)
    end

    # Test Basis: dh-registration-design DH-R03
    it "real_date も結果も無い行は今日（日本時間）で決まる" do
      ss = sched
      at(jst.local(2026, 12, 19, 23, 59, 59)) { expect(ss.dh_selectable?).to be(true) }
      at(jst.local(2026, 12, 20, 0, 0, 0)) { expect(ss.dh_selectable?).to be(false) }
    end
  end

  describe "保存の検証（DH-R05）" do
    # Test Basis: dh-registration-design DH-R05
    it "2027 の real_date を入れる保存で DH が false のままなら 422 相当（invalid）" do
      ss = sched(designated_hitter_enabled: false)
      expect(ss.update(real_date: Date.new(2027, 1, 5))).to be(false)
      expect(ss.errors[:designated_hitter_enabled]).to be_present
    end

    # Test Basis: dh-registration-design DH-R05
    it "2027 の real_date を入れて同時に DH を true にすれば通る" do
      ss = sched(designated_hitter_enabled: false)
      expect(ss.update(real_date: Date.new(2027, 1, 5), designated_hitter_enabled: true)).to be(true)
    end

    # Test Basis: dh-registration-design DH-R05
    it "2027 の real_date の行で DH を false にする保存は通らない" do
      ss = sched(real_date: Date.new(2027, 1, 5), designated_hitter_enabled: true)
      expect(ss.update(designated_hitter_enabled: false)).to be(false)
    end

    # Test Basis: dh-registration-design DH-R05
    it "2027 に初めて結果を入れる保存で DH が false のままなら通らない" do
      ss = sched(designated_hitter_enabled: false)
      at(jst.local(2027, 1, 10, 9, 0, 0)) do
        expect(ss.update(score: 3, opponent_score: 1)).to be(false)
      end
      expect(ss.reload.score).to be_nil
    end

    # Test Basis: dh-registration-design DH-R05
    it "2027 に初めて結果を入れる保存で DH が null でも通る（show が true を返す）" do
      ss = sched
      at(jst.local(2027, 1, 10, 9, 0, 0)) do
        expect(ss.update(score: 3, opponent_score: 1)).to be(true)
      end
    end

    # Test Basis: dh-registration-design DH-R05
    it "2026 に結果を保存済みの行は、2027 になっても DH false で再保存できる（指示 4）" do
      ss = sched(designated_hitter_enabled: false)
      at(jst.local(2026, 12, 10, 9, 0, 0)) { ss.update!(score: 3, opponent_score: 1) }
      at(jst.local(2027, 2, 1, 9, 0, 0)) do
        expect(ss.reload.update(designated_hitter_enabled: false, score: 4)).to be(true)
        expect(ss.reload.designated_hitter_enabled).to be(false)
      end
    end

    # Test Basis: dh-registration-design DH-R05
    it "2026 の real_date を後から入れた行は、選べるに戻り false を保存できる" do
      ss = sched(real_date: Date.new(2027, 1, 5), designated_hitter_enabled: true)
      expect(ss.update(real_date: Date.new(2026, 12, 1), designated_hitter_enabled: false)).to be(true)
      expect(ss.dh_selectable?).to be(true)
    end

    # Test Basis: dh-registration-design DH-R05
    it "初回保存が 2026-12-20 00:00:00 JST で DH が false のままなら 422 相当（境目ちょうど）" do
      ss = sched(designated_hitter_enabled: false)
      at(jst.local(2026, 12, 20, 0, 0, 0)) { expect(ss.update(score: 1)).to be(false) }
    end

    # Test Basis: dh-registration-design DH-R05
    it "初回保存が 2026-12-19 23:59:59 JST なら DH false のままで通る" do
      ss = sched(designated_hitter_enabled: false)
      at(jst.local(2026, 12, 19, 23, 59, 59)) { expect(ss.update(score: 1)).to be(true) }
    end

    # Test Basis: dh-registration-design DH-R05
    it "選べない行で DH 以外の列だけを保存しても、既に false が入っている行は止まらない（取込系を止めない）" do
      ss = sched(designated_hitter_enabled: false, real_date: Date.new(2026, 12, 1))
      ss.update_columns(real_date: Date.new(2027, 1, 5))
      expect(ss.reload.update(venue: "ch1")).to be(true)
    end
  end

  describe "no_game の行には DH の検証を当てない（DH-R05）" do
    # Test Basis: dh-registration-design DH-R05
    it "境目以降に no_game を真にする保存は、DH が false のままでも通る" do
      ss = sched(designated_hitter_enabled: false)
      at(jst.local(2026, 12, 21, 9, 0, 0)) { expect(ss.update(no_game: true)).to be(true) }
    end

    # Test Basis: dh-registration-design DH-R05
    it "no_game が真の行は、境目以降の real_date を入れても DH false のまま通る" do
      ss = sched(designated_hitter_enabled: false, no_game: true)
      expect(ss.update(real_date: Date.new(2027, 1, 5))).to be(true)
    end
  end

  describe "rules_year 2027 の行でも DH 以外は変わらない（回帰）" do
    # Test Basis: dh-registration-design 回帰（オープナー・契約は rules_year のまま。DH-R08）
    it "2027 の行はオープナー加算あり・通常契約なし。DH は保存値のまま false を保存できる（real_date なし・今日 2026）" do
      ss = create(:season_schedule, season: season, rules_year: 2027)
      expect(ss.rule_set).to have_attributes(opener_surcharge: true, normal_contract: false, field_cost_limit: 70)
      at(jst.local(2026, 12, 10, 9, 0, 0)) { expect(ss.update(designated_hitter_enabled: false)).to be(true) }
    end
  end
end
