require "rails_helper"

# Test Basis: context/thbig-dugout-2027-contract-switch-design.md §6.3（保存の検査）・§6.4.1（印）。
# 通常契約を選べない時点（日程の行の rules_year が 2027）に、その時点で選べない契約を書く保存を止める。legacy の時点は通す。
RSpec.describe TeamMembershipWriter, "2027 の契約の検査" do
  let(:team) { create(:team) }
  let!(:season) { build_season_with_boundary(team) }
  let!(:cost) { create(:cost, start_date: Date.new(2020, 1, 1), end_date: nil) }
  let(:legacy_day) { ContractSwitchHelper::BOUNDARY - 1 }
  let(:rules27_day) { ContractSwitchHelper::BOUNDARY }

  def entry(player, card, cost_type: "normal_cost", **extra)
    { player_id: player.id, selected_cost_type: cost_type, excluded_from_team_total: false, display_name: nil, player_card_id: card&.id }.merge(extra)
  end

  def write(players, date, commissioner: false)
    described_class.new(team: team, user: nil, commissioner: commissioner, check_team_total: false).update!(players, date: date)
  end

  let!(:two_card) { two_card_player }
  let(:player) { two_card[0] }
  let(:pitcher) { two_card[1] }
  let(:fielder) { two_card[2] }

  describe "境の日付（現在日の前日・当日）" do
    it "legacy の最終日（現在日の前日）は、2 枚持ちの通常契約を書ける" do
      expect { write([ entry(player, pitcher) ], legacy_day) }.not_to raise_error
    end

    it "2027 の最初の日（現在日の当日）は、2 枚持ちの通常契約を書けない（理由に通常契約・日付が入る）" do
      expect { write([ entry(player, pitcher) ], rules27_day) }
        .to raise_error(ActiveRecord::RecordInvalid, /通常契約を選べません.*#{rules27_day}|#{rules27_day}.*通常契約を選べません/)
    end

    it "2027 の日でも、コミッショナーは同じく止まる（登録の制限と同じく例外にしない）" do
      expect { write([ entry(player, pitcher) ], rules27_day, commissioner: true) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "2027 の日に、2 枚持ちを投手専念・野手専念・二刀流で書くのは通る" do
      %w[pitcher_only_cost fielder_only_cost two_way_cost].each_with_index do |type, i|
        expect { write([ entry(player, pitcher, cost_type: type) ], rules27_day + i) }.not_to raise_error
      end
    end

    it "legacy の日に書いた通常契約が 2027 の日へ続いても、legacy の保存は止めず警告にとどめる" do
      result = write([ entry(player, pitcher) ], legacy_day)

      expect(result.warnings.join).to include("通常契約を選べません")
    end

    it "シーズンの日程の行が無い日付は legacy として扱い、書ける" do
      expect { write([ entry(player, pitcher) ], Date.new(2020, 1, 1)) }.not_to raise_error
    end
  end

  describe "選手の種類ごと" do
    it "2027 の日に、カードが 1 種類の選手の通常契約は書ける（投手契約・野手契約の呼び名になるだけ）" do
      one_card = create(:player)
      card = pitcher_card(one_card)

      expect { write([ entry(one_card, card) ], rules27_day) }.not_to raise_error
    end

    it "ハチナイの二刀流選手は、2027 の日も契約を書ける（対象外のまま）" do
      hachinai = create(:player, number: "10")
      card = pitcher_card(hachinai, set: hachinai_set)

      expect { write([ entry(hachinai, card, cost_type: "two_way_cost") ], rules27_day) }.not_to raise_error
      expect { write([ entry(hachinai, card, cost_type: "pitcher_only_cost") ], rules27_day + 1) }.not_to raise_error
    end

    it "千亦は、PM 以外のカードの登録では 2027 の日に二刀流以外を書けず、二刀流なら書ける" do
      chimata = create(:player, name: "天弓 千亦")
      card = fielder_card(chimata)

      expect { write([ entry(chimata, card, cost_type: "fielder_only_cost") ], rules27_day) }.to raise_error(ActiveRecord::RecordInvalid, /二刀流契約にする必要/)
      expect { write([ entry(chimata, card, cost_type: "two_way_cost") ], rules27_day) }.not_to raise_error
    end

    it "千亦を PM のカードで登録している時は、自動で二刀流にならず通常契約も書ける" do
      chimata = create(:player, name: "天弓 千亦")
      fielder_card(chimata)
      pm_card = fielder_card(chimata, set: pm_set)

      expect { write([ entry(chimata, pm_card) ], rules27_day) }.not_to raise_error
    end
  end

  describe "残った通常契約があるチーム" do
    let!(:leftover) { create(:team_membership, team: team, player: player, player_card: pitcher, selected_cost_type: "normal_cost") }

    it "ほかの選手だけを変えた保存は、残った通常契約で止まらない" do
      other = create(:player)
      other_card = fielder_card(other)

      expect { write([ entry(player, pitcher), entry(other, other_card) ], rules27_day) }.not_to raise_error
      expect(team.all_team_memberships.where(player_id: other.id)).to exist
    end

    it "残った選手の表示名・コスト除外だけを変える保存も止まらない" do
      expect { write([ entry(player, pitcher, excluded_from_team_total: true, display_name: "別名") ], rules27_day) }.not_to raise_error
    end

    it "残った選手の契約を二刀流へ直す保存は通る" do
      write([ entry(player, pitcher, cost_type: "two_way_cost") ], rules27_day)

      expect(RosterState.at(team, rules27_day).fetch(leftover.id).selected_cost_type).to eq("two_way_cost")
    end

    it "残った選手のカードだけを替える保存（付け替え）は、通常契約のままだと止まる" do
      expect { write([ entry(player, fielder) ], rules27_day) }.to raise_error(ActiveRecord::RecordInvalid, /通常契約を選べません/)
    end
  end
end
