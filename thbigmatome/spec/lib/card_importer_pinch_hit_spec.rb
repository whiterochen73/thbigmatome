require "rails_helper"

# 本番に入っている古い形（対右 + 条件「代打」）のカードが、取り込みの流し直しで直ること（cmd_3048 / subtask_3048a）。
#
# Test Basis: AMB-61。DEPLOY.md の反映手順（master_traits → import:card_data）。CardImporter は CSV の語彙が引けない行があると子の行を消さない。
RSpec.describe "CardImporter: 特徴「代打」の古い行の直し" do
  before(:all) do
    load Rails.root.join("db/seeds/master_traits.rb")
    CardImporter.new(data_dir: Rails.root.join("db/import").to_s, out: StringIO.new).run
  end

  after(:all) { DatabaseCleaner.clean_with(:truncation) }

  def cards(seq) = PlayerCard.where(card_seq: seq).sole

  def shape(seq)
    cards(seq).player_card_traits.reload.includes(:trait_definition, :condition).sort_by(&:sort_order).map { |t| [ t.trait_definition.name, t.condition&.name ] }
  end

  def import(dry_run: false)
    out = StringIO.new
    importer = CardImporter.new(data_dir: Rails.root.join("db/import").to_s, dry_run: dry_run, out: out)
    importer.run
    importer.report.select { |r| r["tier"] == "trait" }
  end

  # 直す前の本番の形にする: 組の 13 枚は「X + 条件 代打」の 1 行、「代打」だけの 4 枚は特徴なし
  def make_old_shape
    pinch = TraitDefinition.find_by!(name: "代打")
    condition = TraitCondition.find_by!(name: "代打")
    # 402・564 の「代打」は cmd_3056 で足した野手側の行で、cmd_3048 の直しの対象（17 枚）ではない（投手側の「対右」に条件は付いていなかった）
    later = PlayerCard.where(card_seq: [ 402, 564 ]).select(:id)
    PlayerCardTrait.where(trait_definition: pinch).where.not(player_card_id: later).find_each do |row|
      card_id = row.player_card_id
      row.destroy!
      PlayerCardTrait.where(player_card_id: card_id).update_all(condition_id: condition.id, sort_order: 0)
    end
  end

  it "DRY_RUN は書かず、本取り込みで child_added 30 件・child_removed 13 件、流し直しは 0 件" do
    make_old_shape
    expect(shape(107)).to eq([ [ "対右", "代打" ] ])

    dry = import(dry_run: true)
    expect(shape(107)).to eq([ [ "対右", "代打" ] ])

    real = import
    expect(dry.map { |r| r["kind"] }.tally).to eq(real.map { |r| r["kind"] }.tally)
    expect(real.map { |r| r["kind"] }.tally).to eq("child_added" => 30, "child_removed" => 13)
    expect(shape(107)).to eq([ [ "代打", nil ], [ "対右", nil ] ])
    expect(shape(268)).to eq([ [ "代打", nil ] ])
    expect(import).to eq([])
  end

  it "特徴の定義「代打」を入れる前に取り込むと、古い行が消えずに残る（seed が先）" do
    make_old_shape
    definition = TraitDefinition.find_by!(name: "代打")
    PlayerCardTrait.where(trait_definition: definition).destroy_all # 定義が無ければ行も無い（make_old_shape が残す 402・564 の分）
    definition.destroy!

    import
    expect(shape(268)).to eq([])
    expect(shape(107)).to include([ "対右", "代打" ])
  end
end
