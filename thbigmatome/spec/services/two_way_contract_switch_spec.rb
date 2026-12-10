require "rails_helper"
require "csv"
require "stringio"

# Test Basis: context/thbig-dugout-2027-contract-switch-design.md §6.5 と Operator の決定（2026-12-11）。
#   - 対象: THBIG2026 で新たに二刀流になった 5 人の通常契約と、千亦・ハルヒ（PM 以外のカードで登録）の二刀流以外の契約
#   - Operator の決定（2026-12-11）: 魔理沙・天子・飯綱丸（2025 から両方を持つ）の通常契約も二刀流へ書く。専念契約・救援は今のまま。
#     二刀流コストが空の行は書かずに一覧へ。ハチナイの二刀流選手は対象外
RSpec.describe TwoWayContractSwitch do
  let(:team) { create(:team) }
  let!(:season) { build_season_with_boundary(team) }
  let!(:cost) { create(:cost, start_date: Date.new(2020, 1, 1), end_date: nil) }
  let(:date) { ContractSwitchHelper::BOUNDARY }

  def add(player, card, cost_type: "normal_cost", normal: 5, two_way: 8, team: self.team, **attrs)
    CostPlayer.find_or_create_by!(cost: cost, player: player) { |cp| cp.assign_attributes(normal_cost: normal, two_way_cost: two_way) }
    create(:team_membership, team: team, player: player, player_card: card, selected_cost_type: cost_type, **attrs)
  end

  def new_two_way(name = "古明地 さとり", **opts)
    player, pitcher, = two_card_player(name: name)
    [ add(player, pitcher, **opts), player ]
  end

  def contract_of(tm)
    RosterState.at(team, date).fetch(tm.id).selected_cost_type
  end

  def run(dry_run: false, **opts)
    described_class.new(**opts).apply!(dry_run: dry_run)
  end

  describe "対象の決め方" do
    it "新たに二刀流になった 5 人と、2025 から両方を持つ 3 人の通常契約は二刀流へ書く（カードは今のまま）" do
      names = %w[古明地さとり 聖白蓮 宮出口瑞霊 玉造魅須丸 庭渡久侘歌 霧雨魔理沙 比那名居天子 飯綱丸龍]
      tms = names.map { |key| new_two_way(key).first }
      card_ids = tms.map(&:player_card_id)

      rows = run

      expect(rows.map(&:status)).to all(eq("applied"))
      expect(rows.size).to eq(8)
      tms.each { |tm| expect(contract_of(tm)).to eq("two_way_cost") }
      expect(tms.map { |tm| tm.reload.player_card_id }).to eq(card_ids)
    end

    it "魔理沙相当（2025 から両方を持つ 2 枚持ち）の通常契約は二刀流へ書き、変更記録が残る" do
      tm, = new_two_way("霧雨 魔理沙")

      rows = run

      expect(rows.sole).to have_attributes(membership_id: tm.id, status: "applied", from_cost_type: "normal_cost", to_cost_type: "two_way_cost")
      expect(contract_of(tm)).to eq("two_way_cost")
      expect(TeamMembershipChange.where(team_membership_id: tm.id)).not_to be_empty
    end

    it "魔理沙相当の専念契約（投手専念・野手専念）は一覧にも出さず、そのまま" do
      tm1, = new_two_way("比那名居 天子", cost_type: "pitcher_only_cost")
      tm2, = new_two_way("飯綱丸 龍", cost_type: "fielder_only_cost")

      expect(run).to be_empty
      expect(contract_of(tm1)).to eq("pitcher_only_cost")
      expect(contract_of(tm2)).to eq("fielder_only_cost")
    end

    it "魔理沙相当でも二刀流コストが空なら書かず two_way_cost_missing で一覧に出す" do
      tm, = new_two_way("霧雨 魔理沙", two_way: nil)

      expect(run.sole).to have_attributes(membership_id: tm.id, status: "skip", reason: "two_way_cost_missing")
      expect(contract_of(tm)).to eq("normal_cost")
    end

    it "5 人でも、カードが 1 種類なら（2 枚持ちでないので）対象にしない" do
      player = create(:player, name: "聖 白蓮")
      add(player, pitcher_card(player))

      expect(run).to be_empty
    end

    it "千亦は二刀流以外の契約（投手専念・野手専念）を二刀流へ書く。二刀流なら何もしない" do
      chimata = create(:player, name: "天弓 千亦")
      card = fielder_card(chimata)
      tm1 = add(chimata, card, cost_type: "fielder_only_cost")
      other_team = create(:team)
      build_season_with_boundary(other_team)
      tm2 = add(chimata, card, cost_type: "pitcher_only_cost", team: other_team)
      third_team = create(:team)
      build_season_with_boundary(third_team)
      add(chimata, card, cost_type: "two_way_cost", team: third_team)

      rows = run

      expect(rows.map(&:membership_id)).to contain_exactly(tm1.id, tm2.id)
      expect(rows.map(&:status)).to all(eq("applied"))
      expect(TeamMembership.where(id: [ tm1.id, tm2.id ]).pluck(:selected_cost_type)).to all(eq("two_way_cost"))
    end

    it "千亦を PM のカードで登録している行は書かない" do
      chimata = create(:player, name: "天弓 千亦")
      fielder_card(chimata)
      tm = add(chimata, fielder_card(chimata, set: pm_set), cost_type: "fielder_only_cost")

      expect(run).to be_empty
      expect(contract_of(tm)).to eq("fielder_only_cost")
    end

    it "ハチナイの二刀流選手の契約は対象外" do
      player = create(:player, name: "古明地 さとり", number: "10")
      add(player, pitcher_card(player, set: hachinai_set))

      expect(run).to be_empty
    end

    it "有効でないチーム・シーズンの無いチームは対象にしない。TEAM_IDS で絞れる" do
      tm, = new_two_way
      inactive = create(:team, is_active: false)
      build_season_with_boundary(inactive)
      p2, pit2, = two_card_player(name: "聖 白蓮")
      add(p2, pit2, team: inactive)
      no_season = create(:team)
      p3, pit3, = two_card_player(name: "玉造 魅須丸")
      add(p3, pit3, team: no_season)

      expect(run.map(&:membership_id)).to eq([ tm.id ])
      expect(run(team_ids: [ create(:team).id ])).to be_empty
    end
  end

  describe "二刀流コストが空の行" do
    it "書かずに一覧へ出す（0 で数えられるのを避ける）" do
      tm, = new_two_way(two_way: nil)

      row = run.sole

      expect(row).to have_attributes(membership_id: tm.id, status: "skip", reason: "two_way_cost_missing")
      expect(contract_of(tm)).to eq("normal_cost")
    end

    it "コストのある行は書き、空の行だけ飛ばす（同じ実行の中で）" do
      ok, = new_two_way("聖 白蓮")
      empty, = new_two_way("玉造 魅須丸", two_way: nil)

      statuses = run.to_h { |r| [ r.membership_id, r.status ] }

      expect(statuses).to eq(ok.id => "applied", empty.id => "skip")
    end
  end

  describe "dry-run・APPLY・再実行・戻し" do
    let!(:target) { new_two_way.first }
    let!(:chimata_tm) do
      chimata = create(:player, name: "天弓 千亦")
      add(chimata, fielder_card(chimata), cost_type: "pitcher_only_cost", excluded_from_team_total: true, display_name: "ちまた")
    end

    def fingerprint
      TeamMembership.order(:id).map { |t| t.attributes.except("selected_cost_type", "updated_at") }
    end

    it "dry-run は DB を変えず、実行と同じ件数・切り替え先を出す" do
      before = fingerprint
      changes_before = TeamMembershipChange.count

      rows = run(dry_run: true)

      expect(rows.map(&:status)).to eq(%w[dry_run_ok dry_run_ok])
      expect(rows.map(&:to_cost_type)).to all(eq("two_way_cost"))
      expect(TeamMembership.order(:id).pluck(:selected_cost_type)).to eq(%w[normal_cost pitcher_only_cost])
      expect(fingerprint).to eq(before)
      expect(TeamMembershipChange.count).to eq(changes_before)
    end

    it "APPLY で書き、他の列（カード・コスト除外・表示名）は変えない。再実行は 0 件" do
      before = fingerprint

      rows = run

      expect(rows.map(&:status)).to eq(%w[applied applied])
      expect(fingerprint).to eq(before) # selected_cost_type と updated_at 以外は同じ
      expect(TeamMembership.order(:id).pluck(:selected_cost_type)).to all(eq("two_way_cost"))
      expect(chimata_tm.reload).to have_attributes(excluded_from_team_total: true, display_name: "ちまた")
      expect(run).to be_empty
    end

    it "戻し用 CSV で元の契約へ戻る（dry-run の戻しは何も変えない）" do
      io = StringIO.new
      described_class.revert_csv(run, io)
      entries = CSV.parse(io.string, headers: true).map(&:to_h)
      expect(entries.size).to eq(2)

      dry = described_class.revert!(entries, dry_run: true)
      expect(dry.map { |r| r[:status] }).to all(eq("restored"))
      expect(TeamMembership.order(:id).pluck(:selected_cost_type)).to all(eq("two_way_cost"))

      results = described_class.revert!(entries, dry_run: false)

      expect(results.map { |r| r[:status] }).to all(eq("restored"))
      expect(TeamMembership.order(:id).pluck(:selected_cost_type)).to eq(%w[normal_cost pitcher_only_cost])
      expect(contract_of(target)).to eq("normal_cost")
      expect(TeamMembershipChange.where(team_membership_id: [ target.id, chimata_tm.id ])).to be_empty
    end

    it "戻す前に契約が変わっていれば戻さず理由を出す" do
      io = StringIO.new
      described_class.revert_csv(run, io)
      target.update_columns(selected_cost_type: "fielder_only_cost")
      entries = CSV.parse(io.string, headers: true).map(&:to_h)

      results = described_class.revert!(entries, dry_run: false)

      expect(results.find { |r| r[:membership_id] == target.id }).to include(status: "skip")
    end
  end

  it "二刀流への書き込みが検査で止まった所属は rejected として理由を出す（非コミッショナーで流した時）" do
    ok, = new_two_way("聖 白蓮")
    # 止まる条件そのものは writer の検査に任せ、ここでは writer の Rejected が一覧の status と理由に変わることだけを見る
    allow_any_instance_of(TeamMembershipWriter).to receive(:update!).and_raise(TeamMembershipWriter::Rejected.new("止まった"))

    row = run(commissioner: false).sole

    expect(row).to have_attributes(membership_id: ok.id, status: "rejected", reason: "止まった")
    expect(contract_of(ok)).to eq("normal_cost")
  end
end
