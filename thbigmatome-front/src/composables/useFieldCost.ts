// フィールドコスト計算機の純関数（設計 Y27-E10・INV14〜INV19）。状態は持たず、保存もしない。

export type FieldCostMode = 'start' | 'game'

export interface FieldCostPlayer {
  player_id: number
  /** 野手として出た時のコスト。引けなければ null */
  field_cost?: number | null
  /** pitcher は野手コストが引けない投手カード。それ以外（二刀流を含む）は fielder */
  field_role?: 'fielder' | 'pitcher'
}

export interface FieldCostSlot {
  startPlayerId: number | null
  playerId: number | null
}

export interface FieldCostDiff {
  state: 'ok' | 'over'
  amount: number
}

export interface FieldCostResult {
  total: number
  startTotal: number
  swapCount: number
  swapped: boolean[]
  slotCosts: number[]
  /** limit が無い時は null */
  diff: FieldCostDiff | null
}

export const FIELD_COST_SLOT_COUNT = 9

/** 枠 1 つのコスト。マウンドの印は 0、印の無い投手は 1、それ以外は野手コスト（null は 0） */
export function slotCost(player: FieldCostPlayer | undefined, isMound: boolean): number {
  if (!player || isMound) return 0
  if (player.field_role === 'pitcher') return 1
  return player.field_cost ?? 0
}

/** マウンドの印は 1 枠まで。別の枠で押すと移り、同じ枠をもう一度押すと外れる */
export function toggleMoundSlot(current: number | null, index: number): number | null {
  return current === index ? null : index
}

/** 枠の選手を変える。スタメンの時は両方、試合中の時は枠の選手だけ。他の枠にいる選手は入れられない */
export function assignPlayer(
  slots: FieldCostSlot[],
  index: number,
  playerId: number | null,
  mode: FieldCostMode,
): FieldCostSlot[] {
  if (playerId !== null && slots.some((s, i) => i !== index && s.playerId === playerId))
    return slots
  return slots.map((s, i) => {
    if (i !== index) return s
    return mode === 'start' ? { startPlayerId: playerId, playerId } : { ...s, playerId }
  })
}

export function calcFieldCost(args: {
  slots: FieldCostSlot[]
  moundSlot: number | null
  players: Map<number, FieldCostPlayer>
  limit?: number | null
}): FieldCostResult {
  const { slots, moundSlot, players, limit } = args
  const costOf = (id: number | null, i: number) =>
    id === null ? 0 : slotCost(players.get(id), moundSlot === i)
  const slotCosts = slots.map((s, i) => costOf(s.playerId, i))
  const total = slotCosts.reduce((a, b) => a + b, 0)
  const startTotal = slots.reduce((a, s, i) => a + costOf(s.startPlayerId, i), 0)
  const swapped = slots.map(
    (s) => s.startPlayerId !== null && s.playerId !== null && s.startPlayerId !== s.playerId,
  )
  const diff: FieldCostDiff | null =
    limit === null || limit === undefined
      ? null
      : total <= limit
        ? { state: 'ok', amount: limit - total }
        : { state: 'over', amount: total - limit }
  return { total, startTotal, swapCount: swapped.filter(Boolean).length, swapped, slotCosts, diff }
}
