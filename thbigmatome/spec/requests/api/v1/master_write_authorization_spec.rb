require "rails_helper"

# マスタ 7 つの書き込みはコミッショナー限定（cmd_2025）。読み取りは全ユーザーに開く。
RSpec.describe "マスタの書き込み権限", type: :request do
  def login(user)
    post "/api/v1/auth/login", params: { name: user.name, password: "password123" }, as: :json
  end

  shared_examples "書き込みはコミッショナーだけ" do
    context "コミッショナーでないユーザー" do
      before { login(create(:user)) }

      it "403 を返し、データを変えない" do
        expect { send_request }.not_to change { state_signature }
        expect(response).to have_http_status(:forbidden)
      end
    end

    context "コミッショナー" do
      before { login(create(:user, :commissioner)) }

      it "従来どおり通る" do
        send_request
        expect(response).to have_http_status(success_status)
      end
    end

    context "未ログイン" do
      it "401 を返す" do
        send_request
        expect(response).to have_http_status(:unauthorized)
      end
    end
  end

  describe "players" do
    let!(:player) { create(:player) }
    let(:state_signature) { [ Player.count, player.reload.name ] }

    describe "POST create" do
      let(:success_status) { :created }
      let(:state_signature) { Player.count }
      def send_request = post("/api/v1/players", params: { player: { name: "新選手", number: "99", short_name: "新", series: "x" } }, as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    describe "PATCH update" do
      let(:success_status) { :ok }
      def send_request = patch("/api/v1/players/#{player.id}", params: { player: { name: "改名" } }, as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    describe "DELETE destroy" do
      let(:success_status) { :no_content }
      let(:state_signature) { Player.count }
      def send_request = delete("/api/v1/players/#{player.id}", as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    it "読み取りは一般ユーザーにも開く" do
      login(create(:user))
      get "/api/v1/players", as: :json
      expect(response).to have_http_status(:ok)
      get "/api/v1/players/#{player.id}", as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe "costs" do
    let!(:cost) { create(:cost) }
    let(:state_signature) { [ Cost.count, cost.reload.name ] }

    describe "POST create" do
      let(:success_status) { :created }
      let(:state_signature) { Cost.count }
      def send_request = post("/api/v1/costs", params: { cost: { name: "新コスト", start_date: "2027-01-01", end_date: "2027-12-31" } }, as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    describe "PATCH update" do
      let(:success_status) { :ok }
      def send_request = patch("/api/v1/costs/#{cost.id}", params: { cost: { name: "改名" } }, as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    describe "DELETE destroy" do
      let(:success_status) { :no_content }
      let(:state_signature) { Cost.count }
      def send_request = delete("/api/v1/costs/#{cost.id}", as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    describe "POST duplicate" do
      let(:success_status) { :created }
      let(:state_signature) { Cost.count }
      def send_request = post("/api/v1/costs/#{cost.id}/duplicate", as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    it "読み取りは一般ユーザーにも開く" do
      login(create(:user))
      get "/api/v1/costs", as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe "cost_assignments" do
    let!(:cost) { create(:cost) }
    let!(:player) { create(:player) }
    let(:state_signature) { CostPlayer.count }
    let(:success_status) { :no_content }

    describe "POST create" do
      def send_request
        post("/api/v1/cost_assignments",
             params: { assignments: { cost_id: cost.id, players: [ { player_id: player.id, normal_cost: 5 } ] } }, as: :json)
      end
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    it "読み取りは一般ユーザーにも開く" do
      login(create(:user))
      get "/api/v1/cost_assignments", params: { cost_id: cost.id }
      expect(response).to have_http_status(:ok)
    end
  end

  describe "schedules" do
    let!(:schedule) { Schedule.create!(name: "マスタ", start_date: "2027-03-01", end_date: "2027-10-31") }
    let(:state_signature) { [ Schedule.count, schedule.reload.name ] }

    describe "POST create" do
      let(:success_status) { :created }
      let(:state_signature) { Schedule.count }
      def send_request = post("/api/v1/schedules", params: { schedule: { name: "新日程", start_date: "2027-03-01", end_date: "2027-10-31", effective_date: "2027-01-01", rules_year: 2027 } }, as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    describe "PATCH update" do
      let(:success_status) { :ok }
      def send_request = patch("/api/v1/schedules/#{schedule.id}", params: { schedule: { name: "改名" } }, as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    describe "DELETE destroy" do
      let(:success_status) { :no_content }
      let(:state_signature) { Schedule.count }
      def send_request = delete("/api/v1/schedules/#{schedule.id}", as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    it "読み取りは一般ユーザーにも開く" do
      login(create(:user))
      get "/api/v1/schedules", as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe "schedule_details" do
    let!(:schedule) { Schedule.create!(name: "マスタ", start_date: "2027-03-01", end_date: "2027-10-31") }
    let(:state_signature) { ScheduleDetail.count }
    let(:success_status) { :ok }

    describe "POST upsert_all" do
      def send_request
        post("/api/v1/schedules/#{schedule.id}/schedule_details/upsert_all",
             params: { schedule_details: [ { date: "2027-04-01", date_type: "game_day", schedule_id: schedule.id, priority: 1 } ] }, as: :json)
      end
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    it "読み取りは一般ユーザーにも開く" do
      login(create(:user))
      get "/api/v1/schedules/#{schedule.id}/schedule_details", as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe "biorhythms" do
    let!(:biorhythm) { Biorhythm.create!(name: "立春", kind: "sekki", calendar_year: 2027, start_date: "2027-02-04", end_date: "2027-02-18") }
    let(:state_signature) { [ Biorhythm.count, biorhythm.reload.name ] }

    describe "POST create" do
      let(:success_status) { :created }
      let(:state_signature) { Biorhythm.count }
      def send_request = post("/api/v1/biorhythms", params: { biorhythm: { name: "雨水", kind: "sekki", calendar_year: 2027, start_date: "2027-02-19", end_date: "2027-03-05" } }, as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    describe "PATCH update" do
      let(:success_status) { :ok }
      def send_request = patch("/api/v1/biorhythms/#{biorhythm.id}", params: { biorhythm: { end_date: "2027-02-17" } }, as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    describe "DELETE destroy" do
      let(:success_status) { :no_content }
      let(:state_signature) { Biorhythm.count }
      def send_request = delete("/api/v1/biorhythms/#{biorhythm.id}", as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    it "読み取りは一般ユーザーにも開く" do
      login(create(:user))
      get "/api/v1/biorhythms", as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe "player_cards" do
    let!(:card) { create(:player_card) }
    let(:state_signature) { card.reload.speed }
    let(:success_status) { :ok }

    describe "PATCH update" do
      def send_request = patch("/api/v1/player_cards/#{card.id}", params: { player_card: { speed: (card.speed.to_i + 1) } }, as: :json)
      it_behaves_like "書き込みはコミッショナーだけ"
    end

    it "読み取りは一般ユーザーにも開く" do
      login(create(:user))
      get "/api/v1/player_cards", as: :json
      expect(response).to have_http_status(:ok)
      get "/api/v1/player_cards/#{card.id}", as: :json
      expect(response).to have_http_status(:ok)
    end
  end
end
