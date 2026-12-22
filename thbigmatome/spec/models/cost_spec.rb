require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md §2.2（同じ rules_year の版は高々 1 つ・CV-INV04）・§4.1。
RSpec.describe Cost do
  describe "rules_year" do
    it "CV-INV04: 印の無い（nil）版は複数あってよい" do
      create(:cost, name: "a", start_date: Date.new(2024, 12, 28), end_date: Date.new(2025, 12, 27), rules_year: nil)

      expect(build(:cost, name: "b", start_date: Date.new(2025, 12, 28), end_date: nil, rules_year: nil)).to be_valid
    end

    it "CV-INV04: 同じ rules_year の 2 行目は無効" do
      create(:cost, name: "a", start_date: Date.new(2026, 12, 19), end_date: Date.new(2027, 12, 18), rules_year: 2027)
      dup = build(:cost, name: "b", start_date: Date.new(2027, 12, 19), end_date: nil, rules_year: 2027)

      expect(dup).not_to be_valid
      expect(dup.errors[:rules_year]).to be_present
    end

    it "CV-INV04: 検証を飛ばしても、DB の一意の索引が同じ rules_year の 2 行目を止める" do
      create(:cost, name: "a", start_date: Date.new(2026, 12, 19), end_date: Date.new(2027, 12, 18), rules_year: 2027)
      dup = build(:cost, name: "b", start_date: Date.new(2027, 12, 19), end_date: nil, rules_year: 2027)

      expect { dup.save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "rule_sets.yml に無い年は無効（境: 2027 は有効、2028 は無効）" do
      expect(build(:cost, rules_year: 2027)).to be_valid
      expect(build(:cost, rules_year: 2028)).not_to be_valid
    end

    it "nil は有効" do
      expect(build(:cost, rules_year: nil)).to be_valid
    end
  end
end
