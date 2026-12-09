import { describe, it, expect } from 'vitest'
import {
  calcFieldCost,
  slotCost,
  toggleMoundSlot,
  assignPlayer,
  type FieldCostPlayer,
  type FieldCostSlot,
} from '../useFieldCost'

// Test Basis: context/thbig-dugout-2027-prep-design.md Y27-INV14 / INV15 / INV16 / INV19、§12.1 Y27-P3（決定 2026-12-09）
const fielder = (id: number, cost: number | null): FieldCostPlayer => ({
  player_id: id,
  field_cost: cost,
  field_role: 'fielder',
})
const pitcher = (id: number): FieldCostPlayer => ({
  player_id: id,
  field_cost: null,
  field_role: 'pitcher',
})
const toMap = (ps: FieldCostPlayer[]) => new Map(ps.map((p) => [p.player_id, p]))
const slotsOf = (ids: (number | null)[]): FieldCostSlot[] =>
  ids.map((id) => ({ startPlayerId: id, playerId: id }))

describe('slotCost（INV14）', () => {
  it('マウンドの印の枠は 0（二刀流でも投手でも）', () => {
    expect(slotCost(fielder(1, 9), true)).toBe(0)
    expect(slotCost(pitcher(2), true)).toBe(0)
  })
  it('印の無い投手（fielder_only_cost が引けない）は 1', () => {
    expect(slotCost(pitcher(2), false)).toBe(1)
  })
  it('二刀流（field_role fielder）は野手コスト', () => {
    expect(slotCost(fielder(3, 7), false)).toBe(7)
  })
  it('field_cost が null の野手は 0', () => {
    expect(slotCost(fielder(4, null), false)).toBe(0)
  })
  it('選手がいない枠は 0', () => {
    expect(slotCost(undefined, false)).toBe(0)
  })
})

describe('toggleMoundSlot（INV15）', () => {
  it('印の無い時に押すと付く', () => expect(toggleMoundSlot(null, 3)).toBe(3))
  it('別の枠で押すと移る', () => expect(toggleMoundSlot(3, 5)).toBe(5))
  it('同じ枠をもう一度押すと外れる', () => expect(toggleMoundSlot(3, 3)).toBeNull())
})

describe('assignPlayer（INV16・INV17）', () => {
  const base = slotsOf([1, 2, 3])
  it('スタメンの時は枠とスタメンの両方を変える', () => {
    const next = assignPlayer(base, 0, 9, 'start')
    expect(next[0]).toEqual({ startPlayerId: 9, playerId: 9 })
  })
  it('試合中の時は枠の選手だけを変える', () => {
    const next = assignPlayer(base, 0, 9, 'game')
    expect(next[0]).toEqual({ startPlayerId: 1, playerId: 9 })
  })
  it('同じ選手を 2 つの枠に入れられない（元の配列のまま）', () => {
    expect(assignPlayer(base, 0, 2, 'start')).toEqual(base)
    expect(assignPlayer(base, 0, 2, 'game')).toEqual(base)
  })
  it('空にできる（null）', () => {
    expect(assignPlayer(base, 1, null, 'start')[1]).toEqual({ startPlayerId: null, playerId: null })
  })
  it('元の配列を書き換えない', () => {
    assignPlayer(base, 0, 9, 'start')
    expect(base[0]).toEqual({ startPlayerId: 1, playerId: 1 })
  })
})

