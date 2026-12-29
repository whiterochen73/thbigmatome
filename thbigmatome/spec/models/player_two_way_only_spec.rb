require "rails_helper"

# Test Basis: context/thbig-bench-rule-adjudications.md AMB-29 の 2026-12-29 訂正（Operator「藤原、川口は2Wではなく野手扱い。修正しておいて」・「通常契約はなくなった」）・cmd_3109
RSpec.describe Player, "投げられるが野手扱いの選手（球詠の 2 人）" do
  let(:legacy) { RuleSet.for_year(nil) }
  let(:rules27) { RuleSet.for_year(2027) }
  let(:tamayomi_set) { create(:card_set, name: "球詠2", set_type: "tamayomi2", series: "tamayomi", is_current: true) }

  # 実際のカードの形（card_seq 419・421）。投手カード 1 枚で、主な位置は内野手か外野手
  def build_player(name, positions, **card)
    player = create(:player, name: name, series: "tamayomi", number: "5")
    pitcher = pitcher_card(player, set: tamayomi_set, **card)
    positions.each { |position| pitcher.player_card_defenses.create!(position: position, range_value: 2, error_rank: "B") }
    [ described_class.includes(player_cards: [ :card_set, :player_card_defenses ]).find(player.id), pitcher.reload ]
  end

  [ [ "藤原 理沙", %w[3B P OF], { relief_stamina: 2 } ], [ "川口 息吹", %w[OF P], { starter_stamina: 4, relief_stamina: 1 } ] ].each do |name, positions, card_attrs|
    describe name do
      let(:built) { build_player(name, positions, **card_attrs) }
      let(:player) { built[0] }
      let(:card) { built[1] }

      it "二刀流だけにはしない（どの時点でも通常の値で持てて、二刀流は出ない）" do
        [ legacy, rules27 ].each do |rule_set|
          # id が SPECIAL_PITCHER_FIELDER_PLAYER_IDS に当たると投手専念・野手専念が付くので、含む・含まないで見る
          expect(player.available_cost_types_at(rule_set, card)).to include("normal_cost", "relief_only_cost")
          expect(player.available_cost_types_at(rule_set, card)).not_to include("two_way_cost")
          expect(player.contract_selectable_at?(rule_set, "normal_cost", card)).to be(true)
        end
      end

      it "2027 の契約の呼び名は野手契約。野手だけに数え、投げる・先発の判定はカードのまま" do
        membership = TeamMembership.new(player: player, player_card: card, selected_cost_type: "normal_cost")

        expect(membership.contract_kind(rules27)).to eq(:fielder)
        expect(membership.contract_kind(legacy)).to eq(:normal)
        expect(membership.send(:balance_roles)).to eq([ false, true ])
        expect(membership.pitching_role?).to be(true)
      end
    end
  end
end
