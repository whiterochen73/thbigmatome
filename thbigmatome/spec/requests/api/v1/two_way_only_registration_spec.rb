require "rails_helper"

# Test Basis: cmd_3108 の 3（2027 の時点で二刀流しか選べない選手は、追加画面で最初から二刀流が選ばれて保存できる）と
# cmd_3109（藤原 理沙・川口 息吹は通常の値の野手扱い。画面の呼び名は野手契約）。
# 画面に渡す材料（team_registration_players・cost_list）と、保存（team_players）
RSpec.describe "二刀流だけの選手の登録", type: :request do
  include_context "authenticated user"

  let(:team) { create(:team, user: user) }
  let!(:season) { build_season_with_boundary(team) }
  let!(:cost) { create(:cost, start_date: Date.new(2020, 1, 1), end_date: nil) }
  let(:legacy_day) { (ContractSwitchHelper::BOUNDARY - 1).to_s }
  let(:rules27_day) { ContractSwitchHelper::BOUNDARY.to_s }
  let(:player) { create(:player, name: "涼宮 ハルヒ") }
  let!(:card) { pitcher_card(player) }
  let!(:cost_player) { create(:cost_player, cost: cost, player: player, normal_cost: 3, two_way_cost: 3) }

  def registration_row(target)
    get "/api/v1/team_registration_players"
    response.parsed_body.find { |p| p["id"] == target.id }
  end

  def normal_contract(**params)
    get "/api/v1/teams/#{team.id}/cost_list", params: params
    response.parsed_body["normal_contract"]
  end

  def save(cost_type, date)
    post "/api/v1/teams/#{team.id}/team_players",
         params: { cost_list_id: cost.id, target_date: date,
                   players: [ { player_id: player.id, selected_cost_type: cost_type, excluded_from_team_total: false, player_card_id: card.id } ] },
         as: :json
  end

  it "選手の一覧は、二刀流だけになるカードと、通常契約を選べる時点で出さない契約を返す" do
    expect(registration_row(player)).to include("two_way_only_card_ids" => [ card.id ], "normal_contract_hidden_cost_types" => %w[two_way_cost])
  end

  it "千亦は PM のカードを二刀流だけに含めない。投手と野手の組を持つので隠す契約は無い" do
    chimata = create(:player, name: "天弓 千亦")
    annual = fielder_card(chimata)
    pitcher_card(chimata)
    pm = fielder_card(chimata, set: pm_set)

    row = registration_row(chimata)
    expect(row["two_way_only_card_ids"]).to include(annual.id)
    expect(row["two_way_only_card_ids"]).not_to include(pm.id)
    expect(row["normal_contract_hidden_cost_types"]).to eq([])
  end

  it "ほかの選手は空" do
    other = create(:player)
    fielder_card(other)

    expect(registration_row(other)).to include("two_way_only_card_ids" => [], "normal_contract_hidden_cost_types" => [])
  end

  it "選手の一覧は、通常の値の行を 2027 で何と呼ぶかをカードごとに返す。主な位置が投手でなければ野手" do
    ibuki = create(:player, name: "川口 息吹")
    ibuki_card = pitcher_card(ibuki)
    %w[OF P].each { |position| ibuki_card.player_card_defenses.create!(position: position, range_value: 2, error_rank: "B") }

    row = registration_row(ibuki)

    expect(row["two_way_only_card_ids"]).to eq([])
    expect(row["normal_contract_hidden_cost_types"]).to eq([])
    expect(row["normal_contract_kinds"]).to eq(ibuki_card.id.to_s => "fielder")
  end

  it "川口 息吹は 2027 の日に通常の値で追加して保存でき、野手だけに数えて野手契約と出る" do
    ibuki = create(:player, name: "川口 息吹")
    ibuki_card = pitcher_card(ibuki)
    %w[OF P].each { |position| ibuki_card.player_card_defenses.create!(position: position, range_value: 2, error_rank: "B") }
    create(:cost_player, cost: cost, player: ibuki, normal_cost: 3)

    post "/api/v1/teams/#{team.id}/team_players",
         params: { cost_list_id: cost.id, target_date: rules27_day,
                   players: [ { player_id: ibuki.id, selected_cost_type: "normal_cost", excluded_from_team_total: false, player_card_id: ibuki_card.id } ] },
         as: :json

    expect(response).to have_http_status(:ok)
    expect(team.all_team_memberships.sole.send(:balance_roles)).to eq([ false, true ])
    get "/api/v1/teams/#{team.id}/team_players", params: { target_date: rules27_day }
    expect(response.parsed_body.sole).to include("normal_contract_kind" => "fielder", "contract_kind" => "fielder")
  end

  it "通常の値の行が 2027 に保存できないカード（投手と野手の 2 枚持ちなど）には呼び名を返さない" do
    both = create(:player)
    pitcher_card(both)
    fielder_card(both)

    expect(registration_row(both)["normal_contract_kinds"]).to eq({})
  end

  it "cost_list は、その日付の日程の行が通常契約を選べるかを返す" do
    expect(normal_contract(target_date: legacy_day)).to be(true)
    expect(normal_contract(target_date: rules27_day)).to be(false)
    expect(normal_contract).to be(false) # 省略はシーズンの現在日
  end

  it "シーズンの無いチームは通常契約を選べる（保存で契約を検査しないのと同じ）" do
    season.destroy!

    expect(normal_contract).to be(true)
  end

  it "2027 の日は二刀流で追加して保存でき、通常では保存できない" do
    save("normal_cost", rules27_day)
    expect(response).to have_http_status(:unprocessable_content)

    save("two_way_cost", rules27_day)
    expect(response).to have_http_status(:ok)
    expect(team.all_team_memberships.sole.selected_cost_type).to eq("two_way_cost")
  end

  it "残っている通常契約の所属は、そのまま送り直す保存が通り、契約は書き換わらない" do
    create(:team_membership, team: team, player: player, player_card: card, selected_cost_type: "normal_cost")

    save("normal_cost", rules27_day)

    expect(response).to have_http_status(:ok)
    expect(team.all_team_memberships.sole.selected_cost_type).to eq("normal_cost")
  end
end
