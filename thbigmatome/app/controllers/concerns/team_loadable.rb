# URL の team_id のチームがあることだけを確かめる（チームは問わない API 用）。
module TeamLoadable
  extend ActiveSupport::Concern

  private

  def load_team!
    @team = Team.find_by(id: params[:team_id])
    render json: { errors: [ "Team not found" ] }, status: :not_found unless @team
  end
end
