class Schedule < ApplicationRecord
  has_many :schedule_details, dependent: :destroy

  # ルールの年の印（Y27-E04）。null は 2026 まで。seasons#create が日程の行へ写す
  validates :rules_year, inclusion: { in: ->(_) { RuleSet.years } }, allow_nil: true
end
