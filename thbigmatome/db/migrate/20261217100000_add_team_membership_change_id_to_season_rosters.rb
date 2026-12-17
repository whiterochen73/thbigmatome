# 放出と同時の降格を、放出の記録と結ぶ（cmd_2030 RC-S-1。設計書 context/thbig-dugout-roster-correction-design.md §2.1 RC-DATA-01）。
# null 可。外部キーは削除時の動作を付けない（restrict）。放出の記録を消す処理が対の降格を先に消し忘れたら、外部キーの違反で止まる。
# 既存分は rake season_records:link_release_demotions で埋める（この migration では埋めない）。
class AddTeamMembershipChangeIdToSeasonRosters < ActiveRecord::Migration[8.1]
  def change
    add_reference :season_rosters, :team_membership_change, null: true, index: true, foreign_key: true
  end
end
