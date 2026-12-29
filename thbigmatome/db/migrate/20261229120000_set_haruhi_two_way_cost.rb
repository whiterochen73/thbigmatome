# 涼宮 ハルヒの 2026年12月版の二刀流コスト（12）を、入っていない DB に入れる（cmd_3104）。
# 版は、2027 の時点で引く版（rules_year。印の行の名前は seed と違うことがある）と、seed の名前の版の両方で当てる。
# seed（db/seeds/production_costs.rb）を流し直すと全選手の行を CSV の値で書き直すので、この 1 行だけを書く。行が無い DB では何もしない。
class SetHaruhiTwoWayCost < ActiveRecord::Migration[8.1]
  TARGET_ROW = <<~SQL.freeze
    player_card_id IS NULL
    AND cost_id IN (SELECT id FROM costs WHERE rules_year = 2027 OR name = '2026年12月コスト改定')
    AND player_id IN (SELECT id FROM players WHERE character_key = '涼宮ハルヒ')
  SQL

  def up
    count = exec_update("UPDATE cost_players SET two_way_cost = 12, updated_at = CURRENT_TIMESTAMP WHERE two_way_cost IS NULL AND #{TARGET_ROW}")
    say "涼宮 ハルヒの二刀流コストを入れた行: #{count}"
  end

  def down
    execute "UPDATE cost_players SET two_way_cost = NULL, updated_at = CURRENT_TIMESTAMP WHERE two_way_cost = 12 AND #{TARGET_ROW}"
  end
end
