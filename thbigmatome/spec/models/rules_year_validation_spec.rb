require "rails_helper"

# Test Basis: context/thbig-dugout-2027-prep-design.md Y27-INV03 / Y27-INV05 / Y27-E03〜E05 / §8.1（検証）
RSpec.describe "rules_year の検証と DH 常時あり" do
  let(:season) { create(:season) }

  describe "Schedule#rules_year" do
    it "null と 2027 は通る" do
      expect(Schedule.new(name: "a", rules_year: nil)).to be_valid
      expect(Schedule.new(name: "a", rules_year: 2027)).to be_valid
    end

    it "2026・2030 は通らない" do
      expect(Schedule.new(name: "a", rules_year: 2026)).not_to be_valid
      expect(Schedule.new(name: "a", rules_year: 2030)).not_to be_valid
    end
  end

  describe "SeasonSchedule#rules_year" do
    it "null と 2027 は通る" do
      expect(build(:season_schedule, season: season, rules_year: nil)).to be_valid
      expect(build(:season_schedule, season: season, rules_year: 2027)).to be_valid
    end

    it "2026・2030 は通らない" do
      expect(build(:season_schedule, season: season, rules_year: 2026)).not_to be_valid
      expect(build(:season_schedule, season: season, rules_year: 2030)).not_to be_valid
    end
  end

  describe "SeasonSchedule#rule_set" do
    it "null は legacy、2027 は 2027 の値" do
      expect(build(:season_schedule, season: season, rules_year: nil).rule_set.year).to be_nil
      expect(build(:season_schedule, season: season, rules_year: 2027).rule_set.dh_always).to be(true)
    end
  end

  describe "DH の false の保存（Y27-INV05）" do
    it "2027 の行で true → false への変更は通らない" do
      ss = create(:season_schedule, season: season, rules_year: 2027, designated_hitter_enabled: true)
      expect(ss.update(designated_hitter_enabled: false)).to be(false)
      expect(ss.errors[:designated_hitter_enabled]).to be_present
    end

    it "2027 の行で null → false も通らない" do
      ss = create(:season_schedule, season: season, rules_year: 2027)
      expect(ss.update(designated_hitter_enabled: false)).to be(false)
    end

    it "2027 の行で true は通る" do
      ss = create(:season_schedule, season: season, rules_year: 2027)
      expect(ss.update(designated_hitter_enabled: true)).to be(true)
    end

    it "2027 の行で DH 以外の値を保存しても、既に false が入っている行は止まらない（値が変わる時だけ検査）" do
      ss = create(:season_schedule, season: season, rules_year: nil, designated_hitter_enabled: false)
      ss.update_column(:rules_year, 2027)
      expect(ss.reload.update(score: 3)).to be(true)
    end

    it "legacy の行は true・false・null のどれも保存できる" do
      ss = create(:season_schedule, season: season, rules_year: nil)
      [ true, false, nil, false ].each do |v|
        expect(ss.update(designated_hitter_enabled: v)).to be(true)
        expect(ss.reload.designated_hitter_enabled).to eq(v)
      end
    end
  end
end
