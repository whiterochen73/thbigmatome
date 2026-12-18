import type { BiorhythmDayPayload } from './biorhythmDisplay'
export interface LineupItem {
  player_id: number
  position: string
  order: number
}

export type StadiumKind = 'home' | 'sub_home' | 'gensokyo' | 'local'

export interface StadiumChoice {
  code: string
  name: string
  kind: StadiumKind
}

export type GameVenue = 'ch1' | 'ch2' | 'ch3' | 'ch4' | 'ch5' | 'tlb'

export interface GameData {
  // その日の節気・土用と、自チームの 1 軍の該当選手と効果。表の範囲外の日は null（古い応答では無し）
  biorhythm?: BiorhythmDayPayload | null
  team_id: number
  team_name: string
  season_id: number
  game_date: string
  game_number: number
  announced_starter_id: number | null
  competition_id?: number | null
  // ゲーム内の球場の選択。stadium_code は選んだ球場のコード、local_stadium_name は地方球場の時だけの名前。
  // 一覧（stadium_choices）はサーバが返す。開催球場（venue）とは別
  stadium_code: string | null
  local_stadium_name: string | null
  stadium_choices?: StadiumChoice[]
  // 入力された元の自由記述（読むだけ。画面からは書かない）。stadium_code が空の行の placeholder に出す
  stadium: string
  // 試合をするリアルの日付（YYYY-MM-DD）・大まかな開始時刻（30 分刻みの HH:MM）・開催球場（IRC のチャンネル）。いずれも任意
  real_date: string | null
  real_start_time: string | null
  venue: GameVenue | null
  // 試合ログの原文（保存するだけで解析はしない。上限 1MB）
  game_log: string | null
  home_away: 'home' | 'visitor' | null
  designated_hitter_enabled: boolean | null
  // DH を選べるか（サーバーの判定。選べない行は designated_hitter_enabled が true で返る）と、real_date を空にした時の判定
  dh_selectable?: boolean
  dh_selectable_without_real_date?: boolean
  // DH を選べなくなる最初の日（YYYY-MM-DD。サーバーの定数）
  dh_fixed_from?: string
  opponent_team_id: number | null
  // 保存済みの相手の短縮形（無ければ正式名）と予告先発の選手名。決まっていなければ null（GET /game/:id が返す）
  opponent_team_short_name?: string | null
  announced_starter_name?: string | null
  // 相手の正式名（GET /game/:id が返す。選択中チームの切り替えに使う）
  opponent_team?: string | null
  // 相手のシーズンの同じ日（相手が自チームになっている日程）の id。無ければ null（GET・PUT /game/:id が返す）
  opponent_schedule_id?: number | null
  score: number | null
  opponent_score: number | null
  // ノーゲーム（試合が成立しなかった）。投手の休養は KO・ノーゲームの表を使う
  no_game?: boolean
  starting_lineup: LineupItem[] | null
  // この試合日のルール（GET /game/:id が返す。無い応答では上限を出さない）
  rule_set?: {
    year: number | null
    field_cost_limit: number | null
  }
}
