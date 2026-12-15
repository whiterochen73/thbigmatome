# 画面に出すバイオリズムのデータ（設計書 context/thbig-dugout-biorhythm-display-design.md §5.4 と §7 冒頭「画面を見た後の見直し」cmd_2023）。
#
# 該当はカードの全員。チームへの所属・1 軍 2 軍は見ない（バイオリズムは相手にも影響するため）。
# 判定は日の名前（暦の表）とカードの節気名の一致（INV-B04）で、日付は見ているチームの日程の日付（INV-B03）。
# リリーホワイトとリリーブラックは別の選手のまま別々の行で出る（AMB-39）。
#
# 選手の 1 行: { player_id:, player_name:, terms: [節気名...], effect: }
#   同じ選手が複数の版のカードを持ち、節気名と効果が同じなら 1 行にまとめる。食い違う版は別の行（黙ってどれかを選ばない）。
#   effect は結果の記載（player_cards.biorhythm_effect）があるカードだけ。無ければ nil（既定の 1 の球・5 の球は出さない）。
#   並びは、まとめた行の最初のカードの card_seq の小さい順（card_seq の無いカードは後ろ、同じなら id 順）。
class BiorhythmDisplay
  # 暦の行 1 つの JSON
  def self.row_json(row)
    { name: row.name, kind: row.kind, start_date: row.start_date.to_s, end_date: row.end_date.to_s }
  end

  # 日程の範囲に当たる暦の行（画面が日の名前・期間・初日の印を引く）
  def self.calendar_rows(from, to)
    return [] if from.nil? || to.nil?

    Biorhythm.where("start_date <= ? AND end_date >= ?", to, from).order(:start_date, :id).map { |row| row_json(row) }
  end

  # バイオリズムの記載があるカードの選手の一覧（1 回の問い合わせ）。読めない記載のカードは含めない
  def self.players
    cards = PlayerCard.where.not(biorhythm_period: [ nil, "" ]).includes(:player)
                      .order(Arel.sql("card_seq ASC NULLS LAST, player_cards.id ASC"))
    cards.each_with_object({}) do |card, rows|
      next if card.biorhythm_period.to_s.strip.empty?

      terms = card.biorhythm_term_names
      effect = card.biorhythm_effect.presence
      rows[[ card.player_id, terms, effect ]] ||= { player_id: card.player_id, player_name: card.player.name, terms: terms, effect: effect }
    rescue Biorhythm::UnreadablePeriod
      next
    end.values
  end

  # その日の暦（節気・土用・名前）と、その日に当たる選手。表の範囲外の日は nil（欄を出さない。INV-B05）
  def self.day_json(date, players: self.players)
    day = Biorhythm.on(date)
    return nil if day.empty?

    {
      sekki: day.sekki && row_json(day.sekki).except(:kind),
      doyo: day.doyo && row_json(day.doyo).except(:kind),
      names: day.names,
      hits: players.select { |p| (p[:terms] & day.names).any? }
    }
  end
end
