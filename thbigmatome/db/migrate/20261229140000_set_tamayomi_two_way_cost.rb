# 球詠の藤原 理沙・川口 息吹の 2026年12月版の二刀流コストを、今の通常の値と同じにして入れる（cmd_3108。2 人の契約は二刀流だけ）。
# 版の当て方はハルヒ（20261229120000）と同じで、rules_year = 2027 か seed の名前。行が無い DB では何もしない。
class SetTamayomiTwoWayCost < ActiveRecord::Migration[8.1]
  CHARACTER_KEYS = %w[藤原理沙 川口息吹].freeze

  def up
    CHARACTER_KEYS.each do |key|
      count = exec_update("UPDATE cost_players SET two_way_cost = normal_cost, updated_at = CURRENT_TIMESTAMP WHERE two_way_cost IS NULL AND normal_cost IS NOT NULL AND #{target_row(key)}")
      say "#{key} の二刀流コストを入れた行: #{count}"
    end
  end

  def down
    CHARACTER_KEYS.each do |key|
      execute "UPDATE cost_players SET two_way_cost = NULL, updated_at = CURRENT_TIMESTAMP WHERE two_way_cost = normal_cost AND #{target_row(key)}"
    end
  end

  private

  def target_row(key)
    <<~SQL
      player_card_id IS NULL
      AND cost_id IN (SELECT id FROM costs WHERE rules_year = 2027 OR name = '2026年12月コスト改定')
      AND player_id IN (SELECT id FROM players WHERE character_key = #{connection.quote(key)})
    SQL
  end
end
