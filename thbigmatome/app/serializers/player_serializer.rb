class PlayerSerializer < ActiveModel::Serializer
  attributes :id, :name, :number, :short_name, :handedness, :position, :is_pitcher, :available_cost_types

  has_many :cost_players, serializer: CostPlayerSerializer

  # 選手を足す画面の材料（cmd_3108）。足す行には時点のルールがまだ当たっていないので、ルールで変わる分だけを渡す。
  # 画面は cost_list の normal_contract で、どちらを当てるかを決める
  attribute :two_way_only_card_ids do
    rule_set = RuleSet.for_year(RuleSet.years.max)
    object.player_cards.select { |card| object.available_cost_types_at(rule_set, card) == %w[two_way_cost] }.map(&:id)
  end

  attribute :normal_contract_hidden_cost_types do
    object.available_cost_types - object.available_cost_types_at(RuleSet.for_year(nil))
  end

  def handedness
    object.default_card&.handedness
  end

  def position
    if object.player_cards.any?(&:can_pitch?)
      "pitcher"
    else
      pc = object.default_card
      pc&.primary_position&.downcase
    end
  end

  def is_pitcher
    object.player_cards.any?(&:can_pitch?)
  end
end
