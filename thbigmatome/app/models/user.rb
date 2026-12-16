class User < ApplicationRecord
  has_secure_password
  validates :name, presence: true, uniqueness: true
  validates :display_name, presence: true
  # 8 文字以上。password は作成・変更・リセットで値を渡した時にしか入らない（nil）ので、既存ユーザーのログインや他の項目の更新は止まらない
  validates :password, length: { minimum: 8 }, allow_nil: true

  enum :role, { player: 0, commissioner: 1 }

  has_many :teams, foreign_key: :user_id, dependent: :nullify
end
