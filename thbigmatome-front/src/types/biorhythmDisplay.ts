// 二十四節気・土用の暦の行（API: SeasonDetail.biorhythm_calendar）。日付は "YYYY-MM-DD"
export interface BiorhythmRow {
  name: string
  kind: 'sekki' | 'doyo' | string
  start_date: string
  end_date: string
}

// 自チームの該当選手 1 件。effect は結果の文言（カードの記載のまま。無ければ野手「1の球」・投手「5の球」）
export interface BiorhythmHit {
  team_membership_id: number
  player_id: number
  player_name: string
  card_id: number
  effect: string | null
  first: boolean
}

// 試合日ページの応答（GET /game/:id の biorhythm）。表の範囲外の日は null
export interface BiorhythmDayPayload {
  sekki: { name: string; start_date: string; end_date: string } | null
  doyo: { name: string; start_date: string; end_date: string } | null
  names: string[]
  hits: BiorhythmHit[]
}
