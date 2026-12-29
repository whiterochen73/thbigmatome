require "rails_helper"

# Test Basis: cmd_3109 の 3109f（レビュー subtask_3109e の指摘）。選手一覧とチーム編成の SQL の回数は、人数を増やしても増えない
RSpec.describe "選手一覧とチーム編成の SQL の回数", type: :request do
  include_context "authenticated user"

  let(:team) { create(:team, user: user) }
  let!(:season) { build_season_with_boundary(team) }
  let!(:cost) { create(:cost, start_date: CostRulesYearStamp::DEFAULT_FROM, end_date: nil) }
  let(:date) { ContractSwitchHelper::BOUNDARY.to_s }

  def with_position(card, position)
    card.player_card_defenses.create!(position: position, range_value: 2, error_rank: "B")
    card
  end

  def member(player, card, validate: true)
    create(:cost_player, cost: cost, player: player, normal_cost: 5, two_way_cost: 8)
    membership = build(:team_membership, team: team, player: player, player_card: card, selected_cost_type: "normal_cost")
    membership.save!(validate: validate)
    create(:team_membership_change, team_membership: membership, season: season, kind: "join",
                                    effective_on: ContractSwitchHelper::BOUNDARY, selected_cost_type: "normal_cost", player_card: card)
  end

  # 投手カード 1 枚・2 枚持ち・PM のカードの選手・ハチナイの選手
  def add_members(index)
    single = create(:player)
    member(single, with_position(pitcher_card(single), "OF"))
    both, pitcher, fielder = two_card_player
    with_position(fielder, "SS")
    member(both, with_position(pitcher, "P"))
    original = create(:player, name: "原作選手#{index} (湘南)")
    member(original, with_position(fielder_card(original, set: pm_set), "SS"))
    hachinai = create(:player, number: (10 + index).to_s)
    member(hachinai, with_position(pitcher_card(hachinai, set: hachinai_set), "P"))
  end

  def sql_count(path, params = {})
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:cached] || %w[SCHEMA TRANSACTION].include?(payload[:name]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get path, params: params }
    expect(response).to have_http_status(:ok)
    count
  end

  def expect_constant(path, params = {})
    add_members(0)
    few = sql_count(path, params)
    (1..3).each { |i| add_members(i) }

    expect(sql_count(path, params)).to eq(few)
    expect(response.parsed_body.size).to eq(16)
  end

  it "GET /players は人数を増やしても回数が同じ" do
    expect_constant("/api/v1/players")
    expect(response.parsed_body.first.keys).not_to include("normal_cost_contract_kinds", "normal_cost_column_hidden")
  end

  it "GET team_players は人数を増やしても回数が同じ" do
    expect_constant("/api/v1/teams/#{team.id}/team_players")
  end

  it "GET team_players の日付の指定ありも、人数を増やしても回数が同じ" do
    expect_constant("/api/v1/teams/#{team.id}/team_players", { target_date: date })
  end

  it "まとめて引いても、同名のハチナイの二刀流の選手がいる PM の選手は、今の呼び名のまま" do
    add_members(0)
    namesake = create(:player, name: "同名選手", number: "5")
    pitcher_card(namesake, set: hachinai_set)
    # 同じキャラの 2 人目は検査に当たるので、検査を通さずに用意する（まとめて引く時に同じ名前が 2 回現れる形）
    originals = [ [ "町田", true ], [ "湘南", false ] ].map do |variant, validate|
      player = create(:player, name: "同名選手 (#{variant})")
      member(player, with_position(fielder_card(player, set: pm_set), "SS"), validate: validate)
      player
    end

    [ {}, { target_date: date } ].each do |params|
      get "/api/v1/teams/#{team.id}/team_players", params: params
      rows = response.parsed_body.index_by { |p| p["id"] }

      originals.each { |p| expect(rows.fetch(p.id)["contract_named_2027"]).to be(false), params.to_s }
      expect(rows.values.count { |p| p["contract_named_2027"] }).to eq(3), params.to_s
    end
  end
end
