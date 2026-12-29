import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { loadData, RELOAD_KEY, FORMAT } from '../../app/js/load.js'
import { createStore } from '../../app/js/store.js'
import { competition, sampleCards, sampleCosts } from './helpers.js'

const meta = { format: 1, exportedAt: '2026-12-29T15:00:00+09:00' }
const files = () => ({ './competitions/pennant.json': competition(), './data/meta.json': meta, './data/cards.json': sampleCards(), './data/costs/pennant.json': sampleCosts() })
const memory = () => { const o = new Map(); return createStore(() => ({ getItem: (k) => o.get(k) ?? null, setItem: (k, v) => o.set(k, v), removeItem: (k) => o.delete(k) })) }
const fetcher = (table, status = {}) => async (url) => {
  const s = status[url] ?? (url in table ? 200 : 404)
  return { ok: s === 200, status: s, json: async () => table[url] }
}
const env = (over) => { const reloads = []; return { reloads, opts: { competition: 'pennant', fetch: fetcher(files()), reload: () => reloads.push(1), session: memory(), ...over } } }

test('§1.3 データは相対パスで読む', async () => {
  const seen = []
  const f = fetcher(files())
  const { opts } = env({ fetch: (u) => { seen.push(u); return f(u) } })
  const r = await loadData(opts)
  assert.equal(r.status, 'ok')
  assert.ok(seen.length === 4 && seen.every((u) => u.startsWith('./')), seen.join())
})

test('§2.2 403 は 1 回だけ読み直し、繰り返さない', async () => {
  const { opts, reloads } = env({ fetch: fetcher(files(), { './data/cards.json': 403 }) })
  assert.equal((await loadData(opts)).status, 'reload')
  assert.equal((await loadData(opts)).status, 'error')
  assert.equal(reloads.length, 1)
})

test('§2.2 読み込めたら、次の 403 はまた 1 回読み直せる', async () => {
  const session = memory()
  const bad = env({ session, fetch: fetcher(files(), { './data/meta.json': 403 }) })
  await loadData(bad.opts)
  await loadData(env({ session }).opts)
  assert.equal(session.get(RELOAD_KEY), null)
  assert.equal((await loadData(bad.opts)).status, 'reload')
})

test('§2.2 sessionStorage が使えない時は読み直さない(繰り返しを防ぐ)', async () => {
  const session = createStore(() => { throw new Error('denied') })
  const { opts, reloads } = env({ session, fetch: fetcher(files(), { './data/cards.json': 403 }) })
  assert.equal((await loadData(opts)).status, 'error')
  assert.equal(reloads.length, 0)
})

test('データの取得の失敗: 404・500・通信の失敗・壊れた JSON・形の番号違いは error', async () => {
  const cases = [
    fetcher(files(), { './data/cards.json': 404 }),
    fetcher(files(), { './data/meta.json': 500 }),
    async () => { throw new TypeError('network') },
    async () => ({ ok: true, status: 200, json: async () => { throw new SyntaxError('x') } }),
    fetcher({ ...files(), './data/cards.json': { ...sampleCards(), format: 2 } }),
    fetcher({ ...files(), './data/costs/pennant.json': { format: 1 } }),
  ]
  for (const f of cases) {
    const { opts, reloads } = env({ fetch: f })
    assert.equal((await loadData(opts)).status, 'error')
    assert.equal(reloads.length, 0)
  }
})

test('§4.6 version.json の dataFormat は画面が読める形の番号と同じ', () => {
  const version = JSON.parse(readFileSync(new URL('../../app/version.json', import.meta.url), 'utf8'))
  assert.equal(version.dataFormat, FORMAT)
})
