require "rails_helper"

# Test Basis: cmd_2006 subtask_2006b。設計 context/thbig-dugout-stadium-selection-design.md §3.2（API）・§3.5（リクエストの検査）
RSpec.describe "試合日の球場の選択（GET・PUT /api/v1/game/:id）", type: :request, pitcher_fatigue: true do
  include_context "authenticated user"

  let(:team_and_season) { create_team_with_season }
  let(:season) { team_and_season[1] }
  let!(:schedule) { create_schedule(season, "2026-06-10") }

  def put_game(params)
    put "/api/v1/game/#{schedule.id}", params: params, as: :json
  end

  describe "GET" do
    it "stadium_choices を 17 件、yml の順で返す" do
      get "/api/v1/game/#{schedule.id}"
      choices = response.parsed_body["stadium_choices"]
      expect(choices.size).to eq(17)
      expect(choices.map { |c| c["code"] }).to eq(GameStadium.codes)
      expect(choices.first).to eq("code" => "tokyo_dome", "name" => "東京ドーム", "kind" => "home")
      expect(choices.last).to eq("code" => "local", "name" => "地方球場", "kind" => "local")
    end

    it "既存の行は stadium_code・local_stadium_name が nil、stadium（元の文字列）はそのまま返る" do
      schedule.update_columns(stadium: "甲子園")
      get "/api/v1/game/#{schedule.id}"
      expect(response.parsed_body).to include("stadium" => "甲子園", "stadium_code" => nil, "local_stadium_name" => nil)
    end
  end

  describe "PUT" do
    it "コードと地方球場名が保存され、GET が同じ値を返す" do
      put_game(stadium_code: "local", local_stadium_name: "牛久")
      expect(response).to have_http_status(:ok)
      expect(schedule.reload).to have_attributes(stadium_code: "local", local_stadium_name: "牛久")

      get "/api/v1/game/#{schedule.id}"
      expect(response.parsed_body).to include("stadium_code" => "local", "local_stadium_name" => "牛久")
    end

    it "地方球場以外を選んで名前を null で送ると、名前は残らない" do
      put_game(stadium_code: "local", local_stadium_name: "牛久")
      put_game(stadium_code: "koshien", local_stadium_name: nil)
      expect(response).to have_http_status(:ok)
      expect(schedule.reload).to have_attributes(stadium_code: "koshien", local_stadium_name: nil)
    end

    it "地方球場以外を選んで名前も送ると 422（コードも保存しない）" do
      put_game(stadium_code: "koshien", local_stadium_name: "牛久")
      expect(response).to have_http_status(:unprocessable_content)
      expect(schedule.reload).to have_attributes(stadium_code: nil, local_stadium_name: nil)
    end

    it "不正なコードは 422 で、保存済みの値は変わらない" do
      put_game(stadium_code: "gensokyo")
      put_game(stadium_code: "nowhere")
      expect(response).to have_http_status(:unprocessable_content)
      expect(schedule.reload.stadium_code).to eq("gensokyo")
    end

    it "空文字は nil として保存される（選択を外せる）" do
      put_game(stadium_code: "gensokyo")
      put_game(stadium_code: "")
      expect(response).to have_http_status(:ok)
      expect(schedule.reload.stadium_code).to be_nil
    end

    it "51 文字の地方球場名は 422" do
      put_game(stadium_code: "local", local_stadium_name: "あ" * 51)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it "PUT の stadium（自由記述）は無視され、元の文字列は変わらない" do
      schedule.update_columns(stadium: "元の記録")
      put_game(stadium: "書き換え", stadium_code: "koshien")
      expect(response).to have_http_status(:ok)
      expect(schedule.reload).to have_attributes(stadium: "元の記録", stadium_code: "koshien")
    end

    it "球場に触れない保存では、球場の値は変わらない（得点だけを送る）" do
      put_game(stadium_code: "local", local_stadium_name: "牛久")
      put_game(score: 3, opponent_score: 1)
      expect(schedule.reload).to have_attributes(stadium_code: "local", local_stadium_name: "牛久", score: 3)
    end
  end
end
