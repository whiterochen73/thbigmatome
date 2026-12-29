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
  /** 通常契約を選べる時点に出さない契約 */
  normal_contract_hidden_cost_types?: string[]
}
