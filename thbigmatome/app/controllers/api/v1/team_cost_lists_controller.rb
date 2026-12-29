# GET /teams/:team_id/cost_list?target_date=YYYY-MM-DD
# これから作る行（画面で足す選手）を数えるコスト表の版を返す（cmd_3000 §3.3）。
# シーズンありは日付（省略は現在日）の日程の行の版、シーズンなしは今の時刻を作成日とした版。版が 1 つも無ければ { cost_list: null }。
# normal_contract は、その日付で通常契約を選べるか。保存の検査（TeamMembershipWriter#validate_contract!）と同じく日程の行のルールで決め、
# 契約を検査しないシーズンなしは true（cmd_3108）。
class Api::V1::TeamCostListsController < Api::V1::BaseController
  include TeamLoadable

  before_action :load_team!

  def show
    team = Team.find(params[:team_id])
    date = params[:target_date].present? ? Date.parse(params[:target_date]) : nil
    cost = CostVersionResolver.new.for_membership(team: team, created_at: nil, date: date)

    season = team.season
    normal_contract = season.nil? || season.rule_set_on(date || season.current_date).normal_contract

    render json: { cost_list: cost && CostSerializer.new(cost).as_json, normal_contract: normal_contract }
  rescue Date::Error
    render json: { error: "Invalid date format" }, status: :bad_request
  end
end
