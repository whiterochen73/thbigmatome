# バイオリズムの暦を日程ごとに持つ（cmd_2020。設計書 context/thbig-dugout-biorhythm-display-design.md §5.1）。
# kind: sekki（節気）か doyo（土用）。calendar_year: 暦の年（旧日程表の日付は 2016、新日程表は 2026）。
# 名前の一意は (calendar_year, name) に替える（同じ名前の行を暦ごとに持つため）。
# 既存の行（2025 年の旧マスタ 16 行）は消さない。kind は名前から、calendar_year は開始日の年から埋める。消すのは rake biorhythm:purge_legacy（出力してから）。
class AddKindAndCalendarYearToBiorhythms < ActiveRecord::Migration[8.1]
  def up
    add_column :biorhythms, :kind, :string
    add_column :biorhythms, :calendar_year, :integer
    execute <<~SQL
      UPDATE biorhythms
      SET kind = CASE WHEN name LIKE '%土用' THEN 'doyo' ELSE 'sekki' END,
          calendar_year = EXTRACT(YEAR FROM start_date)::integer
    SQL
    change_column_null :biorhythms, :kind, false
    change_column_null :biorhythms, :calendar_year, false
    remove_index :biorhythms, :name
    add_index :biorhythms, %i[calendar_year name], unique: true
    add_check_constraint :biorhythms, "kind IN ('sekki', 'doyo')", name: "biorhythms_kind_check"
  end

  def down
    duplicated = select_value("SELECT name FROM biorhythms GROUP BY name HAVING COUNT(*) > 1 LIMIT 1")
    raise ActiveRecord::IrreversibleMigration, "同じ名前の行が暦ごとにある（#{duplicated}）。先に rake biorhythm:purge_legacy などで 1 つの暦に絞る" if duplicated

    remove_check_constraint :biorhythms, name: "biorhythms_kind_check"
    remove_index :biorhythms, %i[calendar_year name]
    add_index :biorhythms, :name, unique: true
    remove_column :biorhythms, :calendar_year
    remove_column :biorhythms, :kind
  end
end
