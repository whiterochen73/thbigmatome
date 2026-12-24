require "rails_helper"

RSpec.describe "Api::V1::Commissioner::Dashboard", type: :request do
  let(:password) { "password123" }
  let(:commissioner_user) { create(:user, :commissioner, password: password) }
  let(:player_user) { create(:user, password: password) }

  def login_as(user)
    post "/api/v1/auth/login", params: { name: user.name, password: password }, as: :json
  end

  describe "GET /api/v1/commissioner/dashboard/absences" do
    context "コミッショナーユーザーの場合" do
      before { login_as(commissioner_user) }

      it "200を返す" do
        get "/api/v1/commissioner/dashboard/absences"
        expect(response).to have_http_status(:ok)
      end

      it "全チームの横断離脱者一覧を返す" do
        team = create(:team, is_active: true)
        season = create(:season, team: team, current_date: Date.current)
        player = create(:player)
        tm = create(:team_membership, team: team, player: player)
        create(:player_absence, team_membership: tm, season: season,
               absence_type: :injury, start_date: Date.current - 2, duration: 10, duration_unit: "days")

        get "/api/v1/commissioner/dashboard/absences"
        json = JSON.parse(response.body)
        expect(json).to be_an(Array)
        expect(json.size).to be >= 1

        absence = json.find { |a| a["team_id"] == team.id }
        expect(absence).not_to be_nil
        expect(absence["team_name"]).to eq(team.name)
        expect(absence["player_name"]).to eq(player.name)
        expect(absence["absence_type"]).to eq("injury")
        expect(absence).to have_key("remaining_days")
        expect(absence).to have_key("season_current_date")
      end

      it "終了済みの離脱は含まない" do
        team = create(:team, is_active: true)
        season = create(:season, team: team, current_date: Date.current)
        player = create(:player)
        tm = create(:team_membership, team: team, player: player)
        # 3日前開始・2日間 → end_date = 1日前 → 終了済み
        create(:player_absence, team_membership: tm, season: season,
               absence_type: :injury, start_date: Date.current - 3, duration: 2, duration_unit: "days")

        get "/api/v1/commissioner/dashboard/absences"
        json = JSON.parse(response.body)
        ended = json.find { |a| a["team_id"] == team.id }
        expect(ended).to be_nil
      end

      context "試合前 / 試合中の区分（phase。AMB-25）" do
        let(:team) { create(:team, is_active: true) }
        let(:current) { Date.new(2026, 6, 10) }
        let(:season) { create(:season, team: team, current_date: current) }
        let(:tm) { create(:team_membership, team: team, player: create(:player)) }

        def entry
          get "/api/v1/commissioner/dashboard/absences"
          response.parsed_body.find { |a| a["team_id"] == team.id }
        end

        it "日数: 試合前は現在日から数え、残り日数は N。区分と離脱の最初の日が返る" do
          create(:player_absence, team_membership: tm, season: season, start_date: current, duration: 3, duration_unit: "days")

          expect(entry).to include("phase" => "pre_game", "effective_start_date" => "2026-06-10",
                                   "effective_end_date" => "2026-06-13", "remaining_days" => 3)
        end

        it "日数: 試合中は試合日（現在日）を数えず、現在日に見ても残り日数は N、復帰日は D+N+1" do
          create(:player_absence, team_membership: tm, season: season, start_date: current, duration: 3,
                                  duration_unit: "days", phase: "in_game")

          expect(entry).to include("phase" => "in_game", "effective_start_date" => "2026-06-11",
                                   "effective_end_date" => "2026-06-14", "remaining_days" => 3)
        end

        it "日数: 試合中の負傷は D+1 に見ると残り N、D+N に見ると残り 1" do
          create(:player_absence, team_membership: tm, season: season, start_date: current - 1, duration: 3,
                                  duration_unit: "days", phase: "in_game")
          expect(entry["remaining_days"]).to eq(3)

          season.update!(current_date: current + 2)
          expect(entry["remaining_days"]).to eq(1)
        end

        # ノーゲームになった試合は試合数に数えない（Operator 2026-11-01）。振り替えた試合（予備日を試合日にした日）は 1 試合として数える
        it "試合数: ノーゲームの日は残り試合に数えず、振り替えた試合は数える" do
          [ [ 10, "game_day", false ], [ 11, "game_day", true ], [ 12, "reserve_day", false ], [ 13, "game_day", false ] ].each do |day, type, no_game|
            create(:season_schedule, season: season, date: Date.new(2026, 6, day), date_type: type, no_game: no_game)
          end
          create(:player_absence, team_membership: tm, season: season, start_date: current, duration: 2, duration_unit: "games")
          # 6/10 と 6/13 の 2 試合（6/11 はノーゲーム、6/12 は予備日のまま）。ノーゲームの結果が入ったので現在日は 6/13 になり、残りは 6/13 の 1 試合
          expect(entry).to include("remaining_games" => 1, "effective_end_date" => "2026-06-14")

          # 振替: 予備日 6/12 を試合日にする。6/10 と 6/12 の 2 試合。現在日は次の試合日 6/12 で、残りは 6/12 の 1 試合
          SeasonSchedule.find_by!(season: season, date: Date.new(2026, 6, 12)).update!(date_type: "game_day")
          expect(entry).to include("remaining_games" => 1, "effective_end_date" => "2026-06-13")
        end

        it "試合数: 試合中は試合日の試合を残りに数えない（移動日をはさんでも次の試合日から）" do
          [ [ 10, "game_day" ], [ 11, "off_day" ], [ 12, "game_day" ], [ 13, "game_day" ] ].each do |day, type|
            create(:season_schedule, season: season, date: Date.new(2026, 6, day), date_type: type)
          end
          absence = create(:player_absence, team_membership: tm, season: season, start_date: current, duration: 2,
                                            duration_unit: "games", phase: "in_game")

          expect(entry).to include("remaining_games" => 2, "effective_end_date" => "2026-06-14")

          absence.update!(phase: "pre_game")
          expect(entry).to include("remaining_games" => 2, "effective_end_date" => "2026-06-13")
        end

        it "試合中・N=1: 復帰日（D+2）に見ると残り 0 日で、まだ一覧に残る（従来の試合前と同じ扱い）" do
          create(:player_absence, team_membership: tm, season: season, start_date: current - 2, duration: 1,
                                  duration_unit: "days", phase: "in_game")

          expect(entry).to include("effective_end_date" => "2026-06-10", "remaining_days" => 0)
        end
      end

      it "inactive チームは含まない" do
        team = create(:team, is_active: false)
        season = create(:season, team: team, current_date: Date.current)
        player = create(:player)
        tm = create(:team_membership, team: team, player: player)
        create(:player_absence, team_membership: tm, season: season,
               absence_type: :injury, start_date: Date.current, duration: 5, duration_unit: "days")

        get "/api/v1/commissioner/dashboard/absences"
        json = JSON.parse(response.body)
        inactive_absence = json.find { |a| a["team_id"] == team.id }
        expect(inactive_absence).to be_nil
      end
    end

    context "一般ユーザーの場合" do
      before { login_as(player_user) }

      it "403を返す" do
        get "/api/v1/commissioner/dashboard/absences"
        expect(response).to have_http_status(:forbidden)
      end
    end

    context "未認証の場合" do
      it "401を返す" do
        get "/api/v1/commissioner/dashboard/absences"
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "GET /api/v1/commissioner/dashboard/costs" do
    context "コミッショナーユーザーの場合" do
      before { login_as(commissioner_user) }

      it "200を返す" do
        get "/api/v1/commissioner/dashboard/costs"
        expect(response).to have_http_status(:ok)
      end

      it "全チームのコスト使用状況を返す" do
        cost = create(:cost, end_date: nil)
        team = create(:team, is_active: true, team_type: :normal)
        player = create(:player)
        create(:cost_player, cost: cost, player: player, normal_cost: 10)
        create(:season, team: team, current_date: Date.current)
        create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.current - 30)

        get "/api/v1/commissioner/dashboard/costs"
        json = JSON.parse(response.body)
        expect(json).to be_an(Array)
        expect(json.size).to be >= 1

        record = json.find { |r| r["team_id"] == team.id }
        expect(record).not_to be_nil
        expect(record["team_name"]).to eq(team.name)
        expect(record["team_type"]).to eq("normal")
        expect(record["total_cost"]).to eq(10)
        expect(record["total_cost_limit"]).to eq(200)
        expect(record["first_squad_cost"]).to eq(10)
        expect(record["first_squad_count"]).to eq(1)
        expect(record["exempt_count"]).to eq(0)
        expect(record["cost_usage_ratio"]).to eq(10 / 200.0)
      end

      it "PM2026 の分離 player でも canonical ハチナイ選手のコストを集計する" do
        cost = create(:cost, end_date: nil)
        hachinai_card_set = create(:card_set, set_type: "hachinai61", series: "hachinai", name: "ハチナイ6.1")
        pm_card_set = create(:card_set, set_type: "pm2026", series: "original", name: "PM2026")
        team = create(:team, is_active: true, team_type: :normal)
        base_player = create(:player, name: "リン・レイファ", short_name: "リン", number: "F34", series: "hachinai")
        create(:player_card, player: base_player, card_set: hachinai_card_set, card_type: "batter", is_pitcher: false)
        create(:cost_player, cost: cost, player: base_player, fielder_only_cost: 4, pitcher_only_cost: 1, two_way_cost: 5)

        ur_player = create(:player, name: "リン・レイファ (UR)", number: "38", series: "original")
        ur_card = create(:player_card, player: ur_player, card_set: pm_card_set, card_type: "batter", is_pitcher: false)
        create(:season, team: team, current_date: Date.current)
        create(:team_membership, team: team, player: ur_player, player_card: ur_card, squad: "first", selected_cost_type: "normal_cost", first_since: Date.current - 30)

        get "/api/v1/commissioner/dashboard/costs"

        record = JSON.parse(response.body).find { |r| r["team_id"] == team.id }
        expect(record["total_cost"]).to eq(4)
        expect(record["first_squad_cost"]).to eq(4)
      end

      it "inactive チームは含まない" do
        cost = create(:cost, end_date: nil)
        team = create(:team, is_active: false, team_type: :normal)
        player = create(:player)
        create(:cost_player, cost: cost, player: player, normal_cost: 5)
        create(:season, team: team, current_date: Date.current)
        create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.current - 30)

        get "/api/v1/commissioner/dashboard/costs"
        json = JSON.parse(response.body)
        record = json.find { |r| r["team_id"] == team.id }
        expect(record).to be_nil
      end
    end

    context "一般ユーザーの場合" do
      before { login_as(player_user) }

      it "403を返す" do
        get "/api/v1/commissioner/dashboard/costs"
        expect(response).to have_http_status(:forbidden)
      end
    end

    context "未認証の場合" do
      it "401を返す" do
        get "/api/v1/commissioner/dashboard/costs"
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "GET /api/v1/commissioner/dashboard/cooldowns" do
    context "コミッショナーユーザーの場合" do
      before { login_as(commissioner_user) }

      it "200を返す" do
        get "/api/v1/commissioner/dashboard/cooldowns"
        expect(response).to have_http_status(:ok)
      end

      it "クールダウン中の選手を返す" do
        team = create(:team, is_active: true)
        season = create(:season, team: team, current_date: Date.current)
        player = create(:player)
        tm = create(:team_membership, team: team, player: player, squad: "second")
        # 昇格 → 降格（5日前）→ クールダウン中（10日ルール）
        create(:season_roster, team_membership: tm, season: season, squad: "first", registered_on: Date.current - 10)
        create(:season_roster, team_membership: tm, season: season, squad: "second", registered_on: Date.current - 5)

        get "/api/v1/commissioner/dashboard/cooldowns"
        json = JSON.parse(response.body)
        expect(json).to be_an(Array)

        record = json.find { |r| r["team_id"] == team.id }
        expect(record).not_to be_nil
        expect(record["team_name"]).to eq(team.name)
        expect(record["player_name"]).to eq(player.name)
        expect(record["remaining_days"]).to eq(5)
        expect(record).not_to have_key("same_day_exempt") # AMB-65 / SDE-04
        expect(record).to have_key("demotion_date")
        expect(record).to have_key("cooldown_until")
      end

      it "クールダウン終了済みの選手は含まない" do
        team = create(:team, is_active: true)
        season = create(:season, team: team, current_date: Date.current)
        player = create(:player)
        tm = create(:team_membership, team: team, player: player, squad: "second")
        # 昇格 → 降格（15日前）→ クールダウン終了済み
        create(:season_roster, team_membership: tm, season: season, squad: "first", registered_on: Date.current - 20)
        create(:season_roster, team_membership: tm, season: season, squad: "second", registered_on: Date.current - 15)

        get "/api/v1/commissioner/dashboard/cooldowns"
        json = JSON.parse(response.body)
        record = json.find { |r| r["team_id"] == team.id }
        expect(record).to be_nil
      end

      it "inactive チームは含まない" do
        team = create(:team, is_active: false)
        season = create(:season, team: team, current_date: Date.current)
        player = create(:player)
        tm = create(:team_membership, team: team, player: player, squad: "second")
        create(:season_roster, team_membership: tm, season: season, squad: "first", registered_on: Date.current - 10)
        create(:season_roster, team_membership: tm, season: season, squad: "second", registered_on: Date.current - 5)

        get "/api/v1/commissioner/dashboard/cooldowns"
        json = JSON.parse(response.body)
        record = json.find { |r| r["team_id"] == team.id }
        expect(record).to be_nil
      end
    end

    context "一般ユーザーの場合" do
      before { login_as(player_user) }

      it "403を返す" do
        get "/api/v1/commissioner/dashboard/cooldowns"
        expect(response).to have_http_status(:forbidden)
      end
    end

    context "未認証の場合" do
      it "401を返す" do
        get "/api/v1/commissioner/dashboard/cooldowns"
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "GET /api/v1/commissioner/dashboard/roster_status" do
    context "コミッショナーユーザーの場合" do
      before { login_as(commissioner_user) }

      it "200を返す" do
        get "/api/v1/commissioner/dashboard/roster_status"
        expect(response).to have_http_status(:ok)
      end

      it "全チームのroster_statusサマリーを返す" do
        cost = create(:cost, end_date: nil)
        team = create(:team, is_active: true, team_type: :normal)
        season = create(:season, team: team, current_date: Date.current)
        player = create(:player, series: "touhou")
        create(:cost_player, cost: cost, player: player, normal_cost: 12)
        create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.current - 30)

        get "/api/v1/commissioner/dashboard/roster_status"
        json = JSON.parse(response.body)
        expect(json).to be_an(Array)

        record = json.find { |r| r["team_id"] == team.id }
        expect(record).not_to be_nil
        expect(record["team_name"]).to eq(team.name)
        expect(record["team_type"]).to eq("normal")
        expect(record["game_date"]).to eq(Date.current.to_s)
        expect(record["first_count"]).to eq(1)
        expect(record["second_count"]).to eq(0)
        expect(record["first_cost"]).to eq(12)
        expect(record["outside_world_count"]).to eq(0)
        expect(record["outside_world_limit"]).to eq(4)
        expect(record["warnings"]).to eq([])
      end

      it "inactive チームは含まない" do
        team = create(:team, is_active: false)
        create(:season, team: team, current_date: Date.current)

        get "/api/v1/commissioner/dashboard/roster_status"
        json = JSON.parse(response.body)
        record = json.find { |r| r["team_id"] == team.id }
        expect(record).to be_nil
      end

      it "外の世界枠選手を正しくカウントする" do
        team = create(:team, is_active: true, team_type: :normal)
        create(:season, team: team, current_date: Date.current)
        native_player = create(:player, series: "touhou")
        outside_player = create(:player, series: "hachinai")
        create(:team_membership, team: team, player: native_player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.current - 30)
        create(:team_membership, team: team, player: outside_player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.current - 30)

        get "/api/v1/commissioner/dashboard/roster_status"
        json = JSON.parse(response.body)
        record = json.find { |r| r["team_id"] == team.id }
        expect(record["outside_world_count"]).to eq(1)
      end

      it "team_idパラメータで特定チームのみ返す" do
        team1 = create(:team, is_active: true, name: "チームA")
        team2 = create(:team, is_active: true, name: "チームB")
        create(:season, team: team1, current_date: Date.current)
        create(:season, team: team2, current_date: Date.current)

        get "/api/v1/commissioner/dashboard/roster_status", params: { team_id: team1.id }
        json = JSON.parse(response.body)
        expect(json.size).to eq(1)
        expect(json.first["team_id"]).to eq(team1.id)
      end
    end

    context "一般ユーザーの場合" do
      before { login_as(player_user) }

      it "403を返す" do
        get "/api/v1/commissioner/dashboard/roster_status"
        expect(response).to have_http_status(:forbidden)
      end
    end

    context "未認証の場合" do
      it "401を返す" do
        get "/api/v1/commissioner/dashboard/roster_status"
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "GET /api/v1/commissioner/dashboard/roster_status.csv" do
    context "コミッショナーユーザーの場合" do
      before { login_as(commissioner_user) }

      it "200を返しCSVを返す" do
        get "/api/v1/commissioner/dashboard/roster_status.csv"
        expect(response).to have_http_status(:ok)
        expect(response.content_type).to include("text/csv")
      end

      it "CSVにゲーム内日付カラムが含まれる" do
        team = create(:team, is_active: true, team_type: :normal)
        season = create(:season, team: team, current_date: Date.current)
        player = create(:player, series: "touhou")
        create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.current - 30)

        get "/api/v1/commissioner/dashboard/roster_status.csv"
        csv = CSV.parse(response.body.delete("\uFEFF"), headers: true)
        expect(csv.headers).to include("ゲーム内日付")
        row = csv.find { |r| r["チーム名"] == team.name }
        expect(row).not_to be_nil
        expect(row["ゲーム内日付"]).to eq(Date.current.to_s)
      end

      it "team_idパラメータで特定チームのCSVを返す" do
        team1 = create(:team, is_active: true, name: "チームA")
        team2 = create(:team, is_active: true, name: "チームB")
        create(:season, team: team1, current_date: Date.current)
        create(:season, team: team2, current_date: Date.current)
        player = create(:player, series: "touhou")
        create(:team_membership, team: team1, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.current - 30)

        get "/api/v1/commissioner/dashboard/roster_status.csv", params: { team_id: team1.id }
        csv = CSV.parse(response.body.delete("\uFEFF"), headers: true)
        team_names = csv.map { |r| r["チーム名"] }.uniq
        expect(team_names).to contain_exactly("チームA")
      end

      it "short_nameがnilの選手はnameにフォールバックしてCSVに出力する" do
        team = create(:team, is_active: true, team_type: :normal)
        create(:season, team: team, current_date: Date.current)
        player = create(:player, series: "touhou", short_name: nil)
        create(:team_membership, team: team, player: player, squad: "first", selected_cost_type: "normal_cost", first_since: Date.current - 30)

        get "/api/v1/commissioner/dashboard/roster_status.csv"
        csv = CSV.parse(response.body.delete("\uFEFF"), headers: true)
        row = csv.find { |r| r["チーム名"] == team.name }
        expect(row).not_to be_nil
        expect(row["選手名"]).to eq(player.name)
      end
    end

    context "一般ユーザーの場合" do
      before { login_as(player_user) }

      it "403を返す" do
        get "/api/v1/commissioner/dashboard/roster_status.csv"
        expect(response).to have_http_status(:forbidden)
      end
    end

    context "未認証の場合" do
      it "401を返す" do
        get "/api/v1/commissioner/dashboard/roster_status.csv"
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end
end
