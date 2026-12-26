# Clubhouse 向けの書き出しの実行ログ。書き出しを削除し、読み書きする処理が無くなったので表ごと消す
# （Operator 決定 2026-12-26）。戻すと表の形だけが戻り、消した記録は戻らない。
class DropSharedSyncLogs < ActiveRecord::Migration[8.1]
  def change
    drop_table :shared_sync_logs do |t|
      t.string :resource_type, null: false
      t.integer :synced_count, default: 0
      t.string :status, null: false, default: "success"
      t.text :notes
      t.datetime :synced_at, null: false

      t.timestamps

      t.index [ :resource_type, :synced_at ]
    end
  end
end
