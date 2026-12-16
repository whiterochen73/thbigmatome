require "rails_helper"

# Test Basis: context/thbig-dugout-biorhythm-display-design.md §6 段 1「設定画面の一覧に種別と暦の列」。
#   biorhythms に kind・calendar_year（NOT NULL）を足したので、設定画面からの追加・変更が壊れないこと（暦の年は開始日の年を既定にする）
RSpec.describe "Api::V1::Biorhythms", type: :request do
  include_context "authenticated user"

  def make(**o) = Biorhythm.create!({ name: "清明", kind: "sekki", calendar_year: 2016, start_date: "2016-04-04", end_date: "2016-04-20" }.merge(o))

  describe "GET /api/v1/biorhythms" do
    it "kind と calendar_year を返す。暦・開始日の順" do
      make(name: "穀雨", start_date: "2016-04-21", end_date: "2016-05-04")
      make(name: "春の土用", kind: "doyo", start_date: "2016-04-17", end_date: "2016-05-04")
      make(name: "清明", calendar_year: 2026, start_date: "2026-04-05", end_date: "2026-04-19")
      get "/api/v1/biorhythms", as: :json
      expect(response).to have_http_status(:ok)
      json = response.parsed_body
      expect(json.map { |r| [ r["calendar_year"], r["kind"], r["name"] ] }).to eq([
        [ 2016, "doyo", "春の土用" ], [ 2016, "sekki", "穀雨" ], [ 2026, "sekki", "清明" ]
      ])
    end
  end

  describe "POST /api/v1/biorhythms" do
    include_context "authenticated commissioner"
    it "kind と calendar_year を付けて作れる" do
      post "/api/v1/biorhythms", params: { biorhythm: { name: "清明", kind: "sekki", calendar_year: 2016, start_date: "2016-04-04", end_date: "2016-04-20" } }, as: :json
      expect(response).to have_http_status(:created)
      expect(Biorhythm.last).to have_attributes(kind: "sekki", calendar_year: 2016)
    end

    it "calendar_year を省くと開始日の年になる。kind を省くと名前から決める（…土用は doyo、ほかは sekki）" do
      post "/api/v1/biorhythms", params: { biorhythm: { name: "秋の土用", start_date: "2026-10-20", end_date: "2026-11-06" } }, as: :json
      expect(response).to have_http_status(:created)
      expect(Biorhythm.last).to have_attributes(kind: "doyo", calendar_year: 2026)
    end

    it "不正な kind・同じ暦の重複・期間の重なりは 422" do
      make
      post "/api/v1/biorhythms", params: { biorhythm: { name: "穀雨", kind: "season", start_date: "2016-04-21", end_date: "2016-05-04" } }, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      post "/api/v1/biorhythms", params: { biorhythm: { name: "清明", kind: "sekki", start_date: "2016-05-01", end_date: "2016-05-02" } }, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      post "/api/v1/biorhythms", params: { biorhythm: { name: "穀雨", kind: "sekki", start_date: "2016-04-20", end_date: "2016-05-04" } }, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(Biorhythm.count).to eq(1)
    end
  end

  describe "PATCH /api/v1/biorhythms/:id" do
    include_context "authenticated commissioner"
    it "日付と種別・暦を変えられる" do
      b = make
      patch "/api/v1/biorhythms/#{b.id}", params: { biorhythm: { end_date: "2016-04-19", calendar_year: 2016 } }, as: :json
      expect(response).to have_http_status(:ok)
      expect(b.reload.end_date).to eq(Date.new(2016, 4, 19))
    end
  end
end
