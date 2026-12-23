require "rails_helper"

# Test Basis: context/thbig-dugout-season-record-restructure-design.md §4.4 の 4（昇降格の記録を消す API。消した後も検査を通す）・§1.3 S3（取り消し手段が無い）。
# 境界は数値で固定する: 1軍の下限 25 人（24/25）・上限 29 人（29/30）。
RSpec.describe "DELETE /api/v1/teams/:team_id/roster_entries/:id", type: :request do
  let(:team) { create(:team) }
  let(:cost) { create(:cost, end_date: nil) }
  let(:season) { create(:season, team: team, current_date: Date.new(2026, 5, 15)) }
  let(:start_day) { Date.new(2026, 4, 1) }

  before do
    [ "2026-04-01", "2026-05-10", "2026-05-20" ].each do |date|
      create(:season_schedule, season: season, date: date, date_type: "game_day")
    end
  end

  def add_player(first_since: nil)
    player = create(:player)
    membership = create(:team_membership, team: team, player: player, squad: first_since ? "first" : "second",
                                           selected_cost_type: "normal_cost", first_since: first_since)
    create(:cost_player, cost: cost, player: player, normal_cost: 4)
    membership
  end

  def add_firsts(count)
    Array.new(count) { add_player(first_since: start_day) }
  end

  def record(membership, squad, on, phase: "pre_game")
    create(:season_roster, season: season, team_membership: membership, squad: squad, registered_on: on, phase: phase)
  end

  def delete_entry(entry, team_id: team.id)
    delete "/api/v1/teams/#{team_id}/roster_entries/#{entry.id}"
  end

  context "一般ユーザー" do
    include_context "authenticated user"
    before { team.update!(user: user) }

    it "誤って入れた記録を消せる。写しは最新の記録に作り直す" do
      firsts = add_firsts(26)
      demotion = record(firsts.first, "second", Date.new(2026, 5, 5))
      firsts.first.update!(squad: "second")

      expect { delete_entry(demotion) }.to change(SeasonRoster, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["warnings"]).to eq([])
      expect(firsts.first.reload.squad).to eq("first")
    end

    it "消すと後の試合日が 24 人になる削除は止める（記録は残る）" do
      firsts = add_firsts(25)
      promotion = record(add_player, "first", Date.new(2026, 5, 1)) # 26 人
      record(firsts.first, "second", Date.new(2026, 5, 5))          # 25 人

      expect { delete_entry(promotion) }.not_to change(SeasonRoster, :count) # 消すと 5/10 が 24 人

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["violations"].first).to include("date" => "2026-05-10", "kind" => "first_squad_min")
      expect(response.parsed_body["error"]).to include("2026-05-10")
    end

    it "消しても後の試合日が 25 人以上に留まる削除は通る" do
      firsts = add_firsts(25)
      add_player.tap { |extra| record(extra, "first", Date.new(2026, 5, 1)) } # 26 人
      demotion = record(firsts.first, "second", Date.new(2026, 5, 5))         # 25 人

      expect { delete_entry(demotion) }.to change(SeasonRoster, :count).by(-1) # 26 人に戻る

      expect(response).to have_http_status(:ok)
    end

    it "消すと後の日付が 30 人になる削除は止め、29 人に留まる削除は通る" do
      firsts = add_firsts(29)
      demotion = record(firsts.first, "second", Date.new(2026, 5, 5))
      later = add_player
      record(later, "first", Date.new(2026, 5, 10)) # 5/10 から 29 人に戻る

      expect { delete_entry(demotion) }.not_to change(SeasonRoster, :count) # 5/10 が 30 人

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["violations"].first).to include("date" => "2026-05-10", "kind" => "first_squad_max")

      SeasonRoster.find_by!(team_membership: later).destroy! # 5/10 の昇格が無ければ、抹消を取り消しても 29 人
      delete_entry(demotion)
      expect(response).to have_http_status(:ok)
    end

    # 4/1 昇格 → 4/10 降格 → (重複の降格) → 4/22 昇格。重複を畳むので降格日は最初の降格
    def cooldown_scenario(duplicate_demotion_on)
      add_firsts(25)
      player = add_player(first_since: start_day)
      real = record(player, "second", Date.new(2026, 4, 10))
      record(player, "second", duplicate_demotion_on) # 状態が変わらない重複
      record(player, "first", Date.new(2026, 4, 22))  # 4/10 の降格から 12 日 → 有効
      real
    end

    it "実際の降格の記録を消すと、残った重複の降格(4/20)が降格日になり、4/22 の昇格がクールダウンに掛かるので止める" do
      real = cooldown_scenario(Date.new(2026, 4, 20))

      expect { delete_entry(real) }.not_to change(SeasonRoster, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["violations"].first).to include("date" => "2026-04-22", "kind" => "cooldown")
    end

    it "残った降格が 4/12 なら 4/22 の昇格はちょうど 10 日後なので削除は通る" do
      real = cooldown_scenario(Date.new(2026, 4, 12))

      expect { delete_entry(real) }.to change(SeasonRoster, :count).by(-1)

      expect(response).to have_http_status(:ok)
    end

    # RC-API-02 / RC-INV-02（設計書 roster-correction §3.2）
    describe "放出と同時の降格" do
      def release_with_demotion(membership, on)
        release = create(:team_membership_change, team_membership: membership, season: season, kind: "release", effective_on: on)
        create(:season_roster, season: season, team_membership: membership, squad: "second", registered_on: on,
                               team_membership_change: release)
      end

      it "単独で消そうとすると 422（記録は残る）。応答は選手名と日付を含む" do
        firsts = add_firsts(26)
        demotion = release_with_demotion(firsts.first, Date.new(2026, 5, 5))

        expect { delete_entry(demotion) }.not_to change(SeasonRoster, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["violations"]).to eq([])
        expect(response.parsed_body["error"]).to eq(
          "#{firsts.first.player.name}の2026-05-05の降格は放出と同時の記録です。放出の記録を消すと一緒に消えます。"
        )
      end

      it "放出を伴わない同時点の降格（列が空）は今どおり消せる" do
        firsts = add_firsts(26)
        record(firsts.first, "second", Date.new(2026, 5, 5)) # 放出の記録の無い降格
        same_time = record(firsts.first, "second", Date.new(2026, 5, 5))

        expect { delete_entry(same_time) }.to change(SeasonRoster, :count).by(-1)

        expect(response).to have_http_status(:ok)
      end
    end

    # RC-INV-07（§4.8）: クールダウンは記録から導くので、降格を消すと数え直しも消える
    describe "降格を消した後のクールダウン" do
      def roster_entry_of(membership, date)
        get "/api/v1/teams/#{team.id}/roster", params: { target_date: date.to_s }
        response.parsed_body["roster"].find { |r| r["team_membership_id"] == membership.id }
      end

      it "5/1 昇格・5/10 降格。降格を消すと 5/12 に cooldown_until が空で squad は first" do
        add_firsts(25)
        player = add_player
        record(player, "first", Date.new(2026, 5, 1))
        demotion = record(player, "second", Date.new(2026, 5, 10))
        player.update!(squad: "second")
        expect(roster_entry_of(player, Date.new(2026, 5, 12))).to include("squad" => "second", "cooldown_until" => "2026-05-20")

        delete_entry(demotion)

        expect(response).to have_http_status(:ok)
        expect(roster_entry_of(player, Date.new(2026, 5, 12))).to include("squad" => "first", "cooldown_until" => nil)
      end

      it "降格を消さずに降格と同じ 5/10 で昇格を保存すると、一般ユーザーは 422（同日でも免除しない）" do
        add_firsts(25)
        player = add_player
        record(player, "first", Date.new(2026, 5, 1))
        record(player, "second", Date.new(2026, 5, 10))
        player.update!(squad: "second")

        expect do
          post "/api/v1/teams/#{team.id}/roster", params: { roster_updates: [ { team_membership_id: player.id, squad: "first" } ], target_date: "2026-05-10" }, as: :json
        end.not_to change(SeasonRoster, :count)

        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["error"]).to include("cooldown")
      end
    end

    it "他チームの記録は 404（消えない）" do
      add_firsts(26)
      other_team = create(:team, user: user)
      other_membership = create(:team_membership, team: other_team)
      other_season = create(:season, team: other_team)
      entry = create(:season_roster, season: other_season, team_membership: other_membership, squad: "first", registered_on: Date.new(2026, 5, 1))

      expect { delete_entry(entry) }.not_to change(SeasonRoster, :count)

      expect(response).to have_http_status(:not_found)
    end

    it "存在しない記録は 404" do
      delete "/api/v1/teams/#{team.id}/roster_entries/0"
      expect(response).to have_http_status(:not_found)
    end

    # Test Basis: context/thbig-dugout-permission-redesign.md PERM-021
    it "他のユーザーのチームの記録も消せる" do
      stranger_team = create(:team, user: create(:user))
      membership = create(:team_membership, team: stranger_team)
      entry = create(:season_roster, season: create(:season, team: stranger_team), team_membership: membership, squad: "second", registered_on: Date.new(2026, 5, 1))

      expect { delete_entry(entry, team_id: stranger_team.id) }.to change(SeasonRoster, :count).by(-1)

      expect(response).to have_http_status(:ok)
    end

    it "同じ記録の二重削除は、2 回目が 404" do
      firsts = add_firsts(26)
      demotion = record(firsts.first, "second", Date.new(2026, 5, 5))
      delete_entry(demotion)
      delete_entry(demotion)
      expect(response).to have_http_status(:not_found)
    end
  end

  context "コミッショナー" do
    include_context "authenticated commissioner"

    it "後の試合日が 24 人になる削除は、警告つきで消す" do
      firsts = add_firsts(24)
      promotion = record(add_player, "first", Date.new(2026, 5, 1))
      record(firsts.first, "second", Date.new(2026, 5, 5))

      expect { delete_entry(promotion) }.to change(SeasonRoster, :count).by(-1)

      expect(response).to have_http_status(:ok)
      warning = response.parsed_body["warnings"].find { |w| w["kind"] == "first_squad_min" }
      expect(warning).to include("type" => "commissioner_override", "date" => "2026-05-10")
    end
  end

  context "コミッショナー（放出と同時の降格）" do
    include_context "authenticated commissioner"

    it "コミッショナーでも単独では消せない（422・記録は残る）" do
      firsts = add_firsts(26)
      release = create(:team_membership_change, team_membership: firsts.first, season: season, kind: "release", effective_on: Date.new(2026, 5, 5))
      demotion = create(:season_roster, season: season, team_membership: firsts.first, squad: "second", registered_on: Date.new(2026, 5, 5),
                                        team_membership_change: release)

      expect { delete_entry(demotion) }.not_to change(SeasonRoster, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to include("放出と同時の記録です")
    end

    it "降格を消さずに降格と同じ 5/10 で昇格を保存しても、コミッショナーも 422（同日の戻しは免除しない）" do
      add_firsts(25)
      player = add_player
      record(player, "first", Date.new(2026, 5, 1))
      record(player, "second", Date.new(2026, 5, 10))
      player.update!(squad: "second")

      post "/api/v1/teams/#{team.id}/roster", params: { roster_updates: [ { team_membership_id: player.id, squad: "first" } ], target_date: "2026-05-10" }, as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body["error"]).to include("cooldown")
    end
  end

  context "未ログイン" do
    it "401（消えない）" do
      firsts = add_firsts(26)
      demotion = record(firsts.first, "second", Date.new(2026, 5, 5))
      expect { delete_entry(demotion) }.not_to change(SeasonRoster, :count)
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
