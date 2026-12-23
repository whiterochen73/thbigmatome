# 権限の再編の spec 共通（cmd_3026。context/thbig-dugout-permission-redesign.md §9.1）。
# 人の軸は、自チーム（所有・監督・コーチ）・他チーム・チーム無し・運営。
module PermissionActorsHelper
  OWN_ACTORS = %i[owner director coach].freeze
  OUTSIDER_ACTORS = %i[other_team_user no_team_user].freeze

  def login_as(user)
    post "/api/v1/auth/login", params: { name: user.name, password: "password123" }, as: :json
  end

  # user にひも付く監督（managers.user_id）
  def manager_for(user)
    Manager.find_by(user_id: user.id.to_s) || create(:manager, user_id: user.id.to_s)
  end

  def actor(kind, team)
    return create(:user, :commissioner) if kind == :commissioner

    create(:user).tap do |user|
      case kind
      when :owner then team.update!(user: user)
      when :director, :coach then create(:team_manager, team: team, manager: manager_for(user), role: kind)
      when :other_team_user then create(:team, user: user)
      when :no_team_user then manager_for(user)
      end
    end
  end
end

RSpec.configure { |config| config.include PermissionActorsHelper, type: :request }
