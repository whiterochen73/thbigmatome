require "rails_helper"

# 「要中10日」の投手の登板間隔（cmd_3048 / subtask_3048a）。
#
# Test Basis:
#   - rulebook 08 §8.3.5「先発でもリリーフでも、前の登板から中10日あけないと登板できない」（AMB-62・Operator 2026-12-24）
#   - 中10日の数え方は §8.6 の中10日リセットと同じ（実日数差。離脱期間は引かない。AMB-04 追補）
RSpec.describe "要中10日の投手の登板間隔", type: :request do
  include_context "authenticated user"

  let(:team) { create(:team, user: user) }
  let!(:season) { create(:season, team: team) }
  let(:competition) { create(:competition) }
  let(:ability) { AbilityDefinition.find_or_create_by!(name: "要中10日") }
  let(:card) do
    create(:player_card, card_type: "pitcher", starter_stamina: 6, relief_stamina: 2).tap do |c|
      PlayerCardAbility.create!(player_card: c, ability_definition: ability)
    end
  end
  let(:membership) { create(:team_membership, team: team, player: card.player, player_card: card, first_since: Date.new(2026, 1, 1)) }
  let(:last_date) { Date.new(2026, 4, 1) }

  def pitched(role: "starter", date: last_date, member: membership)
    game = create(:game, competition: competition, home_team: team, visitor_team: create(:team))
    create(:pitcher_game_state, pitcher: member.player, team: team, competition: competition, game: game,
                                role: role, schedule_date: date.to_s, result_category: "normal")
  end

  def summary(date, member: membership)
    member
    get "/api/v1/teams/#{team.id}/pitcher_game_states/fatigue_summary", params: { date: date.to_s }
    response.parsed_body.find { |e| e["player_id"] == member.player_id }
  end

  def statuses(entry) = [ entry.dig("as_starter", "status"), entry.dig("as_reliever", "status") ]

  # 中9日は last_date + 10、中10日は last_date + 11
  %w[starter reliever opener].each do |role|
    it "前回が#{role}: 中9日は先発もリリーフも不可・中10日は全快" do
      pitched(role: role)

      short = summary(last_date + 10)
      expect(statuses(short)).to eq(%w[unavailable unavailable])
      expect(short.dig("as_starter", "notes")).to eq([ "ten_days_rest" ])
      expect(short["is_unavailable"]).to be(true)
      expect(short["projected_status"]).to eq("unavailable")

      expect(statuses(summary(last_date + 11))).to eq(%w[full full])
    end
  end

  it "今シーズン初登板なら制限なし" do
    expect(statuses(summary(last_date))).to eq(%w[full full])
  end

  it "負傷離脱があっても中10日は実日数差で数える" do
    pitched
    create(:player_absence, :injury, team_membership: membership, season: season, start_date: last_date + 1, duration: 8, duration_unit: "days")

    expect(statuses(summary(last_date + 11))).to eq(%w[full full])
    expect(statuses(summary(last_date + 10))).to eq(%w[unavailable unavailable])
  end

  it "要中10日の無い投手には影響しない" do
    plain = create(:player_card, card_type: "pitcher", starter_stamina: 6, relief_stamina: 2)
    member = create(:team_membership, team: team, player: plain.player, player_card: plain, first_since: Date.new(2026, 1, 1))
    pitched(member: member)

    expect(statuses(summary(last_date + 10, member: member))).to eq(%w[full full])
  end

  describe "先発の試合前疲労P（登板の記録）" do
    def fatigue(date)
      PitcherStarterFatigue.call(team_id: team.id, pitcher_id: membership.player_id, schedule_date: date.to_s)
    end

    it "中9日は判定保留（ten_days_rest）・中10日はカード値" do
      pitched
      expect(fatigue(last_date + 10).pending).to eq(:ten_days_rest)
      expect(fatigue(last_date + 11).fatigue_p).to eq(6)
    end

    it "前回がリリーフでも同じ" do
      pitched(role: "reliever")
      expect(fatigue(last_date + 10).pending).to eq(:ten_days_rest)
    end

    # 記録は止めない。先発は疲労P を求めず（保存値は nil）、区分が疲労P に依る時（敗戦）は判定保留の警告を返す。
    # 中2日以内の先発（rest_too_short）と同じ扱い
    def record(role:, innings:, date: last_date + 10)
      post "/api/v1/pitcher_appearances", params: { pitcher_appearance: {
        pitcher_id: membership.player_id, team_id: team.id, competition_id: competition.id, role: role,
        innings_pitched: innings, schedule_date: date.to_s, game_result: "lose"
      } }, as: :json
      response.parsed_body
    end

    it "中9日の先発を記録すると、保存はして判定保留の警告を返す（既存の登板不可と同じ）" do
      pitched
      body = record(role: "starter", innings: 6)

      expect(response).to have_http_status(:created)
      expect(body.dig("pitcher_appearance", "result_category")).to be_nil
      expect(body.dig("pitcher_appearance", "fatigue_p_used")).to be_nil
      expect(body["warnings"].join).to include("要中10日")
    end

    # 既存の登板不可（AMB-22・41）もリリーフの保存では何も出さない
    it "中9日のリリーフの記録は、警告なしで保存する（既存の登板不可と同じ）" do
      pitched
      body = record(role: "reliever", innings: 1)

      expect(response).to have_http_status(:created)
      expect(body["warnings"].join).not_to include("要中10日")
    end
  end
end
