class Cost < ApplicationRecord
  has_many :cost_players, dependent: :destroy
  has_many :players, through: :cost_players

  validates :name, presence: true
  validates :start_date, presence: true
  # ルールの年の印（cmd_3000。設計: context/thbig-dugout-cost-version-impl-design.md §2.2）。同じ年の版は高々 1 つ、空は legacy 側（複数あってよい）。
  # rule_sets.yml に無い年は付けられない
  validates :rules_year, uniqueness: true, inclusion: { in: ->(_) { RuleSet.years } }, allow_nil: true

  # 今の版（end_date が空の行）。時点で版を引く処理は CostVersionResolver を使う。大会の名簿（CostValidator）だけがこの版のまま
  def self.current_cost
    Cost.where(end_date: nil).first
  end

  # 1 回だけ引く所の近道。複数の時点を引く処理は CostVersionResolver を 1 つ作って使い回す
  def self.for_rules_year(year)
    CostVersionResolver.new.for_rules_year(year)
  end
end
