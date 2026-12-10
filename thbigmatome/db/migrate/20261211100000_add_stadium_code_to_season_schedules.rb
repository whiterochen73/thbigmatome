class AddStadiumCodeToSeasonSchedules < ActiveRecord::Migration[8.1]
  # 試合日の球場を選択式にする（cmd_2006）。球場の一覧は config/game_stadiums.yml（GameStadium）。
  # 既存の stadium（自由記述）は残す。既存行の stadium_code は rake season_records:backfill_game_stadium で埋める（この migration では埋めない）。
  def change
    add_column :season_schedules, :stadium_code, :string
    add_column :season_schedules, :local_stadium_name, :string
  end
end
