import test from 'node:test'
import assert from 'node:assert/strict'
import { encodeShare, readShare } from '../../app/js/share.js'
import { createStore, draftKey } from '../../app/js/store.js'
import { build, teamOf } from './helpers.js'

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
