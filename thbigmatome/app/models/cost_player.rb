class CostPlayer < ApplicationRecord
  belongs_to :cost
  belongs_to :player
  belongs_to :player_card, optional: true

  VALUE_COLUMNS = %i[normal_cost relief_only_cost pitcher_only_cost fielder_only_cost two_way_cost].freeze

  validates :normal_cost, numericality: { only_integer: true, greater_than_or_equal_to: 1 }, allow_blank: true
  validates :relief_only_cost, numericality: { only_integer: true, greater_than_or_equal_to: 1 }, allow_blank: true
  validates :pitcher_only_cost, numericality: { only_integer: true, greater_than_or_equal_to: 1 }, allow_blank: true
  validates :fielder_only_cost, numericality: { only_integer: true, greater_than_or_equal_to: 1 }, allow_blank: true
  validates :two_way_cost, numericality: { only_integer: true, greater_than_or_equal_to: 1 }, allow_blank: true
end
