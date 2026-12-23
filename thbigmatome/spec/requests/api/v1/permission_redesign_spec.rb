require "rails_helper"

# Test Basis: context/thbig-dugout-permission-redesign.md §3・§3.1・§5・§9.1。
RSpec.describe "権限の再編", type: :request do
  let(:team) { create(:team, name: "対象チーム") }

  def errors
    response.parsed_body["errors"]
  end

  # --- 「ログイン」に変わる 15 件（PERM-INV-02） ---
  describe "PERM-INV-02: ログインした人なら、どのチームの分も同じ結果" do
    let(:cost) { create(:cost, end_date: nil) }
    let(:season) { create(:season, team: team) }
    let(:start_day) { Date.new(2026, 4, 1) }

    before do
      [ "2026-04-01", "2026-05-10", "2026-05-20" ].each do |date|
        create(:season_schedule, season: season, date: date, date_type: "game_day")
      end
      pin_current_date(season, Date.new(2026, 5, 15))
    end

    def add_player(first: false)
      player = create(:player)
      create(:cost_player, cost: cost, player: player, normal_cost: 4)
      create(:team_membership, team: team, player: player, squad: first ? "first" : "second",
                               selected_cost_type: "normal_cost", first_since: first ? start_day : nil)
    end

    def base
      "/api/v1/teams/#{team.id}"
    end

    shared_examples "誰でも同じ結果" do
      (PermissionActorsHelper::OWN_ACTORS + PermissionActorsHelper::OUTSIDER_ACTORS + [ :commissioner ]).each do |kind|
        it "#{kind}: 200" do
          prepare
          login_as(actor(kind, team))

          perform

          expect(response).to have_http_status(:ok), response.body
          verify
        end
      end

      it "未ログイン: 401" do
        prepare
        perform
        expect(response).to have_http_status(:unauthorized)
      end
    end

    let(:prepare) { nil }
    let(:verify) { nil }

    describe "PERM-013 GET /teams/:id" do
      def perform = get(base)
      def verify = expect(response.parsed_body["name"]).to(eq("対象チーム"))
      def prepare = team
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-017 GET season" do
      def prepare = season
      def perform = get("#{base}/season")
      def verify = expect(response.parsed_body["id"]).to(eq(season.id))
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-018 PATCH season_schedules" do
      def prepare = (@schedule = season.season_schedules.find_by!(date: "2026-05-20"))
      def perform = patch("#{base}/season/season_schedules/#{@schedule.id}", params: { season_schedule: { date_type: "reserve_day" } }, as: :json)
      def verify = expect(@schedule.reload.date_type).to(eq("reserve_day"))
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-019 GET roster" do
      def prepare = add_player
      def perform = get("#{base}/roster")
      def verify = expect(response.parsed_body["roster"].size).to(eq(1))
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-020 POST roster" do
      def prepare
        25.times { add_player(first: true) }
        @promoted = add_player
      end

      def perform = post("#{base}/roster", params: { roster_updates: [ { team_membership_id: @promoted.id, squad: "first" } ], target_date: "2026-05-15" }, as: :json)
      def verify = expect(SeasonRoster.where(team_membership: @promoted, squad: "first").count).to(eq(1))
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-021 DELETE roster_entries" do
      def prepare
        firsts = Array.new(26) { add_player(first: true) }
        @entry = create(:season_roster, season: season, team_membership: firsts.first, squad: "second", registered_on: Date.new(2026, 5, 5))
      end

      def perform = delete("#{base}/roster_entries/#{@entry.id}")
      def verify = expect(SeasonRoster.exists?(@entry.id)).to(be(false))
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-023 GET team_players" do
      def prepare = add_player
      def perform = get("#{base}/team_players")
      def verify = expect(response.parsed_body.size).to(eq(1))
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-024 POST team_players" do
      def prepare = (@member = add_player)

      def perform
        post "#{base}/team_players", params: { cost_list_id: cost.id, players: [
          { player_id: @member.player_id, selected_cost_type: "normal_cost", excluded_from_team_total: false, display_name: "改名" }
        ] }, as: :json
      end

      def verify = expect(@member.reload.display_name).to(eq("改名"))
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-025 GET cost_list" do
      def prepare = cost
      def perform = get("#{base}/cost_list")
      def verify = expect(response.parsed_body["cost_list"]["id"]).to(eq(cost.id))
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-026 GET team_memberships" do
      def prepare = add_player
      def perform = get("#{base}/team_memberships")
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-027 GET team_membership_changes" do
      def prepare = create(:team_membership_change, team_membership: add_player, season: season, kind: "join", effective_on: start_day)
      def perform = get("#{base}/team_membership_changes")
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-028 DELETE team_membership_changes" do
      def prepare
        member = add_player
        create(:team_membership_change, team_membership: member, season: season, kind: "join", effective_on: start_day, selected_cost_type: "normal_cost")
        @change = create(:team_membership_change, team_membership: member, season: season, kind: "contract",
                                                  effective_on: Date.new(2026, 5, 5), selected_cost_type: "normal_cost", display_name: "仮")
      end

      def perform = delete("#{base}/team_membership_changes/#{@change.id}")
      def verify = expect(TeamMembershipChange.exists?(@change.id)).to(be(false))
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-038 GET roster_changes" do
      def prepare = season
      def perform = get("#{base}/roster_changes", params: { season_id: season.id, since: "2026-04-01" })
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-039 GET pitcher_game_states" do
      def prepare = season
      def perform = get("#{base}/pitcher_game_states", params: { date: "2026-05-15" })
      it_behaves_like "誰でも同じ結果"
    end

    describe "PERM-040 GET fatigue_summary" do
      def prepare = season
      def perform = get("#{base}/pitcher_game_states/fatigue_summary", params: { date: "2026-05-15" })
      it_behaves_like "誰でも同じ結果"
    end
  end

  describe "無いチームは 404 と { errors: [\"Team not found\"] }" do
    include_context "authenticated user"

    %w[season roster cost_list team_memberships team_membership_changes].each do |path|
      it "GET #{path}" do
        get "/api/v1/teams/999999/#{path}"

        expect(response).to have_http_status(:not_found)
        expect(errors).to eq([ "Team not found" ])
      end
    end

    it "DELETE roster_entries" do
      delete "/api/v1/teams/999999/roster_entries/1"

      expect(response).to have_http_status(:not_found)
      expect(errors).to eq([ "Team not found" ])
    end
  end

  # --- 日付種別（PERM-INV-06） ---
  describe "PERM-INV-06: 日付種別の更新は URL のチームの日程だけ" do
    include_context "authenticated user"

    let(:other_team) { create(:team) }
    let(:other_schedule) { create(:season_schedule, season: create(:season, team: other_team), date: "2026-05-10", date_type: "game_day") }

    def update_schedule(team_id, schedule_id)
      patch "/api/v1/teams/#{team_id}/season/season_schedules/#{schedule_id}", params: { season_schedule: { date_type: "reserve_day" } }, as: :json
    end

    it "別チームの日程の id なら 404 で値は変わらない" do
      create(:season, team: team)

      update_schedule(team.id, other_schedule.id)

      expect(response).to have_http_status(:not_found)
      expect(other_schedule.reload.date_type).to eq("game_day")
    end

    it "URL のチームにシーズンが無ければ 404 で値は変わらない" do
      update_schedule(team.id, other_schedule.id)

      expect(response).to have_http_status(:not_found)
      expect(other_schedule.reload.date_type).to eq("game_day")
    end

    it "存在しない日程の id は 404" do
      create(:season, team: team)

      update_schedule(team.id, 0)

      expect(response).to have_http_status(:not_found)
    end
  end

  # --- 自チームに残る 11 件 ---
  describe "自チームに残る操作は、他チーム・チーム無しで 403、自チーム（所有・監督・コーチ）と運営は通る" do
    endpoints = {
      "PERM-022 POST key_player" => [ :post, "key_player" ],
      "PERM-029 GET lineup_templates" => [ :get, "lineup_templates" ],
      "PERM-030 GET lineup_templates/:id" => [ :get, "lineup_templates/0" ],
      "PERM-031 POST lineup_templates" => [ :post, "lineup_templates" ],
      "PERM-032 PATCH lineup_templates/:id" => [ :patch, "lineup_templates/0" ],
      "PERM-033 DELETE lineup_templates/:id" => [ :delete, "lineup_templates/0" ],
      "PERM-034 GET game_lineup" => [ :get, "game_lineup" ],
      "PERM-035 PATCH game_lineup" => [ :patch, "game_lineup" ],
      "PERM-036 GET squad_text_settings" => [ :get, "squad_text_settings" ],
      "PERM-037 PATCH squad_text_settings" => [ :patch, "squad_text_settings" ],
      "PERM-075 POST seasons" => [ :post, nil ]
    }

    def call(verb, path)
      url = path ? "/api/v1/teams/#{team.id}/#{path}" : "/api/v1/seasons?team_id=#{team.id}&schedule_id=0"
      public_send(verb, url)
    end

    endpoints.each do |label, (verb, path)|
      it "#{label}: 他チーム・チーム無しは 403" do
        PermissionActorsHelper::OUTSIDER_ACTORS.each do |kind|
          login_as(actor(kind, team))
          call(verb, path)
          expect(response.status).to eq(403), "#{kind}: #{response.status}"
        end
      end

      it "#{label}: 所有・監督・コーチ・運営は 403 にならない" do
        (PermissionActorsHelper::OWN_ACTORS + [ :commissioner ]).each do |kind|
          target = create(:team)
          login_as(actor(kind, target))
          url = path ? "/api/v1/teams/#{target.id}/#{path}" : "/api/v1/seasons?team_id=#{target.id}&schedule_id=0"
          public_send(verb, url)
          expect([ 401, 403 ]).not_to include(response.status), "#{kind}: #{response.status}"
        end
      end
    end
  end

  # --- チームの追加（PERM-014） ---
  describe "PERM-014 POST /teams（一般ユーザー。PERM-INV-05・07）" do
    include_context "authenticated user"

    def link_manager
      create(:manager, user_id: user.id.to_s)
    end

    def add_team(**attrs)
      post "/api/v1/teams", params: { team: { name: "追加チーム", short_name: "追" }.merge(attrs) }, as: :json
    end

    def directed_team(manager, role: :director, **attrs)
      create(:team, **attrs).tap { |t| create(:team_manager, team: t, manager: manager, role: role) }
    end

    def expect_created
      expect(response).to have_http_status(:created), response.body
    end

    def expect_rejected(message = nil)
      expect(response).to have_http_status(:unprocessable_content), response.body
      expect(errors).to be_an(Array).and be_present
      expect(errors.join).to include(message) if message
    end

    it "監督のひも付けが無ければ 422 で行が残らない" do
      expect { add_team }.not_to change(Team, :count)
      expect_rejected("監督へのひも付けがありません")
    end

    it "監督が本人のチームができる。teams.user_id には入れない" do
      manager = link_manager

      expect { add_team }.to change(Team, :count).by(1)

      expect_created
      created = Team.find(response.parsed_body["id"])
      expect(created.director).to eq(manager)
      expect(created).to have_attributes(user_id: nil, is_active: true, team_type: "normal")
      expect(response.parsed_body.dig("director", "id")).to eq(manager.id)
    end

    it "種別は本人が選べる" do
      link_manager

      add_team(team_type: "hachinai")

      expect(Team.find(response.parsed_body["id"]).team_type).to eq("hachinai")
    end

    it "送られた director_id・coach_ids・user_id・is_active は結果に影響しない（PERM-INV-05）" do
      manager = link_manager
      stranger = create(:manager)

      add_team(director_id: stranger.id, coach_ids: [ stranger.id ], user_id: create(:user).id, is_active: false)

      expect_created
      created = Team.find(response.parsed_body["id"])
      expect(created.director).to eq(manager)
      expect(created.coaches).to be_empty
      expect(created).to have_attributes(user_id: nil, is_active: true)
    end

    it "名前が空なら 422（errors の配列）で行が残らない" do
      link_manager

      expect { add_team(name: "") }.not_to change(Team, :count)
      expect_rejected
    end

    it "不正な種別は 422 で行が残らない" do
      link_manager

      expect { add_team(team_type: "unknown") }.not_to change(Team, :count)
      expect_rejected
    end

    it "稼働中 1 チームなら 2 チーム目を追加できる。3 チーム目は 422 で行が残らない（PERM-INV-07）" do
      manager = link_manager

      expect { add_team(name: "1") }.to change(Team, :count).by(1)
      expect { add_team(name: "2") }.to change(Team, :count).by(1)
      expect_created
      expect(Team.find(response.parsed_body["id"]).director).to eq(manager)

      expect { add_team(name: "3") }.not_to change { [ Team.count, TeamManager.count ] }
      expect_rejected("稼働中のチームは2つまでです")
    end

    it "稼働していないチームは数えない" do
      manager = link_manager
      directed_team(manager)
      directed_team(manager, is_active: false)
      create(:team, user: user, is_active: false)

      add_team

      expect_created
    end

    it "コーチのチームは数えない" do
      manager = link_manager
      2.times { directed_team(manager, role: :coach) }

      add_team

      expect_created
    end

    it "teams.user_id だけで持つチームも数える" do
      link_manager
      create_list(:team, 2, user: user)

      expect { add_team }.not_to change(Team, :count)
      expect_rejected("稼働中のチームは2つまでです")
    end

    it "所有 1 と監督 1（別のチーム）は 2 と数える" do
      manager = link_manager
      create(:team, user: user)
      directed_team(manager)

      expect { add_team }.not_to change(Team, :count)
      expect_rejected
    end

    it "所有と監督が同じチームに重なる分は 1 と数える" do
      manager = link_manager
      directed_team(manager, user: user)

      add_team

      expect_created
    end

    it "追加した直後のチームはシーズンを開始できる（PERM-075）" do
      link_manager
      schedule = Schedule.create!(name: "日程表", start_date: Date.new(2026, 4, 1), end_date: Date.new(2026, 9, 30), effective_date: Date.new(2026, 1, 1))
      schedule.schedule_details.create!(date: Date.new(2026, 4, 1), date_type: "game_day")
      add_team

      post "/api/v1/seasons", params: { team_id: response.parsed_body["id"], schedule_id: schedule.id }, as: :json

      expect(response).to have_http_status(:created), response.body
    end
  end

  describe "PERM-014 POST /teams（運営）" do
    include_context "authenticated commissioner"

    it "稼働中 2 チームの監督を指定した追加は 422 で、チームの行が残らない" do
      manager = create(:manager)
      2.times { create(:team_manager, team: create(:team), manager: manager) }

      expect { post "/api/v1/teams", params: { team: { name: "3つ目", director_id: manager.id } }, as: :json }
        .not_to change { [ Team.count, TeamManager.count ] }

      expect(response).to have_http_status(:unprocessable_content)
      expect(errors).to be_present
    end

    it "コーチの保存に失敗したら 422 で、チームの行が残らない" do
      director = create(:manager)

      expect { post "/api/v1/teams", params: { team: { name: "失敗", director_id: director.id, coach_ids: [ 999_999 ] } }, as: :json }
        .not_to change { [ Team.count, TeamManager.count ] }

      expect(response).to have_http_status(:unprocessable_content)
    end

    it "稼働中 1 チームの監督なら追加できる" do
      manager = create(:manager)
      create(:team_manager, team: create(:team), manager: manager)

      post "/api/v1/teams", params: { team: { name: "2つ目", director_id: manager.id } }, as: :json

      expect(response).to have_http_status(:created)
      expect(Team.find(response.parsed_body["id"]).director).to eq(manager)
    end
  end

  # --- チームの更新（PERM-015） ---
  describe "PERM-015 PATCH /teams/:id" do
    let(:director) { create(:manager, name: "元監督") }
    let(:coach) { create(:manager, name: "元コーチ") }

    before do
      create(:team_manager, team: team, manager: director, role: :director)
      create(:team_manager, team: team, manager: coach, role: :coach)
    end

    def update_team(**attrs)
      patch "/api/v1/teams/#{team.id}", params: { team: attrs }, as: :json
    end

    def snapshot
      t = Team.find(team.id)
      [ t.name, t.short_name, t.is_active, t.director&.id, t.coaches.map(&:id).sort ]
    end

    describe "PERM-INV-04: 一般は自チームでも 403 で何も変わらない" do
      {
        "名前だけ" => -> { { name: "改名" } },
        "監督だけ" => -> { { director_id: create(:manager).id } },
        "コーチだけ" => -> { { coach_ids: [] } },
        "is_active だけ" => -> { { is_active: false } }
      }.each do |label, attrs|
        PermissionActorsHelper::OWN_ACTORS.each do |kind|
          it "#{label}（#{kind}）" do
            user = create(:user)
            kind == :owner ? team.update!(user: user) : (kind == :director ? director : coach).update!(user_id: user.id.to_s)
            login_as(user)
            values = instance_exec(&attrs)

            expect { update_team(**values) }.not_to change { snapshot }
            expect(response).to have_http_status(:forbidden)
          end
        end
      end
    end

    context "運営" do
      include_context "authenticated commissioner"

      it "名前だけの更新では監督もコーチも残る" do
        update_team(name: "改名")

        expect(response).to have_http_status(:ok)
        expect(snapshot).to eq([ "改名", team.short_name, true, director.id, [ coach.id ] ])
        expect(response.parsed_body.dig("director", "id")).to eq(director.id)
      end

      it "director_id だけ送るとコーチは残り、応答は新しい監督" do
        successor = create(:manager)

        update_team(director_id: successor.id)

        expect(snapshot.last(2)).to eq([ successor.id, [ coach.id ] ])
        expect(response.parsed_body.dig("director", "id")).to eq(successor.id)
      end

      it "director_id の明示の null は監督を外す" do
        update_team(director_id: nil)

        expect(snapshot.last(2)).to eq([ nil, [ coach.id ] ])
      end

      [ [], nil ].each do |value|
        it "coach_ids の #{value.inspect} はコーチを外し、監督は残る" do
          update_team(coach_ids: value)

          expect(response).to have_http_status(:ok)
          expect(snapshot.last(2)).to eq([ director.id, [] ])
        end
      end

      it "coach_ids を送るとその顔ぶれに置き換わる" do
        successor = create(:manager)

        update_team(coach_ids: [ successor.id, successor.id ])

        expect(snapshot.last(2)).to eq([ director.id, [ successor.id ] ])
      end

      it "稼働中 2 チームの監督へ替えると 422 で、名前も監督も変わらない" do
        busy = create(:manager)
        2.times { create(:team_manager, team: create(:team), manager: busy) }

        expect { update_team(name: "改名", director_id: busy.id) }.not_to change { snapshot }

        expect(response).to have_http_status(:unprocessable_content)
      end

      it "監督を替えない更新は、監督が上限を超えて持っていても通る" do
        2.times { create(:team).tap { |t| TeamManager.insert({ team_id: t.id, manager_id: director.id, role: 0, created_at: Time.current, updated_at: Time.current }) } }

        update_team(name: "改名", director_id: director.id)

        expect(response).to have_http_status(:ok)
      end
    end
  end

  # --- 追加の可否（§5.3） ---
  describe "PERM-004 GET /auth/current_user の user.can_add_team" do
    def can_add_team_of(user)
      login_as(user)
      get "/api/v1/auth/current_user"
      response.parsed_body.dig("user", "can_add_team")
    end

    let(:user) { create(:user) }

    def directed_teams(count, role: :director, **attrs)
      manager = manager_for(user)
      count.times { create(:team_manager, team: create(:team, **attrs), manager: manager, role: role) }
    end

    it "運営はひも付けが無くても true" do
      expect(can_add_team_of(create(:user, :commissioner))).to be(true)
    end

    it "ひも付けが無ければ false" do
      expect(can_add_team_of(user)).to be(false)
    end

    it "teams.user_id だけでチームを持っていても、ひも付けが無ければ false" do
      create(:team, user: user)

      expect(can_add_team_of(user)).to be(false)
    end

    [ [ 0, true ], [ 1, true ], [ 2, false ] ].each do |count, expected|
      it "稼働中の監督チームが #{count} なら #{expected}" do
        directed_teams(count)
        manager_for(user)

        expect(can_add_team_of(user)).to be(expected)
      end
    end

    it "稼働していないチームは数えない" do
      directed_teams(2, is_active: false)

      expect(can_add_team_of(user)).to be(true)
    end

    it "コーチのチームは数えない" do
      directed_teams(2, role: :coach)

      expect(can_add_team_of(user)).to be(true)
    end

    it "id・name・role は今のまま" do
      login_as(user)
      get "/api/v1/auth/current_user"

      expect(response.parsed_body["user"]).to eq("id" => user.id, "name" => user.name, "role" => "player", "can_add_team" => false)
    end
  end

  describe "PERM-110 GET /users/me/teams" do
    it "所有・監督・コーチのチームを重複なく返し、他のチームは返さない" do
      user = create(:user)
      manager = manager_for(user)
      owned = create(:team, user: user)
      directed = create(:team)
      coached = create(:team)
      create(:team_manager, team: owned, manager: manager)
      create(:team_manager, team: directed, manager: manager)
      create(:team_manager, team: coached, manager: manager, role: :coach)
      create(:team)
      login_as(user)

      get "/api/v1/users/me/teams"

      expect(response.parsed_body.map { |t| t["id"] }).to contain_exactly(owned.id, directed.id, coached.id)
    end
  end
end
