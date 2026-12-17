require "rails_helper"

RSpec.describe "Api::V1::RosterChanges", type: :request do
  let(:team) { create(:team) }
  let(:season) { create(:season, team: team) }

  def roster_changes_url
    "/api/v1/teams/#{team.id}/roster_changes"
  end

  describe "認証なしアクセス" do
    it "GET /roster_changes → 401" do
      get roster_changes_url, params: { since: "2025-06-01", season_id: season.id }
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "GET /api/v1/teams/:team_id/roster_changes" do
    include_context "authenticated user"
    before { team.update!(user: user) }

    context "パラメータ不足" do
      it "sinceがない場合はシーズン全履歴を返す" do
        player = create(:player, name: "テスト", number: "99")
        tm = create(:team_membership, team: team, player: player, squad: "first")
        create(:season_roster, team_membership: tm, season: season, squad: "first",
               registered_on: Date.new(2025, 3, 1))

        get roster_changes_url, params: { season_id: season.id }
        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["changes"].length).to eq(1)
      end

      it "season_idがない場合は422を返す" do
        get roster_changes_url, params: { since: "2025-06-01" }
        expect(response).to have_http_status(:unprocessable_entity)
      end
    end

    context "正常レスポンス" do
      it "changes配列とtextを含むJSONを返す" do
        get roster_changes_url, params: { since: "2025-06-01", season_id: season.id }
        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json).to have_key("changes")
        expect(json).to have_key("text")
        expect(json["changes"]).to be_an(Array)
      end

      it "since以降の変更が含まれる" do
        player = create(:player, name: "ユキ", number: "78")
        tm = create(:team_membership, team: team, player: player, squad: "first")
        create(:season_roster, team_membership: tm, season: season, squad: "first",
               registered_on: Date.new(2025, 6, 4))

        get roster_changes_url, params: { since: "2025-06-01", season_id: season.id }
        json = response.parsed_body
        expect(json["changes"].length).to eq(1)
        expect(json["changes"].first["type"]).to eq("promote")
        expect(json["changes"].first["player_name"]).to eq("ユキ")
        expect(json["text"]).to include("登録：78 ユキ")
      end

      # RC-API-01（設計書 roster-correction §3.1）
      it "各要素に id・team_membership_id・phase・release_change_id を返す。放出と同時の降格には放出の記録の id が入る" do
        tm = create(:team_membership, team: team, player: create(:player, name: "ユキ", number: "78"), squad: "second")
        release = create(:team_membership_change, team_membership: tm, season: season, kind: "release", effective_on: Date.new(2025, 6, 4))
        promote = create(:season_roster, team_membership: tm, season: season, squad: "first", registered_on: Date.new(2025, 6, 2))
        demote = create(:season_roster, team_membership: tm, season: season, squad: "second", registered_on: Date.new(2025, 6, 4),
                        phase: "post_game", team_membership_change: release)

        get roster_changes_url, params: { since: "2025-06-01", season_id: season.id }

        changes = response.parsed_body["changes"]
        expect(changes.map { |c| c["id"] }).to eq([ promote.id, demote.id ])
        expect(changes).to all(include("team_membership_id" => tm.id))
        expect(changes.map { |c| c["phase"] }).to eq(%w[pre_game post_game])
        expect(changes.map { |c| c["release_change_id"] }).to eq([ nil, release.id ])
      end

      it "同じ日は 試合前 → 試合中 → 試合後 の順に並べる（作成順は逆にしておく）。同じ区分は作成順" do
        a = create(:team_membership, team: team, player: create(:player, name: "後", number: "1"))
        b = create(:team_membership, team: team, player: create(:player, name: "前", number: "2"))
        day = Date.new(2025, 6, 4)
        post_game = create(:season_roster, team_membership: a, season: season, squad: "second", registered_on: day, phase: "post_game")
        in_game = create(:season_roster, team_membership: a, season: season, squad: "first", registered_on: day, phase: "in_game")
        pre_1 = create(:season_roster, team_membership: b, season: season, squad: "first", registered_on: day, phase: "pre_game")
        pre_2 = create(:season_roster, team_membership: a, season: season, squad: "second", registered_on: day, phase: "pre_game")
        earlier = create(:season_roster, team_membership: b, season: season, squad: "second", registered_on: day - 1, phase: "post_game")

        get roster_changes_url, params: { since: "2025-06-01", season_id: season.id }

        expect(response.parsed_body["changes"].map { |c| c["id"] }).to eq([ earlier.id, pre_1.id, pre_2.id, in_game.id, post_game.id ])
      end

      it "text は昇格の行が先・降格の行が後の作りのまま（区分順で降格が先に並んでも変わらない）" do
        a = create(:team_membership, team: team, player: create(:player, name: "下げ", number: "5"))
        b = create(:team_membership, team: team, player: create(:player, name: "上げ", number: "6"))
        day = Date.new(2025, 6, 4)
        create(:season_roster, team_membership: a, season: season, squad: "second", registered_on: day, phase: "pre_game")
        create(:season_roster, team_membership: b, season: season, squad: "first", registered_on: day, phase: "post_game")

        get roster_changes_url, params: { since: "2025-06-01", season_id: season.id }

        expect(response.parsed_body["text"]).to eq("登録：6 上げ\n抹消：5 下げ")
      end

      it "変更なしの場合は空配列と空textを返す" do
        get roster_changes_url, params: { since: "2025-06-01", season_id: season.id }
        json = response.parsed_body
        expect(json["changes"]).to be_empty
        expect(json["text"]).to eq("")
      end
    end
  end
end
