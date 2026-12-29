import type { PlayerCost } from './playerCost'

export interface Player {
  id: number
  name: string
  short_name: string
  number: string
  handedness: string | null
  position: string | null
  cost_players: PlayerCost[]
  available_cost_types?: string[]
  /** 通常契約を選べない時点に、二刀流だけになるカードの id */
  two_way_only_card_ids?: number[]
  /** 通常の値の行を通常契約を選べない時点に何と呼ぶか。カードの id ごとの pitcher / fielder */
  normal_contract_kinds?: Record<string, string>
  /** 通常の値の行を通常契約を選べない時点に保存できないカードの id */
  normal_contract_unselectable_card_ids?: number[]
  /** 通常契約を選べる時点に出さない契約 */
  normal_contract_hidden_cost_types?: string[]
}
