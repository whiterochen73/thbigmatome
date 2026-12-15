require "rails_helper"
require "csv"

# Test Basis: cmd_1898 subtask_1898b §1（PM2026 在籍 → PM2027 の付け替え）。
# 当て先は同じ Player・同じ種別・同じ variant の現行 PM 系カード 1 枚。既定は dry-run（書かない）。実行は writer 経由で変更記録を足し、戻しは足した記録を消す。
RSpec.describe PmCardSwap do
  let!(:pm2026) { create(:card_set, name: "PM2026", set_type: "pm2026", is_current: false) }
  let!(:pm2027) { create(:card_set, name: "PM2027", set_type: "pm2027", is_current: true) }
  let(:team) { create(:team) }
  let!(:season) { create(:season, team: team, current_date: Date.new(2026, 5, 15)) }
  let!(:cost) { create(:cost, start_date: Date.new(2020, 1, 1), end_date: nil) }

  # 在籍中の PM2026 は、PM2026 が現行だった頃に登録されたもの。作る間だけ現行に戻す（カード変更時の検査が現行外を拒むため）
  def membership_with(card, team: self.team, **attrs)
    was = card.card_set.is_current
    card.card_set.update_column(:is_current, true)
    create(:team_membership, team: team, player: card.player, player_card: card, **attrs)
  ensure
    card.card_set.update_column(:is_current, was)
  end

  def old_and_new(variant: nil, card_type: "batter", player: create(:player))
    old = create(:player_card, player: player, card_set: pm2026, card_type: card_type, variant: variant)
    new = create(:player_card, player: player, card_set: pm2027, card_type: card_type, variant: variant)
    [ old, new ]
  end

  describe "#plan（読むだけ）" do
    it "同じ Player・種別・variant の現行 PM カードがあれば付け替え対象にする（コスト・中身の差の印つき）" do
      old, new = old_and_new(variant: "湘南")
      tm = membership_with(old)

      row = described_class.new.plan.sole

      expect(row.status).to eq("swap")
      expect([ row.membership_id, row.from_card_id, row.to_card_id ]).to eq([ tm.id, old.id, new.id ])
      expect(row.cost_changed).to be(false)
      expect(row.content_changed).to be(false)
    end

    it "カードの中身（打撃表以外の数値）が違えば content_changed の印を付ける" do
      old, new = old_and_new
      new.update!(steal_start: old.steal_start + 1)
      membership_with(old)

      expect(described_class.new.plan.sole.content_changed).to be(true)
    end

    it "バイオリズムの結果の記載（biorhythm_effect）が違っても content_changed の印を付ける（cmd_2020）" do
      old, new = old_and_new(card_type: "pitcher")
      new.update!(biorhythm_period: "春夏秋の土用", biorhythm_effect: "ホームラン")
      old.update!(biorhythm_period: "春夏秋の土用")
      membership_with(old)

      expect(described_class.new.plan.sole.content_changed).to be(true)
    end

    it "種別違い（PM2027 は投手だけ）は当てず、理由を出す" do
      player = create(:player)
      old = create(:player_card, player: player, card_set: pm2026, card_type: "batter")
      create(:player_card, player: player, card_set: pm2027, card_type: "pitcher")
      membership_with(old)

      row = described_class.new.plan.sole
      expect(row.status).to eq("skip")
      expect(row.reason).to start_with("no_target")
    end

    it "variant 違い（空と UR）は当てない" do
      player = create(:player)
      old = create(:player_card, player: player, card_set: pm2026, variant: "UR")
      create(:player_card, player: player, card_set: pm2027, variant: nil)
      membership_with(old)

      expect(described_class.new.plan.sole.status).to eq("skip")
    end

    it "現行の PM2027 のカードが無ければ当てない" do
      old = create(:player_card, card_set: pm2026)
      membership_with(old)

      expect(described_class.new.plan.sole.reason).to start_with("no_target")
    end

    it "同キャラの別 Player にだけ当て先がある時は、手がかりを理由に書いて付け替えない" do
      base = create(:player, name: "西行寺 幽々子")
      twin = create(:player, name: "西行寺 幽々子(楼閣)")
      old = create(:player_card, player: base, card_set: pm2026, variant: "楼閣")
      create(:player_card, player: twin, card_set: pm2027)
      membership_with(old)

      row = described_class.new.plan.sole
      expect(row.status).to eq("skip")
      expect(row.reason).to include("same character, other player")
    end

    it "公式戦使用不可の PM2027 カードには替えない" do
      old, new = old_and_new
      new.update!(official_use_prohibited: true)
      membership_with(old)

      expect(described_class.new.plan.sole.reason).to eq("target_official_use_prohibited")
    end

    it "退団済み（on_team = false）・現行セットのカード・カード無しの所属は対象にしない" do
      old, = old_and_new
      membership_with(old, on_team: false)
      current_card = create(:player_card, card_set: pm2027)
      membership_with(current_card)
      create(:team_membership, team: team, player_card: nil)

      expect(described_class.new.plan).to be_empty
    end

    it "TEAM_IDS・MEMBERSHIP_IDS で絞れる" do
      other_team = create(:team)
      create(:season, team: other_team)
      old1, = old_and_new
      old2, = old_and_new
      old3, = old_and_new
      tm1 = membership_with(old1)
      membership_with(old2, team: other_team)
      tm3 = membership_with(old3)

      expect(described_class.new(team_ids: [ team.id ]).plan.map(&:membership_id)).to contain_exactly(tm1.id, tm3.id)
      expect(described_class.new(membership_ids: [ tm3.id ]).plan.map(&:membership_id)).to eq([ tm3.id ])
    end

    it "コストが変わる付け替えは cost_changed の印を付ける" do
      old, new = old_and_new
      membership_with(old)
      create(:cost_player, cost: cost, player: old.player, player_card: old, normal_cost: 4)
      create(:cost_player, cost: cost, player: new.player, player_card: new, normal_cost: 6)

      row = described_class.new.plan.sole
      expect([ row.cost_before, row.cost_after, row.cost_changed ]).to eq([ 4, 6, true ])
    end
  end

  # cmd_2009: 年度版が投手カードと野手カードの 2 枚持ちに分かれた選手（THBIG2026 の 9 人）。当て先を契約で決める（by_contract）
  describe "by_contract（2 枚持ちの当て先を契約で決める）" do
    let!(:annual25) { create(:card_set, name: "2025THBIG", year: 2025, set_type: "annual", series: "touhou", is_current: false) }
    let!(:annual26) { create(:card_set, name: "THBIG2026", year: 2026, set_type: "annual", series: "touhou", is_current: true) }

    def pair_player(contract)
      player = create(:player)
      old = create(:player_card, player: player, card_set: annual25, card_type: "pitcher")
      pit = create(:player_card, player: player, card_set: annual26, card_type: "pitcher")
      bat = create(:player_card, player: player, card_set: annual26, card_type: "batter")
      tm = membership_with(old)
      tm.update_columns(selected_cost_type: contract)
      [ tm, pit, bat ]
    end

    def plan(by_contract:) = described_class.new(from_sets: [ "2025THBIG" ], to_sets: [ "THBIG2026" ], by_contract: by_contract).plan

    it "野手専念は野手カード、投手専念・救援専任・通常・二刀流（仮）は投手カードへ。契約は変えない。理由（契約名）が行に残る" do
      expected = { "fielder_only_cost" => :bat, "pitcher_only_cost" => :pit, "relief_only_cost" => :pit, "normal_cost" => :pit, "two_way_cost" => :pit }
      made = expected.keys.to_h { |c| [ c, pair_player(c) ] }

      rows = plan(by_contract: true).index_by(&:selected_cost_type)

      expected.each do |contract, which|
        _, pit, bat = made.fetch(contract)
        row = rows.fetch(contract)
        expect(row.status).to eq("swap"), contract
        expect(row.to_card_id).to eq((which == :bat ? bat : pit).id), contract
        expect(row.target_card_type).to eq(which == :bat ? "batter" : "pitcher")
        expect(row.target_rule).to eq("contract:#{contract}")
      end
      expect(described_class::CONTRACT_CARD_TYPE.keys).to match_array(expected.keys)
    end

    it "by_contract でなければ従来どおり今のカードと同じ種別（投手カード）へ。野手専念も投手カードに付く（既定は変えない）" do
      tm, pit, = pair_player("fielder_only_cost")

      row = plan(by_contract: false).sole

      expect([ row.membership_id, row.to_card_id, row.target_rule ]).to eq([ tm.id, pit.id, "same_card_type" ])
    end

    it "2 枚持ちでない選手（新しいセットに投手カードだけ）の野手専念は、野手カードが無いので投手カードのまま（従来の規則）" do
      player = create(:player)
      old = create(:player_card, player: player, card_set: annual25, card_type: "pitcher")
      pit = create(:player_card, player: player, card_set: annual26, card_type: "pitcher")
      membership_with(old).update_columns(selected_cost_type: "fielder_only_cost")

      row = plan(by_contract: true).sole

      expect([ row.to_card_id, row.target_rule ]).to eq([ pit.id, "same_card_type" ])
    end

    it "実行すると野手専念の在籍が野手カードに付き、契約は fielder_only_cost のまま。明細 CSV に契約と当て先の理由の列が出る" do
      tm, _, bat = pair_player("fielder_only_cost")

      swap = described_class.new(from_sets: [ "2025THBIG" ], to_sets: [ "THBIG2026" ], by_contract: true)
      rows = swap.apply!(dry_run: false)
      io = StringIO.new
      described_class.plan_csv(rows, io)

      expect(rows.sole.status).to eq("applied")
      expect([ tm.reload.player_card_id, tm.selected_cost_type ]).to eq([ bat.id, "fielder_only_cost" ])
      csv = CSV.parse(io.string, headers: true).first
      expect(csv.to_h.slice("selected_cost_type", "target_card_type", "target_rule")).to eq("selected_cost_type" => "fielder_only_cost", "target_card_type" => "batter", "target_rule" => "contract:fielder_only_cost")
    end
  end

  describe "#apply!" do
    it "dry-run は DB を書かない（変更記録も増えない）" do
      old, = old_and_new
      tm = membership_with(old)

      rows = nil
      expect { rows = described_class.new.apply!(dry_run: true) }.not_to change { [ TeamMembershipChange.count, tm.reload.player_card_id ] }
      expect(rows.sole.status).to eq("dry_run_ok")
    end

    it "実行すると現在日付で contract の変更記録を足し、所属のカードが替わる。契約・除外・表示名は今のまま" do
      old, new = old_and_new
      tm = membership_with(old, selected_cost_type: "fielder_only_cost", display_name: "表示", excluded_from_team_total: true)

      row = described_class.new.apply!(dry_run: false).sole

      expect(row.status).to eq("applied")
      expect(tm.reload.player_card_id).to eq(new.id)
      expect([ tm.selected_cost_type, tm.display_name, tm.excluded_from_team_total ]).to eq([ "fielder_only_cost", "表示", true ])
      contract = TeamMembershipChange.where(team_membership: tm, kind: "contract").sole
      expect([ contract.effective_on, contract.phase, contract.player_card_id ]).to eq([ Date.new(2026, 5, 15), "pre_game", new.id ])
      expect(row.change_ids).to include(contract.id)
    end

    it "対象でない所属は放出されず、値も変わらない（writer は送られなかった在籍者を放出するため）" do
      old, new = old_and_new
      membership_with(old)
      bystander = create(:team_membership, team: team, selected_cost_type: "normal_cost", squad: "second")
      other_old, = old_and_new
      other_tm = membership_with(other_old)

      described_class.new(membership_ids: [ other_tm.id ]).apply!(dry_run: false)

      expect(bystander.reload.on_team).to be(true)
      expect(TeamMembershipChange.where(team_membership: bystander, kind: "release")).to be_empty
      expect(TeamMembership.find_by(player_card_id: old.id)).to be_present # 絞りの外の所属は PM2026 のまま
      expect(TeamMembership.find_by(player_card_id: new.id)).to be_nil
    end

    it "同じチームの複数の所属を替えられる" do
      old1, new1 = old_and_new
      old2, new2 = old_and_new
      membership_with(old1)
      membership_with(old2)

      rows = described_class.new.apply!(dry_run: false)

      expect(rows.map(&:status)).to eq(%w[applied applied])
      expect(TeamMembership.where(team: team).pluck(:player_card_id)).to contain_exactly(new1.id, new2.id)
    end

    it "検査で止まった所属は理由つきで飛ばし、ほかの所属は続ける" do
      old1, = old_and_new
      old2, new2 = old_and_new
      tm1 = membership_with(old1)
      tm2 = membership_with(old2)
      # tm1 の当て先だけ、書く直前に現行外へ（card_registration_error が止める）
      allow(TeamMembership).to receive(:card_registration_error).and_wrap_original do |m, card|
        card&.id == PlayerCard.find_by(player_id: tm1.player_id, card_set_id: pm2027.id).id ? "登録できないカード" : m.call(card)
      end

      rows = described_class.new.apply!(dry_run: false)

      expect(rows.map { |r| [ r.membership_id, r.status ] }).to eq([ [ tm1.id, "invalid" ], [ tm2.id, "applied" ] ])
      expect(rows.first.reason).to include("登録できないカード")
      expect(tm1.reload.player_card_id).to eq(old1.id)
      expect(tm2.reload.player_card_id).to eq(new2.id)
    end

    it "現在日より後の日付の変更記録を持つ所属は、写しが上書きされるので替えず理由を出す" do
      old, = old_and_new
      tm = membership_with(old)
      create(:team_membership_change, team_membership: tm, season: season, kind: "join", effective_on: Date.new(2026, 1, 1),
                                      selected_cost_type: "normal_cost", player_card: old)
      create(:team_membership_change, team_membership: tm, season: season, kind: "contract", effective_on: Date.new(2026, 7, 1),
                                      selected_cost_type: "normal_cost", player_card: old)

      row = described_class.new.apply!(dry_run: false).sole

      expect(row.status).to eq("not_applied")
      expect(row.reason).to eq("later_dated_change_records_exist")
      expect(tm.reload.player_card_id).to eq(old.id)
      expect(TeamMembershipChange.where(team_membership: tm).count).to eq(2)
    end

    it "シーズンの無いチームは行のカードを直接書き換える（変更記録は足さない）" do
      no_season_team = create(:team)
      old, new = old_and_new
      tm = membership_with(old, team: no_season_team)

      row = described_class.new(team_ids: [ no_season_team.id ]).apply!(dry_run: false).sole

      expect(row.status).to eq("applied")
      expect(tm.reload.player_card_id).to eq(new.id)
      expect(TeamMembershipChange.where(team_membership: tm)).to be_empty
    end
  end

  describe ".revert!" do
    def swap_and_csv(**filter)
      rows = described_class.new(**filter).apply!(dry_run: false)
      io = StringIO.new
      described_class.revert_csv(rows, io)
      CSV.parse(io.string, headers: true).map(&:to_h)
    end

    it "戻し用 CSV で元のカードに戻り、足した変更記録も消える" do
      old, new = old_and_new
      tm = membership_with(old)
      before_changes = TeamMembershipChange.count
      entries = swap_and_csv
      expect(tm.reload.player_card_id).to eq(new.id)
      expect(entries.sole["from_card_id"]).to eq(old.id.to_s)

      results = described_class.revert!(entries, dry_run: false)

      expect(results.sole[:status]).to eq("restored")
      expect(tm.reload.player_card_id).to eq(old.id)
      expect(TeamMembershipChange.count).to be >= before_changes
      expect(TeamMembershipChange.where(team_membership: tm, kind: "contract")).to be_empty
    end

    it "dry-run の戻しは書かない" do
      old, new = old_and_new
      tm = membership_with(old)
      entries = swap_and_csv

      described_class.revert!(entries, dry_run: true)

      expect(tm.reload.player_card_id).to eq(new.id)
    end

    it "付け替えの後でカードや記録が動いた所属は戻さず理由を出す" do
      old, new = old_and_new
      tm = membership_with(old)
      entries = swap_and_csv
      other = create(:player_card, player: old.player, card_set: pm2027, variant: "別")
      tm.update_columns(player_card_id: other.id)

      expect(described_class.revert!(entries, dry_run: false).sole[:status]).to eq("skip")

      tm.update_columns(player_card_id: new.id)
      later = TeamMembershipChange.create!(team_membership: tm, season: season, kind: "contract", effective_on: Date.new(2026, 6, 1),
                                           phase: "pre_game", selected_cost_type: "normal_cost", player_card_id: new.id)
      result = described_class.revert!(entries, dry_run: false).sole
      expect(result[:reason]).to eq("later_changes_exist")
      expect(later.reload).to be_present
      expect(tm.reload.player_card_id).to eq(new.id)
    end

    it "シーズンの無いチームの所属も戻せる" do
      no_season_team = create(:team)
      old, new = old_and_new
      tm = membership_with(old, team: no_season_team)
      entries = swap_and_csv(team_ids: [ no_season_team.id ])
      expect(tm.reload.player_card_id).to eq(new.id)

      described_class.revert!(entries, dry_run: false)

      expect(tm.reload.player_card_id).to eq(old.id)
    end
  end

  # 同じセット内の差し替え（cmd_2007）。PM2027 の 12/10 版で、智夜は旧版（440）が廃止になり新版（577）が足された。
  # 旧版は現行セットの中で印だけが付く（PM2026 → PM2027 の付け替えの対象外）ので、card_seq の対で明示する。
  describe "replacements（card_seq の対。同じセットの中の差し替え）" do
    # [印つきの旧版, 新版]。旧版は variant「旧」・新版は素（同じ Player・種別・variant は 1 枚だけという鍵のため）
    def prohibited_and_replacement(player: create(:player), old_seq: 440, new_seq: 577)
      old = create(:player_card, player: player, card_set: pm2027, card_seq: old_seq, variant: "旧")
      new = create(:player_card, player: player, card_set: pm2027, card_seq: new_seq)
      [ old, new ]
    end

    def membership_then_prohibit(card, **attrs)
      tm = create(:team_membership, team: team, player: card.player, player_card: card, **attrs)
      card.update_column(:official_use_prohibited, true)
      tm
    end

    it "指定した旧版の在籍だけを、指定した新版へ替える対象にする（variant が違っても。同じ Player・同じ種別は必須）" do
      old, new = prohibited_and_replacement
      tm = membership_then_prohibit(old)
      other = create(:team_membership, team: create(:team), player_card: create(:player_card, card_set: pm2027, card_seq: 450))

      rows = described_class.new(replacements: { 440 => 577 }).plan

      expect(rows.map(&:membership_id)).to eq([ tm.id ]) # 対に無いカードの在籍（other）は出ない
      expect(rows.sole.status).to eq("swap")
      expect([ rows.sole.from_card_id, rows.sole.to_card_id, rows.sole.from_set, rows.sole.to_set ]).to eq([ old.id, new.id, "PM2027", "PM2027" ])
      expect(other).to be_present
    end

    it "既定（replacements なし）の付け替えは、同じセット内の印つきカードを対象にしない（従来どおり）" do
      old, = prohibited_and_replacement
      membership_then_prohibit(old)

      expect(described_class.new.plan).to be_empty
    end

    it "新版を nil にした対（おくでら まさし のような廃止だけのカード）は付け替えず、在籍の一覧として理由 no_replacement を出す" do
      lone = create(:player_card, card_set: pm2027, card_seq: 558)
      tm = membership_then_prohibit(lone)

      row = described_class.new(replacements: { 558 => nil }).plan.sole

      expect([ row.membership_id, row.status, row.reason, row.player_id ]).to eq([ tm.id, "skip", "no_replacement", lone.player_id ])
    end

    it "別の Player のカードや、別の種別のカードには替えない（no_target）。印つきの新版にも替えない" do
      old, = prohibited_and_replacement
      membership_then_prohibit(old)
      create(:player_card, card_set: pm2027, card_seq: 600) # 別の Player
      expect(described_class.new(replacements: { 440 => 600 }).plan.sole.reason).to start_with("no_target")

      create(:player_card, player: old.player, card_set: pm2027, card_seq: 601, card_type: "pitcher", variant: "別種別")
      expect(described_class.new(replacements: { 440 => 601 }).plan.sole.reason).to start_with("no_target")

      PlayerCard.find_by!(card_seq: 577).update_column(:official_use_prohibited, true)
      expect(described_class.new(replacements: { 440 => 577 }).plan.sole.reason).to eq("target_official_use_prohibited")
    end

    it "実行すると所属のカードが新版に替わり、変更記録が足され、戻し用 CSV で戻せる。dry-run は書かない" do
      old, new = prohibited_and_replacement
      tm = membership_then_prohibit(old, selected_cost_type: "fielder_only_cost")
      swap = -> { described_class.new(replacements: { 440 => 577 }) }

      expect { swap.call.apply!(dry_run: true) }.not_to change { [ TeamMembershipChange.count, tm.reload.player_card_id ] }
      row = swap.call.apply!(dry_run: false).sole

      expect(row.status).to eq("applied")
      expect(tm.reload.player_card_id).to eq(new.id)
      expect(tm.selected_cost_type).to eq("fielder_only_cost")
      io = StringIO.new
      described_class.revert_csv([ row ], io)
      entries = CSV.parse(io.string, headers: true).map(&:to_h)
      expect(described_class.revert!(entries, dry_run: false).sole[:status]).to eq("restored")
      expect(tm.reload.player_card_id).to eq(old.id)
    end
  end
end
