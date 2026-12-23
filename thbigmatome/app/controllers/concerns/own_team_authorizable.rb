# 自分のチームと運営だけが通る判定。試合の記録など、ログインした人なら誰でも使える API には付けない。
module OwnTeamAuthorizable
  extend ActiveSupport::Concern

  private

  def authorize_own_team!
    team_id = params[:team_id].presence || params[:id]
    team = Team.find_by(id: team_id)
    unless team
      render json: { errors: [ "Team not found" ] }, status: :not_found
      return
    end
    return if current_user.commissioner?
    return if current_user.own_teams.exists?(team.id)

    render json: { errors: [ "Forbidden" ] }, status: :forbidden
  end
end
