# オリジナル（PM）系のカードの区分（pm・ap・kanso）。コスト検索ツールの書き出しが使う。値は取り込み（db/import/player_cards.csv）で入れる
class AddOriginalKindToPlayerCards < ActiveRecord::Migration[8.1]
  def change
    add_column :player_cards, :original_kind, :string
  end
end
