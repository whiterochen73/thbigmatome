require "rails_helper"

# Test Basis: context/thbig-dugout-2027-prep-design.md Y27-INV03 / Y27-E03〜E05 / §8.1（検証）
RSpec.describe "rules_year の検証" do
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
      expect(build(:season_schedule, season: season, rules_year: 2027).rule_set.opener_surcharge).to be(true)
    end
  end
end
