require "rails_helper"

# Test Basis: context/thbig-dugout-permission-redesign.md §3.1 PERM-INV-03・§4.2・§9.1。
# 登録（PERM-020）・契約（PERM-024）・2 つの取り消し（PERM-021・028）の同じ違反が、
# 一般×自チームと一般×他チームで 422、運営で警告つきの 200 になる。
RSpec.describe "PERM-INV-03: 検査の緩和は運営かどうかだけで決まる", type: :request do
  let(:team) { create(:team) }
  let(:cost) { create(:cost, end_date: nil) }
  let(:season) { create(:season, team: team) }
  let(:start_day) { Date.new(2026, 4, 1) }

  around { |example| I18n.with_locale(:ja) { example.run } }

  before do
    [ "2026-04-01", "2026-05-10", "2026-05-20" ].each do |date|
      create(:season_schedule, season: season, date: date, date_type: "game_day")
    end
    pin_current_date(season, Date.new(2026, 5, 15))
  end

  def add_player(first: false)
    player = create(:player)
    create(:cost_player, cost: cost, player: player, normal_cost: 4)
    create(:team_membership, team: team, player: player, selected_cost_type: "normal_cost",
                             squad: first ? "first" : "second", first_since: first ? start_day : nil)
  end

  def add_firsts(count)
    Array.new(count) { add_player(first: true) }
  end

  def record(membership, squad, on)
    create(:season_roster, season: season, team_membership: membership, squad: squad, registered_on: on)
  end

  def base
    "/api/v1/teams/#{team.id}"
  end

  shared_examples "運営だけが越えられる検査" do
    %i[owner director coach other_team_user no_team_user].each do |kind|
      it "#{kind}: 422 で何も変わらない" do
        prepare
        login_as(actor(kind, team))

        expect { perform }.not_to change { [ SeasonRoster.count, TeamMembershipChange.count ] }

        expect(response).to have_http_status(:unprocessable_content), response.body
        expect(response.parsed_body["violations"].pluck("kind")).to include(violation_kind)
      end
    end

    it "commissioner: 警告つきの 200" do
      prepare
      login_as(actor(:commissioner, team))

      perform

      expect(response).to have_http_status(:ok), response.body
      expect(response.parsed_body["warnings"]).to be_present
    end
  end

  describe "PERM-020 登録: 1軍が 30 人になる昇格" do
    let(:violation_kind) { "first_squad_max" }

    def prepare
      add_firsts(29)
      @extra = add_player
    end

    def perform
      post "#{base}/roster", params: { roster_updates: [ { team_membership_id: @extra.id, squad: "first" } ], target_date: "2026-05-10" }, as: :json
    end

    it_behaves_like "運営だけが越えられる検査"
  end

  describe "PERM-024 契約: 放出で 1軍が 24 人になる保存" do
    let(:violation_kind) { "first_squad_min" }

    def prepare = (@rest = add_firsts(25).drop(1))

    def perform
      players = @rest.map { |m| { player_id: m.player_id, selected_cost_type: "normal_cost", excluded_from_team_total: false, display_name: nil } }
      post "#{base}/team_players", params: { players: players, cost_list_id: cost.id }, as: :json
    end

    it_behaves_like "運営だけが越えられる検査"
  end

  describe "PERM-021 登録の取り消し: 後の試合日が 24 人になる削除" do
    let(:violation_kind) { "first_squad_min" }

    def prepare
      firsts = add_firsts(24)
      @entry = record(add_player, "first", Date.new(2026, 5, 1))
      record(firsts.first, "second", Date.new(2026, 5, 5))
    end

    def perform = delete("#{base}/roster_entries/#{@entry.id}")

    it_behaves_like "運営だけが越えられる検査"
  end

  describe "PERM-028 契約の取り消し: 1軍コストが 121 になる削除" do
    let(:violation_kind) { "first_squad_cost" }

    def prepare
      add_firsts(27)
      member = add_player(first: true)
      member.player.cost_players.find_by!(cost: cost).update!(normal_cost: 13, relief_only_cost: 3)
      create(:team_membership_change, team_membership: member, season: season, kind: "join", effective_on: start_day, selected_cost_type: "normal_cost")
      @change = create(:team_membership_change, team_membership: member, season: season, kind: "contract",
                                                effective_on: Date.new(2026, 5, 5), selected_cost_type: "relief_only_cost")
      member.update_columns(selected_cost_type: "relief_only_cost")
    end

    def perform = delete("#{base}/team_membership_changes/#{@change.id}")

    it_behaves_like "運営だけが越えられる検査"
  end
end
