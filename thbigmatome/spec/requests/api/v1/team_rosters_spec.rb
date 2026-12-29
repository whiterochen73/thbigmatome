require "rails_helper"

RSpec.describe "Api::V1::TeamRosters", type: :request do
  let(:team) { create(:team) }
  let(:cost) { create(:cost, end_date: nil) }
  let(:season) { create(:season, team: team, current_date: Date.new(2026, 5, 15)) }

  # Helper: add a player to the team with cost setup
  def add_player_to_team(team:, cost:, squad: "second", cost_value: 5, cost_type: "normal_cost", excluded: false, player_trait: nil)
    player = player_trait ? create(:player, player_trait) : create(:player)
    membership = create(:team_membership,
      team: team,
      player: player,
      squad: squad,
      selected_cost_type: cost_type,
      excluded_from_team_total: excluded,
      first_since: (squad == "first" ? Date.new(2026, 4, 1) : nil)
    )
    create(:cost_player, cost: cost, player: player, normal_cost: cost_value)
    { player: player, membership: membership }
  end

  # ============================================================
  # GET /api/v1/teams/:team_id/roster
  # ============================================================

  describe "GET /api/v1/teams/:team_id/roster" do
    include_context "authenticated user"
    before { team.update!(user: user) }

    let!(:season_schedule) do
      create(:season_schedule, season: season, date: Date.new(2026, 4, 1), date_type: "game_day")
    end
    # 現在日 5/15（4/1 の結果の翌日〜次の試合日 5/15。現在日は日程の結果から導かれる）
    before { pin_current_date(season, Date.new(2026, 5, 15)) }

    context "when the team has a season and roster" do
      let!(:first_squad_result) do
        add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 5)
      end
      let!(:second_squad_result) do
        add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)
      end

      it "returns 200 with roster data" do
        get "/api/v1/teams/#{team.id}/roster", as: :json

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["season_id"]).to eq(season.id)
        expect(json["current_date"]).to eq("2026-05-15")
        expect(json["roster"]).to be_an(Array)
        expect(json["roster"].size).to eq(2)
      end

      it "includes first and second squad players" do
        get "/api/v1/teams/#{team.id}/roster", as: :json

        json = response.parsed_body
        squads = json["roster"].map { |r| r["squad"] }
        expect(squads).to include("first", "second")
      end

      it "includes player details in roster entries" do
        get "/api/v1/teams/#{team.id}/roster", as: :json

        json = response.parsed_body
        entry = json["roster"].find { |r| r["team_membership_id"] == first_squad_result[:membership].id }
        expect(entry).to include(
          "player_id" => first_squad_result[:player].id,
          "player_name" => first_squad_result[:player].short_name,
          "squad" => "first",
          "cost" => 5
        )
      end

      it "includes absence info (is_absent=false when no absence)" do
        get "/api/v1/teams/#{team.id}/roster", as: :json

        json = response.parsed_body
        entry = json["roster"].first
        expect(entry["is_absent"]).to be false
        expect(entry["absence_info"]).to be_nil
      end

      it "prefers variant cost for the selected player_card_id over base cost" do
        player = create(:player)
        card = create(:player_card, player: player)
        membership = create(
          :team_membership,
          team: team,
          player: player,
          player_card: card,
          squad: "first",
          selected_cost_type: "normal_cost",
        )
        create(:cost_player, cost: cost, player: player, player_card_id: nil, normal_cost: 2)
        create(:cost_player, cost: cost, player: player, player_card_id: card.id, normal_cost: 20)

        get "/api/v1/teams/#{team.id}/roster", as: :json

        json = response.parsed_body
        entry = json["roster"].find { |r| r["team_membership_id"] == membership.id }
        expect(entry["cost"]).to eq(20)
      end

      it "falls back to base fielder cost when a hachinai variant row exists but is blank" do
        hachinai_card_set = create(:card_set, set_type: "hachinai61", series: "hachinai", name: "ハチナイ6.1")
        pm_card_set = create(:card_set, set_type: "pm2026", series: "original", name: "PM2026")
        player = create(:player, number: "34", series: "hachinai")
        create(:player_card, player: player, card_set: hachinai_card_set, card_type: "batter", is_pitcher: false)
        variant_card = create(:player_card, player: player, card_set: pm_card_set, card_type: "batter", is_pitcher: false)
        variant_card.player_card_defenses.create!(position: "1B", range_value: 5, error_rank: "C")
        membership = create(
          :team_membership,
          team: team,
          player: player,
          player_card: variant_card,
          squad: "first",
          selected_cost_type: "fielder_only_cost",
        )
        create(:cost_player, cost: cost, player: player, player_card_id: nil, fielder_only_cost: 4, pitcher_only_cost: 1, two_way_cost: 5)
        create(:cost_player, cost: cost, player: player, player_card_id: variant_card.id, normal_cost: nil)

        get "/api/v1/teams/#{team.id}/roster", as: :json

        expect(response).to have_http_status(:ok)
        entry = response.parsed_body["roster"].find { |r| r["team_membership_id"] == membership.id }
        expect(entry["cost"]).to eq(4)
      end
    end

    context "when a player has an active absence" do
      let!(:player_result) do
        add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 5)
      end
      let!(:absence) do
        create(:player_absence, :injury,
          team_membership: player_result[:membership],
          season: season,
          start_date: Date.new(2026, 5, 10),
          duration: 10,
          duration_unit: "days",
          reason: "Test injury"
        )
      end

      it "includes absence information" do
        get "/api/v1/teams/#{team.id}/roster", as: :json

        json = response.parsed_body
        entry = json["roster"].find { |r| r["team_membership_id"] == player_result[:membership].id }
        expect(entry["is_absent"]).to be true
        expect(entry["absence_info"]["absence_type"]).to eq("injury")
        expect(entry["absence_info"]["reason"]).to eq("Test injury")
        expect(entry["absence_info"]["effective_end_date"]).to eq("2026-05-20")
      end
    end

    context "when a player was injured during a game (phase: in_game, AMB-25)" do
      let!(:player_result) do
        add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 5)
      end
      let!(:absence) do
        create(:player_absence, :injury,
          team_membership: player_result[:membership],
          season: season,
          start_date: Date.new(2026, 5, 10),
          duration: 3,
          duration_unit: "days",
          phase: "in_game"
        )
      end

      def absence_entry(target_date)
        get "/api/v1/teams/#{team.id}/roster", params: { target_date: target_date }
        response.parsed_body["roster"].find { |r| r["team_membership_id"] == player_result[:membership].id }
      end

      it "is not absent on the game day itself (he played), absent from the next day, and back on D+N+1" do
        expect(absence_entry("2026-05-09")["is_absent"]).to be false
        expect(absence_entry("2026-05-10")["is_absent"]).to be false
        expect(absence_entry("2026-05-11")["is_absent"]).to be true
        expect(absence_entry("2026-05-13")["is_absent"]).to be true
        expect(absence_entry("2026-05-14")["is_absent"]).to be false
      end

      it "reports phase, start/end dates and remaining days that follow the phase" do
        info = absence_entry("2026-05-11")["absence_info"]
        expect(info).to include(
          "phase" => "in_game",
          "effective_start_date" => "2026-05-11",
          "effective_end_date" => "2026-05-14",
          "remaining_days" => 3
        )
        expect(absence_entry("2026-05-13")["absence_info"]["remaining_days"]).to eq(1)
      end

      it "leaves a pre_game absence exactly as before (absent on D, back on D+N)" do
        absence.update!(phase: "pre_game")

        expect(absence_entry("2026-05-10")["is_absent"]).to be true
        info = absence_entry("2026-05-10")["absence_info"]
        expect(info).to include("phase" => "pre_game", "effective_end_date" => "2026-05-13", "remaining_days" => 3)
        expect(absence_entry("2026-05-12")["is_absent"]).to be true
        expect(absence_entry("2026-05-13")["is_absent"]).to be false
      end
    end

    context "pitcher fields (is_starter_pitcher / is_relief_only)" do
      it "returns is_starter_pitcher=true when pitcher has player_card with starter_stamina >= 4" do
        player = create(:player, :pitcher)
        pc = create(:player_card, player: player, is_pitcher: true, starter_stamina: 5, is_relief_only: false)
        create(:team_membership, team: team, player: player, player_card: pc, squad: "first", selected_cost_type: "normal_cost", first_since: Date.new(2026, 4, 1))
        create(:cost_player, cost: cost, player: player, normal_cost: 5)

        get "/api/v1/teams/#{team.id}/roster", as: :json

        json = response.parsed_body
        entry = json["roster"].find { |r| r["player_id"] == player.id }
        expect(entry["is_starter_pitcher"]).to be true
        expect(entry["is_relief_only"]).to be false
      end

      it "returns is_starter_pitcher=false when pitcher has no player_card" do
        player = create(:player, :pitcher)
        create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.new(2026, 4, 1))
        create(:cost_player, cost: cost, player: player, normal_cost: 5)
        # no player_card created → player_cards.first == nil

        get "/api/v1/teams/#{team.id}/roster", as: :json

        json = response.parsed_body
        entry = json["roster"].find { |r| r["player_id"] == player.id }
        expect(entry["is_starter_pitcher"]).to be false
      end

      it "returns is_relief_only=true when player_card.is_relief_only is true" do
        player = create(:player, :pitcher)
        pc = create(:player_card, player: player, is_pitcher: true, is_relief_only: true, starter_stamina: nil)
        create(:team_membership, team: team, player: player, player_card: pc, squad: "first", selected_cost_type: "normal_cost", first_since: Date.new(2026, 4, 1))
        create(:cost_player, cost: cost, player: player, normal_cost: 5)

        get "/api/v1/teams/#{team.id}/roster", as: :json

        json = response.parsed_body
        entry = json["roster"].find { |r| r["player_id"] == player.id }
        expect(entry["is_relief_only"]).to be true
        expect(entry["is_starter_pitcher"]).to be false
      end

      it "returns is_starter_pitcher=false and is_relief_only=false for non-pitcher" do
        player = create(:player, :fielder)
        create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.new(2026, 4, 1))
        create(:cost_player, cost: cost, player: player, normal_cost: 5)

        get "/api/v1/teams/#{team.id}/roster", as: :json

        json = response.parsed_body
        entry = json["roster"].find { |r| r["player_id"] == player.id }
        expect(entry["is_starter_pitcher"]).to be false
        expect(entry["is_relief_only"]).to be false
      end
    end

    # Test Basis: context/thbig-dugout-2027-prep-design.md Y27-INV13（Y27-E09・§8.1 team_rosters#show の field_role / field_cost）
    context "field_role / field_cost (Y27-INV13)" do
      def field_entry(player)
        get "/api/v1/teams/#{team.id}/roster", as: :json
        response.parsed_body["roster"].find { |r| r["player_id"] == player.id }
      end

      def card_at(player, position, **attrs)
        pc = create(:player_card, player: player, **attrs)
        pc.player_card_defenses.create!(position: position, range_value: 3, error_rank: "A")
        pc
      end

      def add_first(player, card: nil, cost_type: "normal_cost")
        create(:team_membership, team: team, player: player, player_card: card, squad: "first",
               selected_cost_type: cost_type, first_since: Date.new(2026, 4, 1))
      end

      it "fielder_only_cost が引ければ fielder でその値（二刀流。契約は二刀流コスト）" do
        player = create(:player, :pitcher)
        pc = card_at(player, "P", is_pitcher: true)
        add_first(player, card: pc, cost_type: "two_way_cost")
        create(:cost_player, cost: cost, player: player, pitcher_only_cost: 6, fielder_only_cost: 4, two_way_cost: 8, normal_cost: 9)

        entry = field_entry(player)
        expect(entry["field_role"]).to eq("fielder")
        expect(entry["field_cost"]).to eq(4)
      end

      it "fielder_only_cost が引けず主な位置が投手なら pitcher で field_cost は null（normal_cost があっても使わない）" do
        player = create(:player, :pitcher)
        pc = card_at(player, "P", is_pitcher: true)
        add_first(player, card: pc, cost_type: "pitcher_only_cost")
        create(:cost_player, cost: cost, player: player, pitcher_only_cost: 6, normal_cost: 9)

        entry = field_entry(player)
        expect(entry["field_role"]).to eq("pitcher")
        expect(entry["field_cost"]).to be_nil
      end

      it "fielder_only_cost が引けず野手カードなら fielder で normal_cost" do
        player = create(:player, :fielder)
        pc = card_at(player, "SS")
        add_first(player, card: pc)
        create(:cost_player, cost: cost, player: player, normal_cost: 7)

        entry = field_entry(player)
        expect(entry["field_role"]).to eq("fielder")
        expect(entry["field_cost"]).to eq(7)
      end

      it "カードが無ければ fielder で normal_cost、引けなければ null" do
        with_cost = create(:player, :fielder)
        add_first(with_cost)
        create(:cost_player, cost: cost, player: with_cost, normal_cost: 3)
        without_cost = create(:player, :fielder)
        add_first(without_cost)

        entry = field_entry(with_cost)
        expect(entry["field_role"]).to eq("fielder")
        expect(entry["field_cost"]).to eq(3)

        entry = field_entry(without_cost)
        expect(entry["field_role"]).to eq("fielder")
        expect(entry["field_cost"]).to be_nil
      end

      it "カード別の行があればそのカードの fielder_only_cost を使う" do
        player = create(:player, :fielder)
        pc = card_at(player, "CF")
        add_first(player, card: pc)
        create(:cost_player, cost: cost, player: player, player_card_id: nil, fielder_only_cost: 2)
        create(:cost_player, cost: cost, player: player, player_card_id: pc.id, fielder_only_cost: 5)

        expect(field_entry(player)["field_cost"]).to eq(5)
      end

      it "カード別の行が normal だけなら、選手の行の fielder_only_cost を使わずカード別の normal_cost（cmd_3103）" do
        player = create(:player, :fielder)
        pc = card_at(player, "CF")
        add_first(player, card: pc)
        create(:cost_player, cost: cost, player: player, player_card_id: nil, normal_cost: nil, fielder_only_cost: 7)
        create(:cost_player, cost: cost, player: player, player_card_id: pc.id, normal_cost: 6)

        entry = field_entry(player)
        expect([ entry["field_role"], entry["field_cost"], entry["cost"] ]).to eq([ "fielder", 6, 6 ])
      end

      it "契約（selected_cost_type）を変えても field_role・field_cost は変わらず、cost だけが変わる" do
        player = create(:player, :pitcher)
        pc = card_at(player, "P", is_pitcher: true)
        tm = add_first(player, card: pc, cost_type: "pitcher_only_cost")
        create(:cost_player, cost: cost, player: player, pitcher_only_cost: 6, fielder_only_cost: 4, relief_only_cost: 5, normal_cost: 9)

        results = %w[pitcher_only_cost relief_only_cost fielder_only_cost normal_cost].map do |type|
          tm.update!(selected_cost_type: type)
          entry = field_entry(player)
          [ entry["cost"], entry["field_role"], entry["field_cost"] ]
        end

        expect(results.map(&:first)).to eq([ 6, 5, 4, 9 ])
        expect(results.map { |r| r[1..] }.uniq).to eq([ [ "fielder", 4 ] ])
      end
    end

    # Test Basis: context/thbig-dugout-2027-prep-design.md Y27-INV10・INV11・Y27-E09（opener_surcharge）・Y27-INV13（field_cost に +1 を入れない）
    context "opener_surcharge (Y27-S4)" do
      let(:opener_date) { Date.new(2026, 5, 10) }
      let!(:pitcher) { create(:player, :pitcher) }
      let!(:membership) do
        create(:team_membership, team: team, player: pitcher, squad: "first", selected_cost_type: "relief_only_cost", first_since: Date.new(2026, 4, 1))
      end

      before { create(:cost_player, cost: cost, player: pitcher, relief_only_cost: 5, normal_cost: 8, fielder_only_cost: 3) }

      def opener!(rules_year: 2027, role: "opener")
        row = create(:season_schedule, season: season, date: opener_date, rules_year: rules_year)
        create(:pitcher_game_state, pitcher: pitcher, team: team, role: role, is_opener: role == "opener", season_schedule: row)
      end

      def row_at(date, phase)
        get "/api/v1/teams/#{team.id}/roster?target_date=#{date}&phase=#{phase}", as: :json
        response.parsed_body.fetch("roster").find { |r| r["player_id"] == pitcher.id }
      end

      it "2027 の opener 登板の試合中以降は cost に +1 が入り opener_surcharge が 1、試合前は 5 と 0" do
        opener!
        expect(row_at(opener_date, "pre_game").slice("cost", "opener_surcharge")).to eq({ "cost" => 5, "opener_surcharge" => 0 })
        expect(row_at(opener_date, "in_game").slice("cost", "opener_surcharge")).to eq({ "cost" => 6, "opener_surcharge" => 1 })
        expect(row_at(opener_date + 1, "pre_game").slice("cost", "opener_surcharge")).to eq({ "cost" => 6, "opener_surcharge" => 1 })
      end

      it "field_cost には +1 を入れない" do
        opener!
        expect(row_at(opener_date + 1, "pre_game")["field_cost"]).to eq(3)
      end

      it "通常契約の投手には付かない（cost は表の値のまま）" do
        opener!
        membership.update!(selected_cost_type: "normal_cost")
        expect(row_at(opener_date + 1, "pre_game").slice("cost", "opener_surcharge")).to eq({ "cost" => 8, "opener_surcharge" => 0 })
      end

      it "2026（rules_year が null）の opener 登板・opener でない登板では付かない" do
        opener!(rules_year: nil)
        expect(row_at(opener_date + 1, "pre_game").slice("cost", "opener_surcharge")).to eq({ "cost" => 5, "opener_surcharge" => 0 })
      end

      it "reliever 登板（2027）では付かない" do
        opener!(role: "reliever")
        expect(row_at(opener_date + 1, "pre_game").slice("cost", "opener_surcharge")).to eq({ "cost" => 5, "opener_surcharge" => 0 })
      end
    end

    context "when validating first squad cost with variant cost players" do
      let(:target_date) { Date.new(2026, 5, 15) }

      before do
        season.update!(current_date: target_date)
      end

      it "uses the selected player_card variant cost for first squad limit checks" do
        players = []
        24.times do
          result = add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4)
          create(
            :season_roster,
            season: season,
            team_membership: result[:membership],
            squad: "first",
            registered_on: target_date,
          )
          players << result
        end

        variant_player = create(:player)
        variant_card = create(:player_card, player: variant_player)
        variant_membership = create(
          :team_membership,
          team: team,
          player: variant_player,
          player_card: variant_card,
          squad: "first",
          selected_cost_type: "normal_cost",
        )
        create(
          :season_roster,
          season: season,
          team_membership: variant_membership,
          squad: "first",
          registered_on: target_date,
        )
        create(:cost_player, cost: cost, player: variant_player, player_card_id: nil, normal_cost: 2)
        create(:cost_player, cost: cost, player: variant_player, player_card_id: variant_card.id, normal_cost: 20)

        roster_updates = team.team_memberships.map { |tm| { team_membership_id: tm.id, squad: "first" } }

        post "/api/v1/teams/#{team.id}/roster",
          params: { roster_updates: roster_updates, target_date: target_date.to_s },
          as: :json

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["error"]).to include("合計コストが上限")
      end
    end

    context "previous_game_date field" do
      it "returns the most recent schedule date before current_date" do
        # season_schedule at 2026-04-01 already exists from outer let!
        create(:season_schedule, season: season, date: Date.new(2026, 5, 12), date_type: "game_day", score: 2, opponent_score: 1)
        create(:season_schedule, season: season, date: Date.new(2026, 5, 20), date_type: "game_day")

        get "/api/v1/teams/#{team.id}/roster", as: :json

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["previous_game_date"]).to eq("2026-05-12")
      end

      it "returns previous_game_date when only older schedules exist" do
        # season_schedule at 2026-04-01 from outer let! is the only one before current_date

        get "/api/v1/teams/#{team.id}/roster", as: :json

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["previous_game_date"]).to eq("2026-04-01")
      end

      it "returns nil when no schedules exist before current_date" do
        # 現在日（次の試合日）より前に日程が無いシーズンにする
        season.season_schedules.destroy_all
        create(:season_schedule, season: season, date: Date.new(2026, 5, 20), date_type: "game_day")

        get "/api/v1/teams/#{team.id}/roster", as: :json

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["previous_game_date"]).to be_nil
      end
    end

    context "when team does not exist" do
      it "returns 404" do
        get "/api/v1/teams/999999/roster", as: :json

        expect(response).to have_http_status(:not_found)
      end
    end

    context "when team has no season" do
      let(:team_no_season) { create(:team, user: user) }

      it "returns 404" do
        get "/api/v1/teams/#{team_no_season.id}/roster", as: :json

        expect(response).to have_http_status(:not_found)
        json = response.parsed_body
        expect(json["error"]).to include("Season")
      end
    end
  end

  describe "GET /api/v1/teams/:team_id/roster (unauthenticated)" do
    let!(:season_schedule) do
      create(:season_schedule, season: season, date: Date.new(2026, 4, 1), date_type: "game_day")
    end

    it "returns 401 when not authenticated" do
      get "/api/v1/teams/#{team.id}/roster", as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  # ============================================================
  # POST /api/v1/teams/:team_id/roster
  # ============================================================

  describe "POST /api/v1/teams/:team_id/roster" do
    include_context "authenticated user"
    before { team.update!(user: user) }

    let(:target_date) { Date.new(2026, 5, 15) }

    # Season schedule setup: start on Apr 1, game day on target_date
    let!(:season_start_schedule) do
      create(:season_schedule, season: season, date: Date.new(2026, 4, 1), date_type: "game_day")
    end

    def post_roster_update(team_id, roster_updates, date: target_date)
      post "/api/v1/teams/#{team_id}/roster",
        params: {
          roster_updates: roster_updates,
          target_date: date.to_s
        },
        as: :json
    end

    # ============================================================
    # Promotion (second -> first)
    # ============================================================

    context "promotion (second -> first)" do
      it "successfully promotes a player" do
        # Setup: 25 players already in first squad (minimum), 1 player in second
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["message"]).to include("successfully")
        expect(result[:membership].reload.squad).to eq("first")
      end

      it "creates a SeasonRoster entry on promotion" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        expect {
          post_roster_update(team.id, [
            { team_membership_id: result[:membership].id, squad: "first" }
          ])
        }.to change(SeasonRoster, :count).by(1)

        roster_entry = SeasonRoster.last
        expect(roster_entry.squad).to eq("first")
        expect(roster_entry.team_membership).to eq(result[:membership])
        expect(roster_entry.registered_on).to eq(target_date)
      end

      it "rejects promotion when player is on cooldown" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        # Create a promotion record (past) then a demotion record (5 days ago)
        # Cooldown = 10 days from demotion, so still on cooldown
        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "first",
          registered_on: Date.new(2026, 5, 1)
        )
        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "second",
          registered_on: Date.new(2026, 5, 10)
        )

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:unprocessable_content)
        json = response.parsed_body
        expect(json["error"]).to include("cooldown")
        expect(result[:membership].reload.squad).to eq("second")
      end

      # Test Basis: context/thbig-dugout-same-day-exemption-design.md SDE-01 / 裁定台帳 AMB-65
      it "rejects promotion on cooldown even when promoted and demoted on the same day" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        # Same-day promotion and demotion: both on May 10
        promotion = create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "first",
          registered_on: Date.new(2026, 5, 10)
        )
        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "second",
          registered_on: Date.new(2026, 5, 10),
          created_at: promotion.created_at + 1.hour
        )

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["error"]).to include("cooldown")
        expect(result[:membership].reload.squad).to eq("second")
      end

      it "rejects duplicate team_membership_id entries in one roster update" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" },
          { team_membership_id: result[:membership].id, squad: "second" }
        ])

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["error"]).to include("Duplicate team_membership_id")
      end

      it "does not create roster history when duplicate team_membership_id entries are rejected" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        expect {
          post_roster_update(team.id, [
            { team_membership_id: result[:membership].id, squad: "first" },
            { team_membership_id: result[:membership].id, squad: "second" }
          ])
        }.not_to change { result[:membership].season_rosters.count }

        expect(result[:membership].reload.squad).to eq("second")
      end

      it "does not allow duplicate updates to create a same-day cooldown bypass" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "first",
          registered_on: Date.new(2026, 5, 1)
        )
        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "second",
          registered_on: Date.new(2026, 5, 10)
        )

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" },
          { team_membership_id: result[:membership].id, squad: "second" }
        ], date: Date.new(2026, 5, 15))

        expect(response).to have_http_status(:unprocessable_content)

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ], date: Date.new(2026, 5, 16))

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["error"]).to include("cooldown")
        expect(result[:membership].reload.squad).to eq("second")
      end

      it "rejects promotion for reconditioning player" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        create(:player_absence, :reconditioning,
          team_membership: result[:membership],
          season: season,
          start_date: Date.new(2026, 5, 10),
          duration: 30,
          duration_unit: "days"
        )

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:unprocessable_content)
        json = response.parsed_body
        expect(json["error"]).to include("再調整中")
        expect(result[:membership].reload.squad).to eq("second")
      end

      it "returns warnings when promoting an injured player" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        create(:player_absence, :injury,
          team_membership: result[:membership],
          season: season,
          start_date: Date.new(2026, 5, 10),
          duration: 30,
          duration_unit: "days"
        )

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["warnings"]).to be_an(Array)
        expect(json["warnings"].size).to eq(1)
        expect(json["warnings"].first["type"]).to eq("player_absent")
        expect(result[:membership].reload.squad).to eq("first")
      end

      it "rejects promotion when 1st squad cost limit is exceeded" do
        # 25 players in first squad, each with cost 4 = total 100
        # cost limit for 26 players = 117
        # promoting a player with cost 18 would make total 118 > 117
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 18)

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:unprocessable_content)
        json = response.parsed_body
        expect(json["error"]).to include("コスト")
      end

      it "allows promotion at exact cost limit boundary" do
        # 25 players in first squad, each cost 4 = 100
        # cost limit for 26 players = 117
        # promoting a player with cost 17 = total 117 = exactly at limit
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 17)

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:ok)
      end

      it "allows promotion when the 4th outside-world player is a hachinai two-way player with only batter cards" do
        22.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }

        hachinai_card_set = create(:card_set, set_type: "hachinai61", series: "hachinai", name: "ハチナイ6.1")
        3.times do |idx|
          outside_player = create(:player, number: (60 + idx).to_s, series: "hachinai")
          outside_card = create(:player_card, player: outside_player, card_set: hachinai_card_set, card_type: "batter", is_pitcher: false)
          outside_card.player_card_defenses.create!(position: "1B", range_value: 5, error_rank: "C")
          create(:team_membership, team: team, player: outside_player, player_card: outside_card, squad: "first", selected_cost_type: "fielder_only_cost", first_since: Date.new(2026, 4, 1))
          create(:cost_player, cost: cost, player: outside_player, fielder_only_cost: 4, pitcher_only_cost: 1, two_way_cost: 5)
        end

        target_player = create(:player, number: "34", series: "hachinai")
        target_card = create(:player_card, player: target_player, card_set: hachinai_card_set, card_type: "batter", is_pitcher: false)
        target_card.player_card_defenses.create!(position: "C", range_value: 5, error_rank: "C")
        target_membership = create(
          :team_membership,
          team: team,
          player: target_player,
          player_card: target_card,
          squad: "second",
          selected_cost_type: "two_way_cost",
        )
        create(:cost_player, cost: cost, player: target_player, fielder_only_cost: 6, pitcher_only_cost: 1, two_way_cost: 7)

        post_roster_update(team.id, [
          { team_membership_id: target_membership.id, squad: "first" }
        ])

        expect(response).to have_http_status(:ok)
        expect(target_membership.reload.squad).to eq("first")
      end

      # outside world limit test removed: player_player_types table dropped (cmd_511 Phase 2b)
    end

    context "past target_date edits" do
      it "uses date-as-of squad state when saving a past target_date" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "second",
          registered_on: Date.new(2026, 5, 1)
        )
        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "first",
          registered_on: Date.new(2026, 5, 10)
        )

        expect {
          post_roster_update(team.id, [
            { team_membership_id: result[:membership].id, squad: "first" }
          ], date: Date.new(2026, 5, 5))
        }.to change { result[:membership].season_rosters.count }.by(1)

        expect(response).to have_http_status(:ok)
        expect(result[:membership].season_rosters.order(:created_at).last.registered_on).to eq(Date.new(2026, 5, 5))
      end

      it "returns the saved target_date roster from the same date-as-of source" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "second",
          registered_on: Date.new(2026, 5, 1)
        )
        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "first",
          registered_on: Date.new(2026, 5, 10)
        )

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ], date: Date.new(2026, 5, 5))

        get "/api/v1/teams/#{team.id}/roster?target_date=2026-05-05", as: :json

        expect(response).to have_http_status(:ok)
        response_body = JSON.parse(response.body)
        expect(response_body).to include("roster")
        roster_entry = response_body["roster"].find { |entry| entry["team_membership_id"] == result[:membership].id }
        expect(roster_entry["squad"]).to eq("first")
      end
    end

    # ============================================================
    # Demotion (first -> second)
    # ============================================================

    context "demotion (first -> second)" do
      it "successfully demotes a player" do
        # 26 players in first squad (above minimum), demote 1
        26.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        target_membership = team.team_memberships.where(squad: "first").first

        post_roster_update(team.id, [
          { team_membership_id: target_membership.id, squad: "second" }
        ])

        expect(response).to have_http_status(:ok)
        expect(target_membership.reload.squad).to eq("second")
      end

      it "creates a SeasonRoster entry on demotion" do
        26.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        target_membership = team.team_memberships.where(squad: "first").first

        expect {
          post_roster_update(team.id, [
            { team_membership_id: target_membership.id, squad: "second" }
          ])
        }.to change(SeasonRoster, :count).by(1)

        roster_entry = SeasonRoster.last
        expect(roster_entry.squad).to eq("second")
        expect(roster_entry.team_membership).to eq(target_membership)
      end
    end
  end

  describe "POST /api/v1/teams/:team_id/roster (unauthenticated)" do
    let(:target_date) { Date.new(2026, 5, 15) }

    it "returns 401 when not authenticated" do
      post "/api/v1/teams/#{team.id}/roster",
        params: {
          roster_updates: [],
          target_date: target_date.to_s
        },
        as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "POST /api/v1/teams/:team_id/roster (non-existent team)" do
    include_context "authenticated user"

    it "returns 404 for non-existent team" do
      post "/api/v1/teams/999999/roster",
        params: {
          roster_updates: [],
          target_date: "2026-05-15"
        },
        as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST /api/v1/teams/:team_id/roster (no season)" do
    include_context "authenticated user"

    let(:team_no_season) { create(:team, user: user) }

    it "returns 400 when team has no season" do
      post "/api/v1/teams/#{team_no_season.id}/roster",
        params: {
          roster_updates: [],
          target_date: "2026-05-15"
        },
        as: :json

      expect(response).to have_http_status(:bad_request)
      json = response.parsed_body
      expect(json["error"]).to include("Season")
    end
  end

  # ============================================================
  # POST /api/v1/teams/:team_id/roster (commissioner mode)
  # ============================================================

  describe "POST /api/v1/teams/:team_id/roster (commissioner override)" do
    include_context "authenticated commissioner"

    let(:target_date) { Date.new(2026, 5, 15) }

    let!(:season_start_schedule) do
      create(:season_schedule, season: season, date: Date.new(2026, 4, 1), date_type: "game_day")
    end
    let!(:game_day_schedule) do
      create(:season_schedule, season: season, date: target_date, date_type: "game_day")
    end

    before { team.update!(user: user) }

    def post_roster_update(team_id, roster_updates, date: target_date)
      post "/api/v1/teams/#{team_id}/roster",
        params: {
          roster_updates: roster_updates,
          target_date: date.to_s
        },
        as: :json
    end

    context "commissioner が1軍コスト超過でもrosterを更新できる" do
      it "returns 200 with commissioner_override warning" do
        # 25 players in first squad, each cost 4 = 100; limit for 26 = 117
        # promoting player with cost 18 → total 118 > 117
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 18)

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["warnings"]).to be_an(Array)
        expect(json["warnings"].any? { |w| w["type"] == "commissioner_override" }).to be true
        expect(result[:membership].reload.squad).to eq("first")
      end
    end

    context "commissioner が外の世界枠超過でもrosterを更新できる" do
      it "returns 200 with commissioner_override warning when outside world limit exceeded" do
        # normal team: native series = ["touhou"], 外の世界枠上限 = 4
        # 4 outside-world players already in first squad (exactly at limit)
        # Promoting a 5th outside-world player would exceed the limit
        21.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 3) }
        4.times do
          p = create(:player, series: "original")
          tm = create(:team_membership, team: team, player: p, squad: "first", selected_cost_type: "normal_cost", first_since: Date.new(2026, 4, 1))
          create(:cost_player, cost: cost, player: p, normal_cost: 3)
        end
        # 5th outside-world player in second squad → promote
        outside_player = create(:player, series: "original")
        outside_membership = create(:team_membership, team: team, player: outside_player, squad: "second", selected_cost_type: "normal_cost")
        create(:cost_player, cost: cost, player: outside_player, normal_cost: 3)

        post_roster_update(team.id, [
          { team_membership_id: outside_membership.id, squad: "first" }
        ])

        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["warnings"].any? { |w| w["type"] == "commissioner_override" }).to be true
      end
    end

    context "非commissionerは1軍コスト超過で422が返る" do
      include_context "authenticated user"
      before { team.update!(user: user) }

      it "returns 422 when cost limit exceeded" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 18)

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:unprocessable_content)
        json = response.parsed_body
        expect(json["error"]).to include("コスト")
      end
    end

    # Test Basis: Operator 2026-12-25「コミッショナーは現状を記録するので、警告と確認はするが制限はしない形にする。」
    context "commissioner の cooldown 中の昇格は確認が要る" do
      it "returns 422 without confirmation" do
        25.times { add_player_to_team(team: team, cost: cost, squad: "first", cost_value: 4) }
        result = add_player_to_team(team: team, cost: cost, squad: "second", cost_value: 3)

        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "first",
          registered_on: Date.new(2026, 5, 1)
        )
        create(:season_roster,
          season: season,
          team_membership: result[:membership],
          squad: "second",
          registered_on: Date.new(2026, 5, 10)
        )

        post_roster_update(team.id, [
          { team_membership_id: result[:membership].id, squad: "first" }
        ])

        expect(response).to have_http_status(:unprocessable_content)
        json = response.parsed_body
        expect(json["error"]).to include("cooldown")
      end
    end
  end
end
