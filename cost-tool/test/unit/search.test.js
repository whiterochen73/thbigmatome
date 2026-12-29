import test from 'node:test'
import assert from 'node:assert/strict'
import { search, blankFilter, view, SORTS, chipLabels } from '../../app/js/calc.js'
import { build, card, competition, teamOf } from './helpers.js'

const F = (o = {}) => ({ ...blankFilter(), ...o })
const none = { type: 'normal', m: [], f: {} }
const run = (m, o, sort = 'no', team = none) => search(m, F(o), sort, team).map((e) => e.id)
const def = (range, error = 'B', position = 'SS') => [card('fielder', { defenses: [{ position, range, error, throwing: null, condition: null }] })]

test('§7-1 絞り込みは条件に合う全員を返す(件数を切らない)', () => {
  const m = build(Array.from({ length: 500 }, (_, i) => ({ id: i + 1, contracts: { fld: (i % 10) + 1 } })))
  assert.equal(run(m, {}).length, 500)
  assert.equal(run(m, { max: '5' }).length, 250)
  assert.equal(run(m, { min: '3', max: '3' }).length, 50)
})

test('§7-2 最初の並びはプール順、その中は背番号順', () => {
  const m = build([
    { id: 1, pool: 'kanso', number: '1' }, { id: 2, pool: 'touhou', number: '10' }, { id: 3, pool: 'touhou', number: '9' },
    { id: 4, pool: 'ap', number: '1' }, { id: 5, pool: 'pm', number: '001' }, { id: 6, pool: 'tamayomi', number: '1' },
    { id: 7, pool: 'hachinai', number: '1' },
  ])
  assert.deepEqual(run(m, {}), ['3', '2', '7', '6', '5', '4', '1'])
})

test('§7-3 並び順の選択肢は決めた一覧と一致する', () => {
  assert.deepEqual(SORTS.map((s) => [s.value, s.label]), [
    ['no', 'プール順'], ['ca', 'コストが低い順'], ['cd', 'コストが高い順'], ['sp', '走力順'], ['df', '守備力順'], ['nm', '名前順'],
  ])
})

test('§7 並び: コストは 1 つの値だけで並べ、同じ値はプール順。コストの無い人は最後', () => {
  const m = build([
    { id: 1, contracts: { fld: 5 } }, { id: 2, contracts: {}, fieldCost: null }, { id: 3, contracts: { fld: 3 } }, { id: 4, contracts: { fld: 5 }, number: '0' },
  ])
  assert.deepEqual(run(m, {}, 'ca'), ['3', '4', '1', '2'])
  assert.deepEqual(run(m, {}, 'cd'), ['4', '1', '3', '2'])
})

test('§7 走力順・守備力順・名前順', () => {
  const m = build([
    { id: 1, name: 'うえ', cards: def(1).map((c) => ({ ...c, speed: 2 })) },
    { id: 2, name: 'あお', cards: def(5).map((c) => ({ ...c, speed: null })) },
    { id: 3, name: 'いけ', cards: def(3).map((c) => ({ ...c, speed: 5 })) },
  ])
  assert.deepEqual(run(m, {}, 'sp'), ['3', '1', '2'])
  assert.deepEqual(run(m, {}, 'df'), ['2', '3', '1'])
  assert.deepEqual(run(m, {}, 'nm'), ['2', '3', '1'])
})

test('§3.5 コストの条件: 別の契約が範囲に入る人も出し、その契約の値を返す', () => {
  const m = build([{ id: 1, contracts: { two: 10, pit: 4, fld: 6 }, kinds: ['pitcher', 'fielder'] }])
  assert.deepEqual(view(m.byId.get('1'), F({ max: '5' })), { k: 'pit', v: 4, in: true })
  assert.deepEqual(view(m.byId.get('1'), F({ max: '5', role: 'f' })), { k: 'two', v: null, in: false })
  assert.deepEqual(run(m, { max: '5' }), ['1'])
  assert.deepEqual(run(m, { max: '5', pos: 'SS' }), [])
})

test('§8.2 コストの無い人はコストの条件を付けると対象外、付けなければ出る', () => {
  const m = build([{ id: 1, contracts: {}, fieldCost: null }])
  assert.deepEqual(run(m, {}), ['1'])
  assert.deepEqual(run(m, { min: '0' }), [])
  assert.deepEqual(run(m, { max: '999' }), [])
})

test('条件: 守備位置・守備力・失策・投打・走力・外の世界・プール・名前・背番号・同キャラ', () => {
  const m = build([
    { id: 1, name: '霧雨 魔理沙', number: '05', cards: def(4, 'A').map((c) => ({ ...c, number: '05', speed: 4, throws: 'left', bats: 'left' })), character: 'x' },
    { id: 2, name: 'ハクレイ', set: 'hachinai6.1', pool: 'hachinai', cards: def(2, 'D', '2B'), character: 'x' },
  ])
  assert.deepEqual(run(m, { pos: 'SS' }), ['1'])
  assert.deepEqual(run(m, { range: '3' }), ['1'])
  assert.deepEqual(run(m, { err: 'A' }), ['1'])
  assert.deepEqual(run(m, { err: 'D' }), ['1', '2'])
  assert.deepEqual(run(m, { throws: '左' }), ['1'])
  assert.deepEqual(run(m, { bats: '右' }), ['2'])
  assert.deepEqual(run(m, { speed: '4' }), ['1'])
  assert.deepEqual(run(m, { outside: 'only' }), ['2'])
  assert.deepEqual(run(m, { outside: 'none' }), ['1'])
  assert.deepEqual(run(m, { pool: ['hachinai'] }), ['2'])
  assert.deepEqual(run(m, { q: 'まりさ' }), [])
  assert.deepEqual(run(m, { q: '魔理沙' }), ['1'])
  assert.deepEqual(run(m, { q: 'はくれい' }), ['2'])
  assert.deepEqual(run(m, { q: '０５' }), ['1'])
  assert.deepEqual(run(m, { q: '5' }), [])
  assert.deepEqual(run(m, { same: 'x' }, 'no', teamOf(m, [1])), ['1'])
})

test('条件の表示: 選んだ条件がすべてラベルになる', () => {
  const m = build([{ id: 1 }])
  const labels = chipLabels(m, F({ role: 'p', min: '1', max: '5', pos: 'C', pool: ['ap', 'tamayomi'], q: 'a' })).map((x) => x[1])
  assert.deepEqual(labels, ['投手', 'コスト 1以上', 'コスト 5以下', '守備 C', '球詠・AP', '「a」'])
  assert.equal(competition().pools.length, 6)
})
