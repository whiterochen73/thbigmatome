# カードのバイオリズムの結果の記載（原本の「バイオリズム：」の欄の後ろに書かれた結果。「ホームラン」「2H9a」など。記載が無いカードは null）。
# 値は db/import/player_cards.csv の biorhythm_effect 列から入る（lib/card_importer.rb）。cmd_2020 / 設計書 §5.3
class AddBiorhythmEffectToPlayerCards < ActiveRecord::Migration[8.1]
  def change
    add_column :player_cards, :biorhythm_effect, :string
  end
end
