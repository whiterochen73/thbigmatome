class User < ApplicationRecord
  has_secure_password
  validates :name, presence: true, uniqueness: true
  validates :display_name, presence: true
  # 8 文字以上。password は作成・変更・リセットで値を渡した時にしか入らない（nil）ので、既存ユーザーのログインや他の項目の更新は止まらない
  validates :password, length: { minimum: 8 }, allow_nil: true

  enum :role, { player: 0, commissioner: 1 }

  has_many :teams, foreign_key: :user_id, dependent: :nullify

  # 稼働中のチームは 1 人 2 つまで（追加の上限）
  ACTIVE_TEAM_LIMIT = 2

  # ひも付く監督（managers.user_id は文字列。一意の制約が無いので、重なれば id の小さい方）
  def linked_manager
    Manager.where(user_id: id.to_s).order(:id).first
  end

  # 担当チーム: 所有（teams.user_id）か、ひも付く監督が監督・コーチのチーム
  def own_teams
    owned_or_managed_teams(TeamManager.roles.keys)
  end

  # 追加の上限: 稼働中の、所有か監督のチーム（コーチは数えない。所有と監督が重なれば 1 つ）
  def at_team_limit?
    owned_or_managed_teams(:director).where(is_active: true).count >= ACTIVE_TEAM_LIMIT
  end

  def can_add_team?
    commissioner? || (!linked_manager.nil? && !at_team_limit?)
  end

  private

  def owned_or_managed_teams(roles)
    manager = linked_manager
    managed = manager ? TeamManager.where(manager_id: manager.id, role: roles).select(:team_id) : []
    Team.where(user_id: id).or(Team.where(id: managed))
  end
end
