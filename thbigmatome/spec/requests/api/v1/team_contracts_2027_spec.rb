require "rails_helper"

# Test Basis: context/thbig-dugout-2027-contract-switch-design.md §6.2（選べる契約の時点化）・§6.4（呼び名）・§6.4.1（印）・
# Operator の決定 2026-12-11（ハチナイの二刀流選手は今のまま・千亦は自動で二刀流・1 種類のカードは呼び名だけ）
RSpec.describe "2027 の契約（チーム編成・1 軍の表の API）", type: :request do
  include_context "authenticated user"

  let(:team) { create(:team, user: user) }
  let!(:season) { build_season_with_boundary(team) }
  let!(:cost) { create(:cost, end_date: nil) }
  let(:legacy_day) { (ContractSwitchHelper::BOUNDARY - 1).to_s }
  let(:rules27_day) { ContractSwitchHelper::BOUNDARY.to_s }

  # 通常の値の行の呼び名は主な位置で決まる（cmd_3109）。投手カードには投手の守備位置を持たせる
  def pitcher_card(...)
    super.tap { |card| card.player_card_defenses.create!(position: "P", range_value: 2, error_rank: "B") }
  end

  def add(player, card, cost_type: "normal_cost")
    create(:cost_player, cost: cost, player: player, normal_cost: 5, two_way_cost: 8)
    create(:team_membership, team: team, player: player, player_card: card, selected_cost_type: cost_type)
  end

  def players_on(date)
    get "/api/v1/teams/#{team.id}/team_players", params: { target_date: date, cost_list_id: cost.id }
    expect(response).to have_http_status(:ok)
    response.parsed_body.index_by { |p| p["id"] }
  end

  describe "GET team_players" do
    it "2 枚持ちは、legacy の日は通常を含み今の呼び名、2027 の日は通常を外して 2027 の呼び名で返す" do
      player, pitcher, = two_card_player
      add(player, pitcher)

      legacy = players_on(legacy_day).fetch(player.id)
      rules27 = players_on(rules27_day).fetch(player.id)

      expect(legacy["available_cost_types"]).to include("normal_cost")
      expect(legacy["contract_named_2027"]).to be(false)
      expect(rules27["available_cost_types"]).not_to include("normal_cost")
      expect(rules27["available_cost_types"]).to include("two_way_cost")
      expect(rules27["contract_named_2027"]).to be(true)
      expect(rules27["contract_kind"]).to eq("pitcher") # 切り替え前の通常契約は投手カードの投手契約の呼び名で残る（印は roster 側）
    end

    it "1 種類のカードの選手は 2027 の日も通常を選べ、通常契約の呼び名はカードで投手契約・野手契約になる" do
      pitcher = create(:player)
      fielder = create(:player)
      add(pitcher, pitcher_card(pitcher))
      add(fielder, fielder_card(fielder))
      legacy = players_on(legacy_day)
      rules27 = players_on(rules27_day)

      expect(rules27.fetch(pitcher.id)).to include("normal_contract_kind" => "pitcher", "contract_named_2027" => true)
      expect(rules27.fetch(fielder.id)).to include("normal_contract_kind" => "fielder")
      expect(rules27.fetch(fielder.id)["available_cost_types"]).to include("normal_cost")
      expect(legacy.fetch(pitcher.id)).to include("normal_contract_kind" => "normal", "contract_named_2027" => false)
    end

    it "ハチナイの二刀流選手は 2027 の日も今の呼び名・今の選べる契約" do
      hachinai = create(:player, number: "10")
      add(hachinai, pitcher_card(hachinai, set: hachinai_set), cost_type: "pitcher_only_cost")

      row = players_on(rules27_day).fetch(hachinai.id)
      expect(row["contract_named_2027"]).to be(false)
      expect(row["available_cost_types"]).to eq(players_on(legacy_day).fetch(hachinai.id)["available_cost_types"])
    end

    it "千亦は PM 以外のカードで登録していれば 2027 の日は二刀流のみ選べる" do
      chimata = create(:player, name: "天弓 千亦")
      add(chimata, fielder_card(chimata), cost_type: "two_way_cost")

      expect(players_on(rules27_day).fetch(chimata.id)["available_cost_types"]).to eq(%w[two_way_cost])
    end

    it "target_date を省くと、シーズンの現在日の時点のルールで返す" do
      player, pitcher, = two_card_player
      add(player, pitcher)

      get "/api/v1/teams/#{team.id}/team_players", params: { cost_list_id: cost.id }

      expect(response.parsed_body.first["available_cost_types"]).not_to include("normal_cost")
    end

    it "シーズンの無いチームは legacy のまま" do
      other = create(:team, user: user)
      player, pitcher, = two_card_player
      create(:cost_player, cost: cost, player: player, normal_cost: 5)
      create(:team_membership, team: other, player: player, player_card: pitcher)

      get "/api/v1/teams/#{other.id}/team_players", params: { cost_list_id: cost.id }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.first).to include("contract_named_2027" => false)
      expect(response.parsed_body.first["available_cost_types"]).to include("normal_cost")
    end
  end

  describe "GET roster" do
    def roster(date)
      get "/api/v1/teams/#{team.id}/roster", params: { target_date: date }
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    it "2027 の日の通常契約は呼び名の種類（contract_kind）を返し、legacy の日は normal" do
      pitcher = create(:player)
      add(pitcher, pitcher_card(pitcher))

      expect(roster(rules27_day)["roster"].first).to include("contract_kind" => "pitcher", "contract_named_2027" => true)
      expect(roster(legacy_day)["roster"].first).to include("contract_kind" => "normal", "contract_named_2027" => false)
    end

    it "選べない契約が残っていれば contract_warnings に出す（2027 の日だけ。保存は止めない）" do
      player, pitcher, = two_card_player
      add(player, pitcher)

      warnings = roster(rules27_day)["contract_warnings"]
      expect(warnings.map { |w| w["player_id"] }).to eq([ player.id ])
      expect(warnings.first["message"]).to include("通常契約を選べません")
      expect(roster(legacy_day)["contract_warnings"]).to eq([])
    end
  end
end
