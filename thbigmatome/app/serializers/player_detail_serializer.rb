class PlayerDetailSerializer < ActiveModel::Serializer
  attributes :id, :name, :short_name, :number, :series

  has_many :player_cards, serializer: PlayerCardSummarySerializer

  # 両方のセットのカードを持つ選手は現行セットのカードを先に並べる
  def player_cards
    object.cards_current_first
  end

  # 新しい改定が上・各改定の中は選手の既定が先でカードごとの行が続く（Player#cost_rows）
  # 一覧（instance_options の list）では、2027 の呼び名の出し分けをしない（cmd_3109。詳細だけが使う）
  attribute :costs do
    detail? ? normal_cost_display[:rows] : object.cost_rows
  end

  attribute :normal_cost_contract_kinds, if: :detail? do
    normal_cost_display[:kinds]
  end

  attribute :normal_cost_column_hidden, if: :detail? do
    normal_cost_display[:column_hidden]
  end

  # attribute の if: から呼ばれるので公開にする
  def detail?
    !@instance_options[:list]
  end

  private

  def normal_cost_display
    @normal_cost_display ||= object.normal_cost_display(object.cost_rows)
  end
end
