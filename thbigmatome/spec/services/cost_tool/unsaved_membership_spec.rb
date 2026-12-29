require "rails_helper"

# コスト検索ツールの書き出し（context/thbig-team-builder-design.md §4.3・§4.5）の前提:
# 保存しない TeamMembership で契約とコストを引いても、所属の表（team_memberships）を読まない。
RSpec.describe "保存しない TeamMembership のコスト計算" do
  def tables_read
    sqls = []
    callback = ->(_n, _s, _f, _i, payload) { sqls << payload[:sql] unless payload[:name] == "SCHEMA" }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { yield }
    sqls.join("\n")
  end

  let(:rule_set) { RuleSet.for_year(2027) }
  let(:cost) { create(:cost, rules_year: 2027) }
  let(:annual) { create(:card_set, is_current: true, name: "THBIG2026", series: "touhou") }
  let(:pm) { create(:card_set, is_current: true, name: "PM2027", set_type: "pm2027", year: 2027, series: "original") }

  it "契約 5 種類・PM のカード・カード専用の行を通しても team_memberships を読まない" do
    player = create(:player)
    cards = [ create(:player_card, player: player, card_set: annual, card_type: "pitcher", is_pitcher: true),
              create(:player_card, player: player, card_set: pm, card_type: "batter") ]
    create(:cost_player, cost: cost, player: player, normal_cost: 3, two_way_cost: 9)
    create(:cost_player, cost: cost, player: player, player_card: cards.last, normal_cost: 4)
    create(:team_membership, player: player, player_card: cards.first)

    loaded = PlayerCard.where(id: cards.map(&:id)).includes(:card_set, :player_card_defenses, player: [ :cost_players, { player_cards: :card_set } ]).to_a
    values = []
    sql = tables_read do
      loaded.each do |card|
        CostPlayer::VALUE_COLUMNS.each do |type|
          probe = TeamMembership.new(player: card.player, player_card: card, selected_cost_type: type.to_s)
          values << [ probe.selected_cost_value(cost.id), probe.contract_kind(rule_set) ]
        end
      end
    end

    expect(values.map(&:first)).to include(3, 4, 9)
    expect(sql).not_to match(/team_memberships/)
  end
end
