class PlayerSerializer < ActiveModel::Serializer
  attributes :id, :name, :number, :short_name, :handedness, :position, :is_pitcher, :available_cost_types

  has_many :cost_players, serializer: CostPlayerSerializer

  # 選手を足す画面の材料（cmd_3108）。足す行には時点のルールがまだ当たっていないので、ルールで変わる分だけを渡す。
  # 画面は cost_list の normal_contract で、どちらを当てるかを決める
  attribute :two_way_only_card_ids do
    rule_set = RuleSet.for_year(RuleSet.years.max)
    object.player_cards.select { |card| object.available_cost_types_at(rule_set, card) == %w[two_way_cost] }.map(&:id)
  end

  # 通常の値の行を 2027 で投手契約・野手契約のどちらで呼ぶか（カードの id ごと）。現行セットの公式戦で使えるカードだけを見る。
  # 2027 の呼び名にしないハチナイの二刀流の選手は空。通常の値の行を 2027 に保存できないカードも返さない
  attribute :normal_contract_kinds do
    next {} if object.hachinai_two_way?

    normal_cards_at_2027.first.to_h { |card| [ card.id, TeamMembership.normal_contract_kind(object, card).to_s ] }
  end

  # 通常の値の行を 2027 に保存できない現行のカード（投手と野手の 2 枚持ち・二刀流だけのカード）。画面は通常の値を出さない
  attribute :normal_contract_unselectable_card_ids do
    normal_cards_at_2027.last.map(&:id)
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

  private

  # [通常の値の行を 2027 に保存できるカード, できないカード]。現行セットの公式戦で使えるカードだけ
  def normal_cards_at_2027
    rule_set = RuleSet.for_year(RuleSet.years.max)
    object.player_cards.select(&:registrable?).partition { |card| object.contract_selectable_at?(rule_set, "normal_cost", card) }
  end
end
