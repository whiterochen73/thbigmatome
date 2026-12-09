export interface AbsenceInfo {
  absence_type: 'injury' | 'suspension' | 'reconditioning'
  reason: string | null
  phase?: 'pre_game' | 'in_game'
  effective_start_date?: string
  effective_end_date: string | null
  remaining_days: number | null
  duration_unit: 'days' | 'games'
}

export interface RosterPlayer {
  team_membership_id: number
  player_id: number
  player_card_id?: number | null
  number: string
  player_name: string
  squad: 'first' | 'second'
  cost: number
  selected_cost_type:
    | 'normal_cost'
    | 'pitcher_only_cost'
    | 'fielder_only_cost'
    | 'relief_only_cost'
    | 'two_way_cost'
  handedness: string | null
  position: string | null
  player_types: string[]
  cooldown_until?: string
  same_day_exempt?: boolean
  is_outside_world?: boolean
  is_pitcher?: boolean
  /** 外の世界枠の内訳の区分（サーバが決める）。カードが無い選手は null */
  pitcher_fielder_kind?: 'pitcher_only' | 'fielder_only' | 'two_way' | null
  is_starter_pitcher?: boolean
  /** 2027 のオープナーで出た時点からの加算（0 か 1）。cost はこの加算を含む */
  opener_surcharge?: 0 | 1
  /** 野手として出た時のコスト。契約を見ずに決まる。引けなければ null */
  field_cost?: number | null
  /** フィールドコストの数え方。pitcher は野手コストが引けない投手カード（印が無ければ 1） */
  field_role?: 'fielder' | 'pitcher'
  is_relief_only?: boolean
  is_absent?: boolean
  absence_info?: AbsenceInfo | null
}
