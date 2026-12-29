import test from 'node:test'
import assert from 'node:assert/strict'
import { encodeShare, readShare } from '../../app/js/share.js'
import { createStore, draftKey } from '../../app/js/store.js'
import { build, teamOf } from './helpers.js'
import { clean, problems, totals } from '../../app/js/calc.js'

const model = () => build([{ id: 1, contracts: { fld: 2 } }, { id: 2, contracts: { fld: 3 } }])
const b64 = (s) => Buffer.from(s).toString('base64url')

test('§8.2 共有URL: #t= の往復で大会・種別・選手・出す人が保たれる', () => {
  const m = model()
  const team = { ...teamOf(m, [1, 2]), f: { SS: '1' } }
  const hash = encodeShare('pennant', team)
  assert.match(hash, /^#t=[\w-]+$/)
  assert.deepEqual(readShare(m, hash), { team, missing: 0 })
})

test('§8.2 共有URL: 見本の形(同じ JSON の base64url)を読める', () => {
  const hash = '#t=' + b64(JSON.stringify({ c: 'pennant', type: 'hachinai', m: [['1', 'nor', 2]], f: {} }))
  assert.deepEqual(readShare(model(), hash), { team: { type: 'hachinai', m: [['1', 'fld', 2]], f: {} }, missing: 0 })
})

test('§8.2 古い共有URL: 今のデータに無い選手の人数を返す', () => {
  const hash = '#t=' + b64(JSON.stringify({ c: 'pennant', m: [['1', 'fld', 1], ['998', 'fld', 1], ['999', 'two', 2], ['999', 'two', 2]] }))
  const r = readShare(model(), hash)
  assert.equal(r.missing, 2)
  assert.deepEqual(r.team.m, [['1', 'fld', 1]])
})

test('§8.2 壊れた共有URL・違う大会は null。#t= 以外は対象外', () => {
  const m = model()
  for (const h of ['', '#x', '#t=', '#t=!!', '#t=A', '#t=' + b64('{'), '#t=' + b64('null'), '#t=' + b64('1'), '#t=' + b64('{"c":"koshien","m":[]}'), '#t=' + b64('{"m":[]}')]) {
    assert.equal(readShare(m, h), null, h)
  }
  assert.deepEqual(readShare(m, '#t=' + b64('{"c":"pennant","m":{}}')), { team: { type: 'normal', m: [], f: {} }, missing: 0 })
  assert.deepEqual(readShare(m, '#t=' + b64('{"c":"pennant","m":[null]}')), { team: { type: 'normal', m: [], f: {} }, missing: 0 })
})

test('§1.4 保存のキーは cost-tool:draft:{大会の id}', () => {
  assert.equal(draftKey('pennant'), 'cost-tool:draft:pennant')
})

test('§8.2 localStorage が使えない時も例外を出さない', () => {
  const denied = createStore(() => { throw new Error('SecurityError') })
  assert.equal(denied.get('cost-tool:x'), null)
  assert.equal(denied.set('cost-tool:x', '1'), false)
  const full = createStore(() => ({ getItem: () => null, setItem: () => { throw new Error('Quota') }, removeItem: () => { throw new Error('x') } }))
  assert.equal(full.set('cost-tool:x', '1'), false)
  assert.doesNotThrow(() => full.remove('cost-tool:x'))
})

/* cmd_3106/subtask_3106m §5・§8.2: 共有URLと保存の値は、型を確かめてから使う */
const pitchers = () => build([1, 2, 3, 4].map((id) => ({ id, set: 'hachinai6.1', pool: 'hachinai', contracts: { pit: 1 }, kinds: ['pitcher'] })))
const share = (o) => '#t=' + b64(JSON.stringify({ c: 'pennant', type: 'normal', ...o }))

test('§8.2 型: 契約が文字列でない共有URLでも、外の世界の投手の警告が消えない', () => {
  const m = pitchers()
  const r = readShare(m, share({ m: [1, 2, 3, 4].map((i) => [String(i), ['pit'], 1]) }))
  assert.deepEqual(r.team.m.map((x) => x[1]), ['pit', 'pit', 'pit', 'pit'])
  assert.deepEqual(problems(m, totals(m, r.team)), ['外の世界の投手 3人まで'])
})

test('§8.2 型: 選手の id が文字列でない行は使わず、例外にしない', () => {
  const m = model()
  for (const id of [['1'], 1, { toString: 1 }, null, true]) {
    const r = readShare(m, share({ m: [[id, 'fld', 1], ['2', 'fld', 1]] }))
    assert.deepEqual([r.team.m, r.missing], [[['2', 'fld', 1]], 0], JSON.stringify(id))
    assert.deepEqual(clean(m, { m: [[id, 'fld', 1]] }).m, [], JSON.stringify(id))
  }
})

test('§8.2 型: 出す人の id が文字列でない時は置かず、例外にしない', () => {
  const m = model()
  for (const id of [['1'], 1, { toString: 1 }]) {
    assert.deepEqual(clean(m, { m: [['1', 'fld', 1]], f: { SS: id } }).f, {}, JSON.stringify(id))
  }
})

test('§8.2 型: 1軍2軍・種別・大会の id が文字列や数の違う形なら、決まった値か null（現状の固定）', () => {
  const m = model()
  for (const bad of [['2'], '2', { toString: 1 }]) assert.equal(clean(m, { m: [['1', 'fld', bad]] }).m[0][2], 1)
  for (const bad of [['hachinai'], { toString: 1 }, 1]) assert.equal(clean(m, { type: bad }).type, 'normal')
  for (const bad of [['pennant'], { toString: 1 }]) assert.equal(readShare(m, share({ c: bad, m: [] })), null)
})
