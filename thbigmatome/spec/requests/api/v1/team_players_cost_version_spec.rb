require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md C-10・C-12・CV-INV08・CV-R07・D-1・D-2。
# シーズンありは日付の版、シーズンなしは行の作成日（日本時間）の版で、行ごとの current_cost と cost_list_id を返す。
RSpec.describe "Api::V1::TeamPlayers（コスト表の版）", type: :request do
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }

  def make_member(team, at: nil, old: { normal_cost: 4 }, new: { normal_cost: 9 })
    player = create(:player)
    create_player_costs(player, old_cost, new_cost, old: old, new: new)
    membership = nil
    if at
      travel_to(at) { membership = create(:team_membership, team: team, player: player) }
    else
      membership = create(:team_membership, team: team, player: player)
    end
    [ player, membership ]
  end

  def row_for(player) = response.parsed_body.find { |r| r["id"] == player.id }

  describe "GET（C-10・C-12）" do
    include_context "authenticated user"

    context "シーズンのあるチーム" do
      let(:team) { create(:team, user: user) }
      let!(:season) { build_cost_version_season(team) }
      let!(:member) { make_member(team) }

      it "CV-INV08: target_date の日程の行の版で、全員の current_cost と cost_list_id を返す（cost_list_id の引数は不要）" do
        get "/api/v1/teams/#{team.id}/team_players", params: { target_date: CostVersionHelper::LEGACY_DAY.to_s }
        legacy = row_for(member[0])
        get "/api/v1/teams/#{team.id}/team_players", params: { target_date: CostVersionHelper::RULES27_DAY.to_s }
        rules27 = row_for(member[0])

        expect([ legacy["current_cost"], legacy["cost_list_id"] ]).to eq([ 4, old_cost.id ])
        expect([ rules27["current_cost"], rules27["cost_list_id"] ]).to eq([ 9, new_cost.id ])
      end

      it "日付を省くと現在日の版（現在日 5/2 は新版）。今の所属の写しの経路でも cost_list_id を返す" do
        pin_current_date(season, CostVersionHelper::RULES27_DAY)
        get "/api/v1/teams/#{team.id}/team_players", as: :json

        expect([ row_for(member[0])["current_cost"], row_for(member[0])["cost_list_id"] ]).to eq([ 9, new_cost.id ])
      end

      it "古い cost_list_id を送っても、サーバーが時点で決めた版を使う" do
        get "/api/v1/teams/#{team.id}/team_players", params: { target_date: CostVersionHelper::RULES27_DAY.to_s, cost_list_id: old_cost.id }

        expect(row_for(member[0])["current_cost"]).to eq(9)
      end
    end

    context "シーズンの無いチーム" do
      let(:team) { create(:team, user: user) }

      it "CV-R04・CV-INV10: 行の作成日で版が決まる（日本時間 12/18 23:59:59 は旧版、12/19 0:00:00 は新版）。行ごとに混ざる" do
        before_boundary = make_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC - 1)
        at_boundary = make_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC)

        get "/api/v1/teams/#{team.id}/team_players", as: :json

        expect([ row_for(before_boundary[0])["current_cost"], row_for(before_boundary[0])["cost_list_id"] ]).to eq([ 4, old_cost.id ])
        expect([ row_for(at_boundary[0])["current_cost"], row_for(at_boundary[0])["cost_list_id"] ]).to eq([ 9, new_cost.id ])
      end

      it "cost_list_id の引数を付けなくても current_cost が入る（今は nil だった）" do
        member = make_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC)
        get "/api/v1/teams/#{team.id}/team_players", as: :json

        expect(row_for(member[0])["current_cost"]).to eq(9)
      end
    end
  end

  describe "POST（CV-R07・D-1・C-11・C-12）" do
    include_context "authenticated user"

    def post_players(team, members, cost_list_id: nil, **extra)
      params = { players: members.map { |p, _| { player_id: p.id, selected_cost_type: "normal_cost", excluded_from_team_total: false } } }
      params[:cost_list_id] = cost_list_id if cost_list_id
      post "/api/v1/teams/#{team.id}/team_players", params: params.merge(extra), as: :json
    end

    context "シーズンの無いチーム（行ごとの作成日の版で合計 200 を検査する）" do
      let(:team) { create(:team, user: user) }

      it "旧版の行 150 + 新版の行 40 = 190 は通る（全員を新版で数えると 230 で止まる混在のケース）" do
        members = [ make_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC - 1, old: { normal_cost: 150 }, new: { normal_cost: 190 }),
                    make_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC, old: { normal_cost: 10 }, new: { normal_cost: 40 }) ]

        post_players(team, members, cost_list_id: new_cost.id)

        expect(response).to have_http_status(:ok)
      end

      it "旧版の行 150 + 新版の行 60 = 210 は 422（全員を旧版で数えると 160 で通る混在のケース）" do
        members = [ make_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC - 1, old: { normal_cost: 150 }, new: { normal_cost: 190 }),
                    make_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC, old: { normal_cost: 10 }, new: { normal_cost: 60 }) ]

        post_players(team, members, cost_list_id: new_cost.id)

        expect(response).to have_http_status(:unprocessable_content)
      end

      it "CV-R07: cost_list_id を付けなければ、200 を超えていても検査しない" do
        members = [ make_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC, old: { normal_cost: 150 }, new: { normal_cost: 190 }),
                    make_member(team, at: CostVersionHelper::JST_BOUNDARY_UTC, old: { normal_cost: 10 }, new: { normal_cost: 60 }) ]

        post_players(team, members)

        expect(response).to have_http_status(:ok)
      end
    end

    context "シーズンのあるチーム（書いた時点の日程の行の版で検査する）" do
      let(:team) { create(:team, user: user) }
      let!(:season) { build_cost_version_season(team) }

      def two_members
        [ make_member(team, old: { normal_cost: 100 }, new: { normal_cost: 150 }), make_member(team, old: { normal_cost: 100 }, new: { normal_cost: 150 }) ]
      end

      it "CV-R07: 旧版の日（5/1）の合計 200 は通り、新版の日（5/2）の合計 300 は cost_list_id があれば 422" do
        members = two_members
        post_players(team, members, cost_list_id: old_cost.id, target_date: CostVersionHelper::LEGACY_DAY.to_s)
        expect(response).to have_http_status(:ok)

        post_players(team, members, cost_list_id: old_cost.id, target_date: CostVersionHelper::RULES27_DAY.to_s)
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["violations"].map { |v| v["kind"] }).to include("team_total_cost")
      end

      it "CV-R07: 新版の日でも cost_list_id が無ければ、チーム全体は検査しない（200 を返す）" do
        post_players(team, two_members, target_date: CostVersionHelper::RULES27_DAY.to_s)

        expect(response).to have_http_status(:ok)
      end
    end
  end
end
