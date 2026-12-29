require "rails_helper"

# Test Basis: cmd_3109（Operator「通常契約はなくなった」）。今のコストの版が 2027 の版の時、選手詳細・カード詳細のコスト欄の列名と
# 追加画面の選手一覧は契約の呼び名（投手契約・野手契約）にする。前の年の版の時とハチナイの二刀流の選手は今のまま
RSpec.describe "コスト欄の 2027 の呼び名の材料", type: :request do
  include_context "authenticated user"

  let!(:cost) { create(:cost, start_date: CostRulesYearStamp::DEFAULT_FROM, end_date: nil) }

  def fielder_who_pitches
    player = create(:player)
    card = pitcher_card(player)
    %w[OF P].each { |position| card.player_card_defenses.create!(position: position, range_value: 2, error_rank: "B") }
    create(:cost_player, cost: cost, player: player, normal_cost: 3)
    [ player, card ]
  end

  def kinds_of(path)
    get path
    expect(response).to have_http_status(:ok)
    response.parsed_body["normal_cost_contract_kinds"]
  end

  it "今の版が 2027 の版なら、選手詳細とカード詳細は通常の値の呼び名の種類を返す" do
    player, card = fielder_who_pitches

    expect(kinds_of("/api/v1/players/#{player.id}")).to eq(%w[fielder])
    expect(kinds_of("/api/v1/player_cards/#{card.id}")).to eq(%w[fielder])
  end

  it "今の版が前の年の版なら返さない" do
    cost.update!(start_date: CostRulesYearStamp::DEFAULT_FROM - 1)
    player, card = fielder_who_pitches

    expect(kinds_of("/api/v1/players/#{player.id}")).to eq([])
    expect(kinds_of("/api/v1/player_cards/#{card.id}")).to eq([])
  end

  it "ハチナイの二刀流の選手と、通常の値の行を 2027 に保存できない 2 枚持ちは返さない" do
    hachinai = create(:player, number: "10")
    pitcher_card(hachinai, set: hachinai_set)
    both, = two_card_player

    expect(kinds_of("/api/v1/players/#{hachinai.id}")).to eq([])
    expect(kinds_of("/api/v1/players/#{both.id}")).to eq([])
  end

  it "追加画面の選手一覧は、通常の値の行を 2027 に保存できないカードを返す" do
    both, pitcher, fielder = two_card_player
    single, = fielder_who_pitches

    get "/api/v1/team_registration_players"
    rows = response.parsed_body.index_by { |p| p["id"] }

    expect(rows.fetch(both.id)["normal_contract_unselectable_card_ids"]).to contain_exactly(pitcher.id, fielder.id)
    expect(rows.fetch(single.id)["normal_contract_unselectable_card_ids"]).to eq([])
  end

  # ここから cmd_3109（3109d）: 呼び名は現行セットの公式戦で使えるカードのうち、その行の値を使うカードから作る
  def get_json(path)
    get path
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  def with_positions(card, *positions)
    positions.each { |position| card.player_card_defenses.create!(position: position, range_value: 2, error_rank: "B") }
    card
  end

  def values_of(body)
    body["costs"].map { |row| row["normal_cost"] }
  end

  it "旧セットと公式戦で使えないカードは、選手単位の呼び名に入れない" do
    player, card = fielder_who_pitches
    old_set = create(:card_set, is_current: false)
    with_positions(pitcher_card(player, set: old_set), "P")
    with_positions(pitcher_card(player, set: pm_set, official_use_prohibited: true), "P")

    expect(get_json("/api/v1/players/#{player.id}")["normal_cost_contract_kinds"]).to eq(%w[fielder])
    expect(get_json("/api/v1/team_registration_players").find { |p| p["id"] == player.id }["normal_contract_kinds"]).to eq(card.id.to_s => "fielder")
  end

  it "旧セットと公式戦で使えないカード専用の行は、値を残して呼び名には入れない" do
    player, = fielder_who_pitches
    old_card = with_positions(pitcher_card(player, set: create(:card_set, is_current: false)), "P")
    create(:cost_player, cost: cost, player: player, player_card: old_card, normal_cost: 10)

    body = get_json("/api/v1/players/#{player.id}")

    expect(body["costs"].map { |r| [ r["player_card_id"], r["normal_cost"] ] }).to eq([ [ nil, 3 ], [ old_card.id, 10 ] ])
    expect(body["normal_cost_contract_kinds"]).to eq(%w[fielder])
  end

  it "年度版の値を使うカードが保存できなければ年度版の行の値を出さない。PM のカード専用の値の行は、そのカードの呼び名で出す" do
    player = create(:player, name: "天弓 千亦")
    with_positions(fielder_card(player), "SS")
    pm = with_positions(fielder_card(player, set: pm_set), "SS")
    create(:cost_player, cost: cost, player: player, normal_cost: 7)
    create(:cost_player, cost: cost, player: player, player_card: pm, normal_cost: 15)

    body = get_json("/api/v1/players/#{player.id}")

    expect(body["costs"].map { |r| [ r["player_card_id"], r["normal_cost"] ] }).to eq([ [ nil, nil ], [ pm.id, 15 ] ])
    expect(body["normal_cost_contract_kinds"]).to eq(%w[fielder])
    expect(body["normal_cost_column_hidden"]).to be(false)
  end

  it "通常の値で保存できるカードが無い 2 枚持ちは、2027 の版の行の値と列を出さない。前の年の版の値は残す" do
    both, = two_card_player
    create(:cost_player, cost: cost, player: both, normal_cost: 5)
    body = get_json("/api/v1/players/#{both.id}")
    expect([ values_of(body), body["normal_cost_column_hidden"] ]).to eq([ [ nil ], true ])

    old = create(:cost, start_date: CostRulesYearStamp::DEFAULT_FROM - 400, end_date: CostRulesYearStamp::DEFAULT_FROM - 1)
    create(:cost_player, cost: old, player: both, normal_cost: 4)
    body = get_json("/api/v1/players/#{both.id}")
    expect([ values_of(body), body["normal_cost_column_hidden"], body["normal_cost_contract_kinds"] ]).to eq([ [ nil, 4 ], false, [] ])
  end

  it "カード詳細はそのカードの呼び名。旧セットのカードは主な位置で呼び、保存できないカードは値と列を出さない" do
    player, = fielder_who_pitches
    old_card = with_positions(pitcher_card(player, set: create(:card_set, is_current: false)), "P")
    expect(get_json("/api/v1/player_cards/#{old_card.id}")["normal_cost_contract_kinds"]).to eq(%w[pitcher])

    both, pitcher, = two_card_player
    create(:cost_player, cost: cost, player: both, normal_cost: 5)
    body = get_json("/api/v1/player_cards/#{pitcher.id}")
    expect([ values_of(body), body["normal_cost_column_hidden"], body["normal_cost_contract_kinds"] ]).to eq([ [ nil ], true, [] ])
  end
end
