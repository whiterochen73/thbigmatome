require "rails_helper"

# Test Basis: context/thbig-bench-rule-adjudications.md AMB-29 の 2026-12-29 追記（Operator「その２人は二刀流１本で入れておいてほしい。」）・cmd_3108
RSpec.describe Player, "二刀流だけにする選手（球詠の 2 人）" do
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

      it "2027 の時点で選べる契約は二刀流だけ" do
        expect(player.available_cost_types_at(rules27, card)).to eq(%w[two_way_cost])
        expect(player.contract_selectable_at?(rules27, "two_way_cost", card)).to be(true)
        expect(player.contract_selectable_at?(rules27, "normal_cost", card)).to be(false)
      end

      it "通常契約を選べる時点の選べる契約は今のまま（二刀流は出さない）" do
        # id が SPECIAL_PITCHER_FIELDER_PLAYER_IDS に当たると投手専念・野手専念が付くので、含む・含まないで見る
        expect(player.available_cost_types_at(legacy, card)).to include("normal_cost", "relief_only_cost")
        expect(player.available_cost_types_at(legacy, card)).not_to include("two_way_cost")
        expect(player.contract_selectable_at?(legacy, "normal_cost", card)).to be(true)
      end

      it "二刀流契約は投手にも野手にも数え、投げる・先発の判定はカードのまま、野手コストは通常の値" do
        cost = create(:cost, end_date: nil)
        create(:cost_player, cost: cost, player: player, normal_cost: 5, two_way_cost: 5)
        membership = TeamMembership.new(player: player, player_card: card, selected_cost_type: "two_way_cost")
        normal = TeamMembership.new(player: player, player_card: card, selected_cost_type: "normal_cost")

        expect(membership.pitcher_fielder_kind).to eq(:two_way)
        expect(normal.pitcher_fielder_kind).to eq(:fielder_only)
        %i[pitching_role? starter_pitcher_role? relief_only_role? roster_position].each do |judge|
          expect(membership.public_send(judge)).to eq(normal.public_send(judge)), judge.to_s
        end
        expect(membership.selected_cost_value(cost)).to eq(5)
        expect(player.field_role_and_cost(card, cost)).to eq([ "fielder", 5 ])
      end
    end
  end
end
