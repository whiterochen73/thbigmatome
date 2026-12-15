// 二十四節気・土用の暦の行（API: SeasonDetail.biorhythm_calendar）。日付は "YYYY-MM-DD"
export interface BiorhythmRow {
  name: string
  kind: 'sekki' | 'doyo' | string
  start_date: string
  end_date: string
}

// バイオリズムを持つ選手の 1 行（API: SeasonDetail.biorhythm_players / 試合日ページの hits）。所属・軍は無い。
// terms はカードの節気名の並び（「春夏秋の土用」は 3 つに展開済み）。effect は結果の記載のあるカードだけ（無ければ null。既定の 1 の球・5 の球は出さない）
export interface BiorhythmPlayer {
  player_id: number
  player_name: string
  terms: string[]
  effect: string | null
}

// 試合日ページの応答（GET /game/:id の biorhythm）。表の範囲外の日は null
export interface BiorhythmDayPayload {
  sekki: { name: string; start_date: string; end_date: string } | null
  doyo: { name: string; start_date: string; end_date: string } | null
  names: string[]
  hits: BiorhythmPlayer[]
}
