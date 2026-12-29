require "rails_helper"
require "csv"

# Test Basis: context/thbig-team-builder-design.md §4.4・§8.1 受け入れ基準 1（区分の列の値は PM 58・AP 17・完走カード 66。もう一度取り込んでも差が 0）。
RSpec.describe "player_cards.csv の区分（original_kind）" do
  let(:cards) { CSV.read(Rails.root.join("db/import/player_cards.csv"), headers: true) }
  let(:expected) { CSV.read(Rails.root.join("spec/fixtures/files/original_kinds_3106.csv"), headers: true).to_h { |r| [ r["card_seq"], r["original_kind"] ] } }

  it "末尾の列で、了承された 141 枚だけに値がある" do
    expect(cards.headers.last).to eq("original_kind")
    actual = cards.filter_map { |r| [ r["card_seq"], r["original_kind"] ] if r["original_kind"].present? }.to_h
    expect(actual).to eq(expected)
    expect(actual.values.tally).to eq("pm" => 58, "ap" => 17, "kanso" => 66)
  end

  it "現行のオリジナル系のカードには全部に区分がある" do
    current = CardSet::IMPORT_DEFINITIONS.select { |_, d| d[:series] == "original" && d[:current] }.keys
    missing = cards.select { |r| current.include?(r["card_source"]) && r["official_use_prohibited"] != "true" && r["original_kind"].blank? }
    expect(missing.map { |r| r["card_seq"] }).to eq([])
  end

  it "取り込むと DB に入り、もう一度取り込んでも差が出ない" do
    out = StringIO.new
    CardImporter.new(data_dir: Rails.root.join("db/import"), out: out).run
    expect(PlayerCard.where.not(original_kind: nil).group(:original_kind).count).to eq("pm" => 58, "ap" => 17, "kanso" => 66)

    second = CardImporter.new(data_dir: Rails.root.join("db/import"), out: StringIO.new).run
    expect(second.report.map { |r| r["kind"] }.grep(/\A(created|matched_changed)/)).to eq([])
    expect(PlayerCard.where.not(original_kind: nil).count).to eq(141)
  end
end
