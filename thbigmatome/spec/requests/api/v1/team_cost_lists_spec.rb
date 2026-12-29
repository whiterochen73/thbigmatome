require "rails_helper"

# Test Basis: context/thbig-dugout-cost-version-impl-design.md §3.3（GET /teams/:team_id/cost_list）・CV-R05・C-13。
RSpec.describe "Api::V1::TeamCostLists", type: :request do
  include_context "authenticated user"

  let(:team) { create(:team, user: user) }
  let!(:versions) { create_cost_versions }
  let(:old_cost) { versions[0] }
  let(:new_cost) { versions[1] }

  def get_cost_list(**params)
    get "/api/v1/teams/#{team.id}/cost_list", params: params
    response.parsed_body
  end

  context "シーズンのあるチーム" do
    let!(:season) { build_cost_version_season(team) }

    it "CV-R05: target_date の日程の行の版を返す（5/1 は旧版、5/2 は新版）" do
      expect(get_cost_list(target_date: CostVersionHelper::LEGACY_DAY.to_s)["cost_list"]).to include("id" => old_cost.id, "rules_year" => nil, "name" => "旧版")
      body = get_cost_list(target_date: CostVersionHelper::RULES27_DAY.to_s)["cost_list"]
      expect(body).to include("id" => new_cost.id, "rules_year" => 2027, "start_date" => CostVersionHelper::NEW_COST_START.to_s, "end_date" => nil, "name" => "新版")
    end

    it "CV-R05: 日付を省くとシーズンの現在日の版" do
      pin_current_date(season, CostVersionHelper::RULES27_DAY)

      expect(get_cost_list["cost_list"]["id"]).to eq(new_cost.id)
    end

    it "CV-R06: 日程の行が無い日付は旧版（legacy）" do
      expect(get_cost_list(target_date: "2030-01-01")["cost_list"]["id"]).to eq(old_cost.id)
    end

    it "不正な日付は 400" do
      get "/api/v1/teams/#{team.id}/cost_list", params: { target_date: "not-a-date" }

      expect(response).to have_http_status(:bad_request)
    end
  end

  context "シーズンの無いチーム" do
    it "CV-R05: 今の時刻を作成日とした版（これから作る行の版。境の両側）" do
      travel_to(CostVersionHelper::JST_BOUNDARY_UTC - 1) { expect(get_cost_list["cost_list"]["id"]).to eq(old_cost.id) }
      travel_to(CostVersionHelper::JST_BOUNDARY_UTC) { expect(get_cost_list["cost_list"]["id"]).to eq(new_cost.id) }
    end
  end

  it "CV-INV07: 版が 1 つも無ければ cost_list は null" do
    Cost.destroy_all

    expect(get_cost_list).to eq("cost_list" => nil, "normal_contract" => true)
  end

  # Test Basis: context/thbig-dugout-permission-redesign.md PERM-025
  it "他人のチームの版も読める" do
    other = create(:team)

    get "/api/v1/teams/#{other.id}/cost_list", as: :json

    expect(response).to have_http_status(:ok)
  end

  it "未ログインは 401" do
    post "/api/v1/auth/logout", as: :json
    get "/api/v1/teams/#{team.id}/cost_list", as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
