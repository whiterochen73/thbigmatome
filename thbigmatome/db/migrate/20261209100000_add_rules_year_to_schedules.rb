class AddRulesYearToSchedules < ActiveRecord::Migration[8.1]
  # ルールの年の印（cmd_2000 / Y27-E03・E04）。null は 2026 までのルール（legacy）。
  # 既存の行には値を入れない（backfill しない）。seasons#create が日程マスタ（schedules）の値を日程の行（season_schedules）へ写す。
  def change
    add_column :schedules, :rules_year, :integer
    add_column :season_schedules, :rules_year, :integer
  end
end
