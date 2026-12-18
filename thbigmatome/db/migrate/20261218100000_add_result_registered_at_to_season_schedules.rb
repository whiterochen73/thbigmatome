# 試合の結果が初めて保存された時刻（DH を選べるかの基準。dh-registration-design DH-R01 / DH-R02）。
# 既に結果のある行は LEAST(updated_at, 境目の 1 秒前) で埋める。反映前にある結果はすべて境目より前になり、DH を選べるまま。
# 境目の値はこの migration の中に書く（モデルの定数は参照しない。後で定数が動いても、この migration の結果は変わらない）。
class AddResultRegisteredAtToSeasonSchedules < ActiveRecord::Migration[8.1]
  # 日本時間の 2026-12-20 00:00 の 1 秒前
  LAST_SECOND_BEFORE_BOUNDARY = "2026-12-19 23:59:59+09".freeze

  def up
    add_column :season_schedules, :result_registered_at, :datetime
    backfill(connection)
  end

  def down
    remove_column :season_schedules, :result_registered_at
  end

  def backfill(conn)
    conn.execute(<<~SQL.squish)
      UPDATE season_schedules
      SET result_registered_at = LEAST(updated_at, TIMESTAMPTZ '#{LAST_SECOND_BEFORE_BOUNDARY}')
      WHERE result_registered_at IS NULL AND (score IS NOT NULL OR opponent_score IS NOT NULL OR no_game = TRUE)
    SQL
  end
end
