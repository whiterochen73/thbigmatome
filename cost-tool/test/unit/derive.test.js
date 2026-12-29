import test from 'node:test'
import assert from 'node:assert/strict'
import { deriveEntries } from '../../app/js/derive.js'
import { build, card, competition, sampleCards, sampleCosts } from './helpers.js'

const sample = () => new Map(deriveEntries(sampleCards(), sampleCosts(), competition()).map((e) => [e.id, e]))

test('§3.5 最初の契約: two があれば two、無ければ先頭のカードの種類、それも無ければ pit・fld・rel・opn の順', () => {
  const m = build([
    { id: 1, contracts: { two: 10, pit: 5, fld: 6 }, kinds: ['pitcher', 'fielder'] },
    { id: 2, contracts: { pit: 5, fld: 6 }, kinds: ['fielder'] },
    { id: 3, contracts: { rel: 2, opn: 2 }, kinds: ['fielder'] },
    { id: 4, contracts: {}, kinds: ['pitcher', 'fielder'], fieldCost: null },
    { id: 5, contracts: {}, kinds: ['fielder'], fieldCost: null },
  ])
  assert.deepEqual(['1', '2', '3', '4', '5'].map((i) => m.byId.get(i).def), ['two', 'fld', 'rel', 'pit', 'fld'])
})

test('§3.5 投手・野手: その種類のカードがあるか、two があれば該当する', () => {
  const m = build([{ id: 1, contracts: { two: 9 }, kinds: ['pitcher'] }, { id: 2, contracts: { pit: 1 }, kinds: ['pitcher'] }])
  assert.deepEqual([m.byId.get('1').pit, m.byId.get('1').fld, m.byId.get('2').pit, m.byId.get('2').fld], [true, true, true, false])
})

test('§3.5 投手・野手: 投手カードだけでも契約が野手なら野手に該当し、最初の契約は野手（cmd_3109）', () => {
  const m = build([{ id: 1, contracts: { fld: 3 }, kinds: ['pitcher'] }])
  const e = m.byId.get('1')
  assert.deepEqual([e.pit, e.fld, e.def, e.fc], [true, true, 'fld', 3])
})

test('§3.5 守備: OF・LR・CR・LC を広げ、同じ位置は範囲の狭い行を使う。条件付きは別に出す', () => {
  const d = (position, range, condition = null) => ({ position, range, error: 'B', throwing: null, condition })
  const m = build([
    { id: 1, cards: [card('fielder', { defenses: [d('CF', 5), d('OF', 2), d('LR', 4), d('C', 1, '特定の投手')] })] },
    { id: 2, cards: [card('fielder', { defenses: [d('CR', 3), d('LC', 1)] })] },
  ])
  const a = m.byId.get('1')
  assert.deepEqual([a.defense.LF[0], a.defense.CF[0], a.defense.RF[0]], [4, 5, 4])
  assert.deepEqual(a.cond, ['C 1B（特定の投手）'])
  assert.equal(a.defense.C, undefined)
  const b = m.byId.get('2')
  assert.deepEqual([b.defense.LF[0], b.defense.CF[0], b.defense.RF[0]], [1, 1, 3])
})

test('§3.5 投打と走力は最後のカード。コストの無い人は契約が空で、値は null', () => {
  const m = build([{ id: 1, contracts: {}, fieldCost: null, cards: [card('pitcher', { speed: 1, throws: 'left' }), card('fielder', { speed: 4, bats: 'switch' })] }])
  const e = m.byId.get('1')
  assert.deepEqual([e.speed, e.throws, e.bats, e.con, e.fc], [4, '右', '両', {}, null])
})

test('§3.2 sample: 2 枚組・二刀流・コスト無し・中継ぎ専門・背番号の 0 始まりを読める', () => {
  const m = sample()
  assert.equal(m.size, 14)
  assert.equal(m.get('164').def, 'two')
  assert.equal(m.get('164').cards.length, 2)
  assert.deepEqual(m.get('580').con, {})
  assert.deepEqual(m.get('433').nos, ['001'])
  assert.deepEqual(m.get('240').con, { two: 12 })
  assert.equal(m.get('240').pit && m.get('240').fld, true)
})

test('§8.2 injuryTraits は JSON を出さず、決めた文言にする', () => {
  const injury = [{ type: 'standard', days: 20, exemptions: 0, repeating: false }]
  const m = build([{ id: 1, cards: [card('fielder', { injuryTraits: injury })] }])
  const text = JSON.stringify(m.byId.get('1').cards)
  assert.ok(text.includes('けがの特徴あり（カードの画像で確認）'))
  assert.ok(!text.includes('standard'))
})

test('§3.7 大会の cardSets に無いセットは出さず、contracts に無い契約は使わない', () => {
  const comp = { ...competition(), cardSets: ['THBIG2026'], contracts: ['fld'] }
  const m = build([{ id: 1, contracts: { fld: 2, pit: 3 } }, { id: 2, set: 'PM2027', pool: 'pm' }], comp)
  assert.deepEqual(m.entries.map((e) => e.id), ['1'])
  assert.deepEqual(m.byId.get('1').con, { fld: 2 })
})

test('特徴と能力の role は投手・野手と出し、英語の識別子を出さない', () => {
  const x = (name, role, condition = null) => ({ name, condition, role })
  const m = build([{ id: 1, cards: [card('fielder', { traits: [x('DB', 'pitcher', '無走者'), x('a', null)], abilities: [x('b', 'batter')] })] }])
  const c = m.byId.get('1').cards[0]
  assert.deepEqual([c.traits, c.abil], [['DB（無走者・投手）', 'a'], ['b（野手）']])
})
