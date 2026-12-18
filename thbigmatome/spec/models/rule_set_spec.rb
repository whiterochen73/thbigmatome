require "rails_helper"

# Test Basis: context/thbig-dugout-2027-prep-design.md Y27-E01 / Y27-E02 / §7.1 / §8.1（RuleSet）
RSpec.describe RuleSet do
  # Test Basis: dh-registration-design DH-R08（dh_always は RuleSet から外す）
  it "dh_always を持たない（DH-R08）" do
    expect(described_class.for_year(2027)).not_to respond_to(:dh_always)
    expect(YAML.safe_load_file(described_class::CONFIG_PATH).values.flat_map(&:keys)).not_to include("dh_always")
  end

  describe ".for_year" do
    it "nil は legacy（2026 まで）。上限なし・オープナー加算なし" do
      rs = described_class.for_year(nil)
      expect(rs).to have_attributes(year: nil, field_cost_limit: nil, opener_surcharge: false)
    end

    it "2027 は 上限 70・オープナー加算あり" do
      rs = described_class.for_year(2027)
      expect(rs).to have_attributes(year: 2027, field_cost_limit: 70, opener_surcharge: true)
    end

    it "legacy は通常契約を選べる。2027 は選べない（契約の切り替えの設計 §6.1）" do
      expect(described_class.for_year(nil).normal_contract).to be(true)
      expect(described_class.for_year(2027).normal_contract).to be(false)
    end

    it "文字列の年も引ける" do
      expect(described_class.for_year("2027").year).to eq(2027)
    end

    it "表に無い年は例外" do
      expect { described_class.for_year(2026) }.to raise_error(ArgumentError)
      expect { described_class.for_year(2030) }.to raise_error(ArgumentError)
    end
  end

  describe ".years / .latest" do
    it "years は年のキーの一覧（legacy を含まない）" do
      expect(described_class.years).to eq([ 2027 ])
    end

    it "latest は最大の年の値" do
      expect(described_class.latest.year).to eq(2027)
      expect(described_class.latest.field_cost_limit).to eq(70)
    end
  end
end
