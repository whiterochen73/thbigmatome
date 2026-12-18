require "rails_helper"

# Test Basis: context/thbig-dugout-2027-prep-design.md Y27-INV01 / INV02 / INV04 / INV05 / INV21 / E06 / R01 / R02 / §7.2 / §8.1
RSpec.describe "ルールの年（サーバー）", type: :request do
  describe "POST /api/v1/seasons が日程マスタの rules_year を写す" do
    include_context "authenticated commissioner"
    let(:team) { create(:team, team_type: "normal") }

    def master(rules_year)
      s = Schedule.create!(name: "日程", start_date: Date.new(2027, 4, 1), end_date: Date.new(2027, 4, 2),
                           effective_date: Date.new(2027, 1, 1), rules_year: rules_year)
      s.schedule_details.create!(date: Date.new(2027, 4, 1), date_type: "game_day")
      s.schedule_details.create!(date: Date.new(2027, 4, 2), date_type: "game_day")
      s
    end

    it "マスタが null なら全行 null" do
      post "/api/v1/seasons", params: { team_id: team.id, schedule_id: master(nil).id }, as: :json
      expect(response).to have_http_status(:created)
      expect(Season.find_by!(team_id: team.id).season_schedules.pluck(:rules_year)).to eq([ nil, nil ])
    end

    it "マスタが 2027 なら全行 2027" do
      post "/api/v1/seasons", params: { team_id: team.id, schedule_id: master(2027).id }, as: :json
      expect(response).to have_http_status(:created)
      expect(Season.find_by!(team_id: team.id).season_schedules.pluck(:rules_year)).to eq([ 2027, 2027 ])
    end

    it "マスタを後から変えても作成済みの行は変わらない" do
      m = master(2027)
      post "/api/v1/seasons", params: { team_id: team.id, schedule_id: m.id }, as: :json
      m.update!(rules_year: nil)
      expect(Season.find_by!(team_id: team.id).season_schedules.pluck(:rules_year)).to eq([ 2027, 2027 ])
    end
  end

  describe "POST/PUT /api/v1/schedules の permit（Y27-H2 のうち API のみ）" do
    include_context "authenticated commissioner"

    it "create で rules_year を受け取る" do
      post "/api/v1/schedules", params: { schedule: { name: "S", rules_year: 2027 } }, as: :json
      expect(response).to have_http_status(:created)
      expect(Schedule.last.rules_year).to eq(2027)
    end

    it "update で変えられ、未知の年は 422" do
      s = Schedule.create!(name: "S")
      put "/api/v1/schedules/#{s.id}", params: { schedule: { rules_year: 2027 } }, as: :json
      expect(response).to have_http_status(:ok)
      expect(s.reload.rules_year).to eq(2027)
      put "/api/v1/schedules/#{s.id}", params: { schedule: { rules_year: 2030 } }, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(s.reload.rules_year).to eq(2027)
    end
  end

  describe "GET /api/v1/game/:id の rule_set" do
    include_context "authenticated user"
    let(:season) { create(:season) }

    it "legacy の行の rule_set は year null・上限は最新の年の値 70（Y27-P2）。dh_always は返さない（DH-R08）" do
      ss = create(:season_schedule, season: season, rules_year: nil)
      get "/api/v1/game/#{ss.id}", as: :json
      expect(response.parsed_body["rule_set"]).to eq({ "year" => nil, "field_cost_limit" => 70 })
    end

    it "2027 の行の rule_set は year 2027・上限 70" do
      ss = create(:season_schedule, season: season, rules_year: 2027)
      get "/api/v1/game/#{ss.id}", as: :json
      expect(response.parsed_body["rule_set"]).to eq({ "year" => 2027, "field_cost_limit" => 70 })
    end
  end

  describe "PUT /api/v1/game/:id" do
    include_context "authenticated user"
    let(:season) { create(:season) }

    it "rules_year は PUT で変えられない（Y27-INV02）" do
      ss = create(:season_schedule, season: season, rules_year: nil)
      put "/api/v1/game/#{ss.id}", params: { rules_year: 2027 }, as: :json
      expect(ss.reload.rules_year).to be_nil
    end
  end
end
