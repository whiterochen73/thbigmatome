require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md §2・§5（CV-R01〜R06・CV-INV01・INV02・INV06・INV07・INV10）。
# 時点（日程の行のルールの年、または作成日）からコスト表の版を 1 つ引く。
RSpec.describe CostVersionResolver do
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }

  def resolver = described_class.new

  describe "#for_rules_year（CV-R01・R02）" do
    it "CV-R01: 印の付いた年はその年の版を返す" do
      expect(resolver.for_rules_year(2027)).to eq(new_cost)
    end

    it "CV-R01: nil（legacy）は legacy の版を返す" do
      expect(resolver.for_rules_year(nil)).to eq(old_cost)
    end

    it "CV-R02: その年の版が無ければ、それより前の年の最も大きい版を返す" do
      stamped = [ build_stubbed(:cost, rules_year: 2027, start_date: Date.new(2026, 12, 19)), build_stubbed(:cost, rules_year: 2029, start_date: Date.new(2028, 12, 1)) ]
      legacy = build_stubbed(:cost, rules_year: nil, start_date: Date.new(2025, 12, 28))
      r = described_class.new([ legacy ] + stamped)

      expect(r.for_rules_year(2028)).to eq(stamped[0])
      expect(r.for_rules_year(2029)).to eq(stamped[1])
      expect(r.for_rules_year(2030)).to eq(stamped[1])
    end

    it "CV-R02: より前の年の版が無ければ legacy の版を返す（境: 最小の印の年の 1 つ前）" do
      stamped = build_stubbed(:cost, rules_year: 2027, start_date: Date.new(2026, 12, 19))
      legacy = build_stubbed(:cost, rules_year: nil, start_date: Date.new(2025, 12, 28))

      expect(described_class.new([ legacy, stamped ]).for_rules_year(2026)).to eq(legacy)
    end
  end

  describe "#legacy（CV-R03・CV-INV06）" do
    it "CV-R03: 印の無い版が複数あれば、最初の印の版より前に始まるもののうち start_date が最新のものを返す" do
      older = create(:cost, name: "2024年版", start_date: Date.new(2024, 12, 28), end_date: Date.new(2025, 12, 27))
      old_cost.update!(end_date: Date.new(2026, 12, 18))

      expect(resolver.legacy).to eq(old_cost)
      expect(older.start_date).to be < old_cost.start_date
    end

    it "CV-R03: start_date が同じなら id が大きい方を返す" do
      twin = create(:cost, name: "同日", start_date: CostVersionHelper::OLD_COST_START, end_date: Date.new(2026, 12, 18))

      expect(resolver.legacy).to eq(twin)
    end

    it "CV-INV06: 最初の印の版より後に始まる印の無い版は、legacy の答えにならない" do
      new_cost.update!(end_date: Date.new(2027, 5, 31))
      create(:cost, name: "後から作った印なし", start_date: Date.new(2027, 6, 1), end_date: nil)

      expect(resolver.legacy).to eq(old_cost)
      expect(resolver.for_rules_year(nil)).to eq(old_cost)
      expect(resolver.for_rules_year(2027)).to eq(new_cost)
    end

    it "CV-R03: 最初の印の版と同じ日に始まる印の無い版は候補にならない（境: start_date < 最初の印の start_date）" do
      same_day = create(:cost, name: "同じ開始日の印なし", start_date: CostVersionHelper::NEW_COST_START, end_date: Date.new(2026, 12, 20))

      expect(resolver.legacy).to eq(old_cost)
      expect(same_day).not_to eq(resolver.legacy)
    end

    it "CV-R03: 最初の印の版の前日に始まる印の無い版は候補になる（境の反対側）" do
      day_before = create(:cost, name: "前日開始の印なし", start_date: CostVersionHelper::NEW_COST_START - 1, end_date: CostVersionHelper::NEW_COST_START - 1)

      expect(resolver.legacy).to eq(day_before)
    end

    it "CV-R03: 印の無い版が 1 つも無ければ、印の版のうち最も古いものを返す" do
      old_cost.destroy!
      expect(resolver.legacy).to eq(new_cost)
    end

    it "CV-INV07: 版が 1 つも無ければ nil を返す（どの引き方でも）" do
      Cost.destroy_all
      r = resolver

      expect(r.legacy).to be_nil
      expect(r.for_rules_year(2027)).to be_nil
      expect(r.for_created_at(Time.current)).to be_nil
    end
  end

  describe "#for_created_at（CV-R04・CV-INV10）" do
    it "CV-INV10: 日本時間 2026-12-18 23:59:59（UTC 14:59:59）は旧版" do
      expect(resolver.for_created_at(CostVersionHelper::JST_BOUNDARY_UTC - 1)).to eq(old_cost)
    end

    it "CV-INV10: 日本時間 2026-12-19 0:00:00（UTC 2026-12-18 15:00:00）は新版（開始日の当日は新しい版に入る）" do
      expect(resolver.for_created_at(CostVersionHelper::JST_BOUNDARY_UTC)).to eq(new_cost)
    end

    it "CV-R04: UTC では 12/18 のままの時刻（UTC 12/18 9:00 = 日本時間 18:00）は旧版、UTC 12/19 0:00（日本時間 9:00）は新版" do
      expect(resolver.for_created_at(Time.utc(2026, 12, 18, 9, 0, 0))).to eq(old_cost)
      expect(resolver.for_created_at(Time.utc(2026, 12, 19, 0, 0, 0))).to eq(new_cost)
    end

    it "CV-R04: 最初の印の版の開始日より前は legacy" do
      expect(resolver.for_created_at(Time.utc(2025, 1, 1))).to eq(old_cost)
    end

    it "CV-R04: 開始日の前日（日本時間 2026-12-18 の昼）は旧版、後日（2027 年）は新版" do
      expect(resolver.for_created_at(Time.utc(2026, 12, 18, 3, 0, 0))).to eq(old_cost)
      expect(resolver.for_created_at(Time.utc(2027, 6, 1))).to eq(new_cost)
    end

    it "CV-R04: created_at が nil なら今の時刻を作成日とする（境の両側）" do
      travel_to(CostVersionHelper::JST_BOUNDARY_UTC - 1) { expect(resolver.for_created_at(nil)).to eq(old_cost) }
      travel_to(CostVersionHelper::JST_BOUNDARY_UTC) { expect(resolver.for_created_at(nil)).to eq(new_cost) }
    end

    it "CV-R04: 印の年が複数あれば、start_date <= 作成日 を満たす最も大きい年の版を返す" do
      y27 = build_stubbed(:cost, rules_year: 2027, start_date: Date.new(2026, 12, 19))
      y28 = build_stubbed(:cost, rules_year: 2028, start_date: Date.new(2027, 12, 19))
      legacy = build_stubbed(:cost, rules_year: nil, start_date: Date.new(2025, 12, 28))
      r = described_class.new([ legacy, y27, y28 ])

      expect(r.for_created_at(Time.utc(2027, 12, 18, 14, 59, 59))).to eq(y27)
      expect(r.for_created_at(Time.utc(2027, 12, 18, 15, 0, 0))).to eq(y28)
    end

    it "CV-INV03: 印の無い版の start_date・end_date では決めない（end_date の穴や重なりで答えが変わらない）" do
      new_cost.update!(end_date: Date.new(2027, 1, 1))
      create(:cost, name: "穴あきの印なし", start_date: Date.new(2026, 12, 25), end_date: nil)

      expect(resolver.for_created_at(Time.utc(2026, 12, 30))).to eq(new_cost)
    end
  end

  describe "#for_membership（CV-R05・CV-R06）" do
    let(:team) { create(:team) }

    context "シーズンがあるチーム" do
      let!(:season) { build_cost_version_season(team) }

      it "CV-R05: 日程の行の rules_year で決める（5/1 は旧版、5/2 は新版。実際の日付は見ない）" do
        expect(resolver.for_membership(team: team, created_at: nil, date: CostVersionHelper::LEGACY_DAY)).to eq(old_cost)
        expect(resolver.for_membership(team: team, created_at: nil, date: CostVersionHelper::RULES27_DAY)).to eq(new_cost)
      end

      it "CV-R05: 作成日が新版の開始日以降でも、日程の行が legacy なら旧版（作成日は見ない）" do
        expect(resolver.for_membership(team: team, created_at: Time.utc(2027, 1, 1), date: CostVersionHelper::LEGACY_DAY)).to eq(old_cost)
      end

      it "CV-R05: 作成日が旧版の時期でも、日程の行が 2027 なら新版" do
        expect(resolver.for_membership(team: team, created_at: Time.utc(2025, 1, 1), date: CostVersionHelper::RULES27_DAY)).to eq(new_cost)
      end

      it "CV-R05: 日付を省くとシーズンの現在日で決める" do
        pin_current_date(season, CostVersionHelper::RULES27_DAY)

        expect(resolver.for_membership(team: team, created_at: nil)).to eq(new_cost)
      end

      it "CV-R06: 日程の行が無い日付は legacy" do
        expect(resolver.for_membership(team: team, created_at: Time.utc(2027, 1, 1), date: Date.new(2026, 5, 3))).to eq(old_cost)
        expect(resolver.for_membership(team: team, created_at: nil, date: Date.new(2020, 1, 1))).to eq(old_cost)
      end

      it "CV-R05: 日程の行の rules_year が null の日と 2027 の日の境（5/1 と 5/2）で版が替わる" do
        versions = [ CostVersionHelper::LEGACY_DAY, CostVersionHelper::RULES27_DAY ].map { |d| resolver.for_membership(team: team, created_at: nil, date: d) }

        expect(versions).to eq([ old_cost, new_cost ])
      end
    end

    context "シーズンの無いチーム" do
      it "CV-R05: 作成日で決める（境の両側）" do
        expect(resolver.for_membership(team: team, created_at: CostVersionHelper::JST_BOUNDARY_UTC - 1)).to eq(old_cost)
        expect(resolver.for_membership(team: team, created_at: CostVersionHelper::JST_BOUNDARY_UTC)).to eq(new_cost)
      end

      it "CV-R05: 作成日が nil なら今の時刻（これから作る行）" do
        travel_to(CostVersionHelper::JST_BOUNDARY_UTC - 1) { expect(resolver.for_membership(team: team, created_at: nil)).to eq(old_cost) }
        travel_to(CostVersionHelper::JST_BOUNDARY_UTC) { expect(resolver.for_membership(team: team, created_at: nil)).to eq(new_cost) }
      end

      it "CV-R05: date を渡しても無視する（日付の無い経路）" do
        expect(resolver.for_membership(team: team, created_at: CostVersionHelper::JST_BOUNDARY_UTC - 1, date: Date.new(2030, 1, 1))).to eq(old_cost)
      end
    end
  end

  describe "不変条件" do
    it "CV-INV01: 印が 1 つも無い間は、どの時点も Cost.current_cost と同じ版を読む" do
      Cost.update_all(rules_year: nil)
      new_cost.update_columns(start_date: Date.new(2026, 12, 19)) # end_date が空の行 = start_date 最新の行
      r = resolver
      team = create(:team)
      build_cost_version_season(team)

      expect(Cost.current_cost).to eq(new_cost)
      expect(r.for_rules_year(2027)).to eq(Cost.current_cost)
      expect(r.for_rules_year(nil)).to eq(Cost.current_cost)
      expect(r.for_created_at(Time.utc(2025, 1, 1))).to eq(Cost.current_cost)
      expect(r.for_membership(team: team, created_at: nil, date: CostVersionHelper::LEGACY_DAY)).to eq(Cost.current_cost)
      expect(r.for_membership(team: team, created_at: nil, date: CostVersionHelper::RULES27_DAY)).to eq(Cost.current_cost)
    end

    it "CV-INV02: 新しい印の版を足しても、legacy の時点の版は変わらない" do
      before = resolver.for_rules_year(nil)
      new_cost.update!(end_date: Date.new(2027, 12, 18))
      create(:cost, name: "もう 1 つの印なし", start_date: Date.new(2027, 12, 19), end_date: nil)

      expect(resolver.for_rules_year(nil)).to eq(before)
    end

    it "Cost.for_rules_year は resolver の近道" do
      expect(Cost.for_rules_year(2027)).to eq(new_cost)
      expect(Cost.for_rules_year(nil)).to eq(old_cost)
    end
  end
end