describe('calcFieldCost 合計と上限（INV14・INV19）', () => {
  const ids = [1, 2, 3, 4, 5, 6, 7, 8, 9]
  const make = (costs: number[]) => toMap(ids.map((id, i) => fielder(id, costs[i])))

  it('ちょうど 70 は残り 0 で以内', () => {
    const r = calcFieldCost({
      slots: slotsOf(ids),
      moundSlot: null,
      players: make([10, 10, 10, 10, 10, 10, 5, 3, 2]),
      limit: 70,
    })
    expect(r.total).toBe(70)
    expect(r.diff).toEqual({ state: 'ok', amount: 0 })
  })
  it('69 は残り 1', () => {
    const r = calcFieldCost({
      slots: slotsOf(ids),
      moundSlot: null,
      players: make([10, 10, 10, 10, 10, 10, 5, 3, 1]),
      limit: 70,
    })
    expect(r.total).toBe(69)
    expect(r.diff).toEqual({ state: 'ok', amount: 1 })
  })
  it('71 は超過 +1', () => {
    const r = calcFieldCost({
      slots: slotsOf(ids),
      moundSlot: null,
      players: make([10, 10, 10, 10, 10, 10, 5, 3, 3]),
      limit: 70,
    })
    expect(r.total).toBe(71)
    expect(r.diff).toEqual({ state: 'over', amount: 1 })
  })
  it('9 人に満たない時は空の枠を数えず、ある分だけの合計', () => {
    const r = calcFieldCost({
      slots: slotsOf([1, 2, null, null]),
      moundSlot: null,
      players: make([5, 6, 7, 8, 9, 1, 1, 1, 1]),
      limit: 70,
    })
    expect(r.total).toBe(11)
    expect(r.diff).toEqual({ state: 'ok', amount: 59 })
  })
  it('limit が無い（null・undefined）時は差を出さない', () => {
    const args = { slots: slotsOf([1]), moundSlot: null, players: make([5]) }
    expect(calcFieldCost({ ...args, limit: null }).diff).toBeNull()
    expect(calcFieldCost(args).diff).toBeNull()
  })
  it('limit 0 は上限 0 として扱う（無いのとは別）', () => {
    const r = calcFieldCost({ slots: slotsOf([1]), moundSlot: null, players: make([5]), limit: 0 })
    expect(r.diff).toEqual({ state: 'over', amount: 5 })
  })
  it('players に無い選手は 0', () => {
    const r = calcFieldCost({
      slots: slotsOf([99]),
      moundSlot: null,
      players: new Map(),
      limit: 70,
    })
    expect(r.total).toBe(0)
  })
})

describe('calcFieldCost 投手・DH 不使用・DH 解除', () => {
  it('DH を使わない: マウンドの印の投手は 0（FP の合計に含めない）', () => {
    const players = toMap([fielder(1, 8), pitcher(2), fielder(3, 5)])
    const r = calcFieldCost({ slots: slotsOf([1, 2, 3]), moundSlot: 1, players, limit: 70 })
    expect(r.slotCosts).toEqual([8, 0, 5])
    expect(r.total).toBe(13)
  })
  it('印の無い投手（野手の守備位置か DH）は 1', () => {
    const players = toMap([fielder(1, 8), pitcher(2)])
    const r = calcFieldCost({ slots: slotsOf([1, 2]), moundSlot: null, players, limit: 70 })
    expect(r.slotCosts).toEqual([8, 1])
  })
  it('二刀流がマウンドの印の枠に入ると 0', () => {
    const players = toMap([fielder(1, 12)])
    const r = calcFieldCost({ slots: slotsOf([1]), moundSlot: 0, players, limit: 70 })
    expect(r.total).toBe(0)
  })
  it('DH 解除: 試合中に印の枠の選手を替えても 0 のまま（INV15）', () => {
    const players = toMap([fielder(1, 8), pitcher(2), fielder(3, 6), pitcher(4)])
    const start = slotsOf([1, 2])
    // 試合中に枠 1 の投手を別の投手へ
    const slots = assignPlayer(start, 1, 4, 'game')
    const r = calcFieldCost({ slots, moundSlot: 1, players, limit: 70 })
    expect(r.slotCosts[1]).toBe(0)
    expect(r.total).toBe(8)
  })
})

