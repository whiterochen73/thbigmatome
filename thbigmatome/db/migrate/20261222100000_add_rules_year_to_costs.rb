# コスト表の版に、ルールの年の印（rules_year）を付ける列を足す（cmd_3000。設計: context/thbig-dugout-cost-version-impl-design.md §4.1）。
# 列と一意の索引だけ。値は rake（cost:stamp_rules_year）で入れる。値が空の間は、どの時点も今と同じ版（最新の版）を読む。
# 戻しは rails db:rollback（列と索引が消える。値は rake でもう一度入れられる）。
class AddRulesYearToCosts < ActiveRecord::Migration[8.1]
  def change
    add_column :costs, :rules_year, :integer
    add_index :costs, :rules_year, unique: true, where: "rules_year IS NOT NULL", name: "index_costs_on_rules_year"
  end
end