// Operator 裁定 2026-12-09（Y27-P3 補足）
describe('投手の打順に入った代打・代走（Y27-P3）', () => {
  const players = toMap([
    fielder(1, 8),
    pitcher(2), // 先発投手（二刀流ではない）
    fielder(10, 6), // 代打
    pitcher(11), // 二刀流でない投手が代打
    fielder(12, 9), // 二刀流（field_role fielder）
  ])
  const start = slotsOf([1, 2])

  it('1. 投手の打順に入った代打・代走は 0（印の枠のまま）', () => {
    const slots = assignPlayer(start, 1, 10, 'game')
    const r = calcFieldCost({ slots, moundSlot: 1, players, limit: 70 })
    expect(r.slotCosts).toEqual([8, 0])
  })
  it('2. 代打が投手以外の守備に就いたら印を外して野手コストで数える', () => {
    const slots = assignPlayer(start, 1, 10, 'game')
    const moundSlot = toggleMoundSlot(1, 1)
    expect(moundSlot).toBeNull()
    const r = calcFieldCost({ slots, moundSlot, players, limit: 70 })
    expect(r.slotCosts).toEqual([8, 6])
  })
  it('2 の不成立側. 守備に就かない（印を外さない）間は 0 のまま', () => {
    const slots = assignPlayer(start, 1, 10, 'game')
    expect(calcFieldCost({ slots, moundSlot: 1, players, limit: 70 }).slotCosts[1]).toBe(0)
  })
  it('2 の不成立側. 代打のまま投手（マウンド）に就いた場合は印を残して 0', () => {
    const slots = assignPlayer(start, 1, 11, 'game')
    expect(calcFieldCost({ slots, moundSlot: 1, players, limit: 70 }).slotCosts[1]).toBe(0)
  })
  it('3. 二刀流でない投手が投手以外の守備に就いたら 1', () => {
    const slots = assignPlayer(start, 1, 11, 'game')
    const r = calcFieldCost({ slots, moundSlot: toggleMoundSlot(1, 1), players, limit: 70 })
    expect(r.slotCosts[1]).toBe(1)
  })
  it('3 の不成立側. 二刀流は投手以外の守備に就いても野手コスト（1 ではない）', () => {
    const slots = assignPlayer(start, 1, 12, 'game')
    const r = calcFieldCost({ slots, moundSlot: toggleMoundSlot(1, 1), players, limit: 70 })
    expect(r.slotCosts[1]).toBe(9)
  })
})

describe('calcFieldCost スタメン・交代（INV16）', () => {
  const players = toMap([fielder(1, 8), fielder(2, 5), fielder(3, 6)])
  it('試合中に替えるとスタメン合計は変わらず、今の合計と交代人数が変わる', () => {
    const slots = assignPlayer(slotsOf([1, 2]), 1, 3, 'game')
    const r = calcFieldCost({ slots, moundSlot: null, players, limit: 70 })
    expect(r.startTotal).toBe(13)
    expect(r.total).toBe(14)
    expect(r.swapCount).toBe(1)
    expect(r.swapped).toEqual([false, true])
  })
  it('スタメンで替えると交代にならない', () => {
    const slots = assignPlayer(slotsOf([1, 2]), 1, 3, 'start')
    const r = calcFieldCost({ slots, moundSlot: null, players, limit: 70 })
    expect(r.startTotal).toBe(14)
    expect(r.swapCount).toBe(0)
  })
  it('入れ替えて元の選手へ戻すと交代ではなくなる', () => {
    let slots = assignPlayer(slotsOf([1, 2]), 1, 3, 'game')
    slots = assignPlayer(slots, 1, 2, 'game')
    expect(calcFieldCost({ slots, moundSlot: null, players, limit: 70 }).swapCount).toBe(0)
  })
  it('スタメンに選手がいない枠に試合中に入れても交代に数えない', () => {
    const slots = assignPlayer(slotsOf([1, null]), 1, 3, 'game')
    expect(calcFieldCost({ slots, moundSlot: null, players, limit: 70 }).swapCount).toBe(0)
  })
})
