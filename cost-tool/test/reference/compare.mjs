/* reference の全件で、合計・契約・並び・絞り込み・詳細が見本と一致するかを照合する(手元の確認用)。
   使い方: node test/reference/compare.mjs <reference のフォルダー> <見本の index.html の写し> <見本の entries の JSON> */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { pathToFileURL } from 'node:url'
import { chromium } from '@playwright/test'
import { deriveEntries } from '../../app/js/derive.js'
import { startServer } from '../e2e/server.js'

const [refDir, mockHtml, mockEntries] = process.argv.slice(2)
if (!mockEntries) throw new Error('引数が足りない')
const read = (p) => JSON.parse(readFileSync(p, 'utf8'))
const diffs = []
const orderOnly = { select: new Set(), detail: 0, role: 0, outside: 0 }
const note = (what, a, b) => { if (diffs.length < 40) diffs.push({ what, mock: a, app: b }); diffs.total = (diffs.total ?? 0) + 1 }
let checks = 0
const same = (what, a, b) => { checks++; if (JSON.stringify(a) !== JSON.stringify(b)) note(what, a, b) }

/* 1. 導いた値 */
const comp = read(new URL('../../app/competitions/pennant.json', import.meta.url))
const mine = deriveEntries(read(`${refDir}/cards.json`), read(`${refDir}/costs/pennant.json`), comp)
const old = new Map(read(mockEntries).map((e) => [e.id, e]))
const seriesOf = new Map(mine.map((e) => [e.id, e.series]))
same('人数', old.size, mine.length)
for (const e of mine) {
  const o = old.get(e.id)
  if (!o) { note('見本に無い id', null, e.id); continue }
  for (const k of ['name', 'variant', 'set', 'pool', 'nos', 'char', 'pit', 'fld', 'def', 'fc', 'throws', 'bats', 'speed', 'start', 'relief']) same(`${e.id} ${k}`, o[k], e[k])
  same(`${e.id} con`, Object.entries(o.con).sort(), Object.entries(e.con).sort())
  same(`${e.id} defense`, Object.entries(o.defense).sort(), Object.entries(e.defense).sort())
  same(`${e.id} cond`, [...o.cond].sort(), [...e.cond].sort())
}
console.log(`derive: ${mine.length} 人、確認 ${checks}、差 ${diffs.total ?? 0}`)
const derived = diffs.total ?? 0

/* 2. 画面 */
const server = await startServer({ dataDir: resolve(refDir) })
const browser = await chromium.launch()
const logs = new WeakMap()
/* 画面が出ない時は、どちらのページで何が起きたかを出す */
const shown = async (page) => {
  try {
    await page.locator('#app:not([hidden])').waitFor()
  } catch (e) {
    const state = await page.evaluate(() => ({ url: location.href.slice(0, 120), status: { ...document.getElementById('status')?.dataset }, ready: document.readyState, ids: [...document.body.children].map((c) => `${c.id}${c.hidden ? '(hidden)' : ''}`).join(' ') }))
    console.log('画面が出ない', JSON.stringify(state), logs.get(page).slice(-12))
    throw e
  }
}
/* gate は見本の合言葉の画面 */
const open = async (url, gate) => {
  const page = await (await browser.newContext({ viewport: { width: 1440, height: 900 } })).newPage()
  const log = []
  page.on('console', (m) => log.push(`console ${m.type()} ${m.text()}`))
  page.on('pageerror', (e) => log.push(`pageerror ${e.message}`))
  page.on('requestfailed', (r) => log.push(`requestfailed ${r.url().slice(0, 120)} ${r.failure()?.errorText}`))
  page.on('response', (r) => { if (r.status() >= 400) log.push(`response ${r.status()} ${r.url().slice(0, 120)}`) })
  logs.set(page, log)
  await page.goto(url)
  if (gate) { await page.fill('#gate input', 'x'); await page.click('#gate button') }
  await shown(page)
  return page
}
const mock = await open(pathToFileURL(resolve(mockHtml)).href, true)
const app = await open(server.url, false)
const pages = [mock, app]
const text = (p, s) => p.$$eval(s, (a) => a.map((e) => e.textContent.replace(/\s+/g, '')))
const both = async (what, fn) => { const [a, b] = [await fn(mock), await fn(app)]; same(what, a, b); return b }

for (const p of pages) await p.click('#showall')
const listState = async (what) => {
  await both(`${what} 件数`, (p) => text(p, '#count'))
  await both(`${what} 条件`, (p) => text(p, '#chips button'))
  return both(`${what} 一覧`, (p) => p.$$eval('#list li', (a) => a.map((e) => `${e.dataset.id ?? ''}:${e.textContent.replace(/\s+/g, '')}`)))
}
const apply = async (p, f) => {
  if (f.role !== undefined) await p.click(`[data-k=role] [data-v="${f.role}"]`)
  if (f.pos) await p.click(`#pos [data-p="${f.pos}"]`)
  for (const k of ['min', 'max', 'q']) if (f[k] !== undefined) await p.fill('#' + k, f[k])
  for (const k of ['range', 'err', 'throws', 'bats', 'speed', 'outside', 'same']) if (f[k]) await p.selectOption(`[data-f=${k}]`, f[k])
  for (const k of f.pool ?? []) await p.click(`#pools [data-pool="${k}"]`)
}
const reset = async (p) => {
  const all = p.locator('#chips [data-clear="*"]')
  if (await all.count()) await all.click()
  else if (await p.locator('#chips [data-clear]').count()) await p.locator('#chips [data-clear]').click()
}
const filters = [
  {}, { role: 'p' }, { role: 'f' }, ...['P', 'C', '1B', '2B', '3B', 'SS', 'LF', 'CF', 'RF'].map((pos) => ({ pos })),
  { min: '5' }, { max: '3' }, { min: '4', max: '6' }, { min: '12' }, { max: '0' }, { role: 'p', max: '4' }, { role: 'f', max: '4' }, { pos: 'P', max: '4' }, { pos: 'SS', max: '5' },
  { range: '4' }, { err: 'A' }, { err: 'C' }, { pos: 'CF', range: '3', err: 'B' }, { throws: '左' }, { bats: '両' }, { speed: '4' }, { outside: 'only' }, { outside: 'none' },
  { pool: ['ap'] }, { pool: ['pm', 'kanso'] }, { pool: ['tamayomi', 'hachinai'], max: '6' }, { q: '天弓' }, { q: 'はるひ' }, { q: '1' }, { q: '001' }, { q: 'ちるの' },
]
const SORTS = ['no', 'ca', 'cd', 'sp', 'df', 'nm']
let lists = 0
for (const f of filters) {
  for (const p of pages) { await reset(p); await apply(p, f) }
  for (const sort of SORTS) {
    for (const p of pages) await p.selectOption('#sort', sort)
    await listState(`${JSON.stringify(f)} ${sort}`)
    lists++
  }
}
for (const p of pages) { await reset(p); await p.selectOption('#sort', 'no') }
console.log(`list: 条件 ${filters.length} × 並び ${SORTS.length} = ${lists} 通り、ここまでの差 ${(diffs.total ?? 0) - derived}`)

/* 3. 編成。乱数は固定の種 */
let seed = 3106
const rnd = (n) => (seed = (seed * 48271) % 2147483647) % n
const byPool = (f) => mine.filter(f)
const groups = [mine, byPool((e) => e.pool !== 'touhou'), byPool((e) => e.pool === 'hachinai'), byPool((e) => 'two' in e.con || 'opn' in e.con || !Object.keys(e.con).length)]
let teams = 0
for (let n = 0; n < 60; n++) {
  const from = groups[n % groups.length]
  const size = [1, 5, 9, 25, 26, 27, 28, 29, 30, 40, 50, 52][n % 12]
  const ids = new Set()
  while (ids.size < Math.min(size, from.length)) ids.add(from[rnd(from.length)].id)
  const m = [...ids].map((id, i) => { const ks = Object.keys(old.get(id).con); return [id, ks.length ? ks[rnd(ks.length)] : old.get(id).def, i < 30 && rnd(5) ? 1 : 2] })
  const f = {}
  const used = new Set()
  for (const pos of ['C', '1B', '2B', '3B', 'SS', 'LF', 'CF', 'RF', 'DH']) {
    const x = m.find(([id]) => !used.has(id) && (pos === 'DH' || old.get(id).defense[pos]))
    if (x) { f[pos] = x[0]; used.add(x[0]) }
  }
  const team = { type: n % 2 ? 'hachinai' : 'normal', m, f }
  for (const [i, p] of pages.entries()) {
    await p.evaluate(([k, v]) => localStorage.setItem(k, v), [['tb-draft-pennant', 'cost-tool:draft:pennant'][i], JSON.stringify(team)])
    await p.reload()
    await shown(p)
    await p.click('#field summary')
  }
  /* 外の世界の投手・野手の警告は、見本は人数が 3 を超えれば出し、画面は Dugout と同じく全員が片側の時だけ出す。反対側がいる編成は見本の分を外して比べる */
  const out = team.m.filter(([id, , sq]) => sq === 1 && (seriesOf.get(id) === 'original' || !comp.teamTypes.find((t) => t.id === team.type).native.includes(seriesOf.get(id))))
  const oneSide = { 投手: out.every(([, k]) => ['pit', 'rel', 'opn'].includes(k)), 野手: out.every(([, k]) => k === 'fld') }
  await both(`編成${n} 違反`, async (p) => (await text(p, '#warn div, #warn p span')).filter((w) => {
    const side = /^外の世界の(投手|野手)3人まで$/.exec(w)?.[1]
    if (p !== mock || !side || oneSide[side]) return true
    orderOnly.outside++
    return false
  }))
  for (const [what, sel] of [['集計', '#sum div'], ['守備位置', '#board button'], ['1軍2軍', '#members h2, #members .pool'], ['出す人', '#fhead, .fp'], ['タブ', '#tabs [data-tab=t]']]) {
    await both(`編成${n} ${what}`, (p) => text(p, sel))
  }
  /* 所属の行。契約の選択肢は文字から除き、順は別に数える */
  const rowsOf = (p) => p.$$eval('#members .mem', (rows) => rows.map((r) => {
    const c = r.cloneNode(true)
    const opts = [...r.querySelectorAll('option')].map((o) => o.value)
    c.querySelectorAll('select').forEach((x) => x.remove())
    return [c.textContent.replace(/\s+/g, ''), opts]
  }))
  const [ra, rb] = [await rowsOf(mock), await rowsOf(app)]
  same(`編成${n} 所属`, ra.map(([t, o]) => [t, [...o].sort()]), rb.map(([t, o]) => [t, [...o].sort()]))
  ra.forEach(([, o], i) => { if (String(o) !== String(rb[i]?.[1])) orderOnly.select.add(o.join('>') + ' → ' + rb[i][1].join('>')) })
  await both(`編成${n} 選択中の契約`, (p) => p.$$eval('#members select, #fboard select', (a) => a.map((s) => s.value)))
  await both(`編成${n} 守備位置から`, async (p) => {
    await p.click(`#board [data-board=${['P', 'C', 'SS', 'CF'][n % 4]}]`)
    return [await text(p, '#chips button'), await p.$$eval('#list li[data-id]', (a) => a.map((e) => e.dataset.id))]
  })
  teams++
}
console.log(`team: ${teams} 通り、ここまでの差 ${(diffs.total ?? 0) - derived}`)

/* 4. 詳細の表(全員) */
for (const [i, p] of pages.entries()) {
  await p.evaluate((k) => localStorage.removeItem(k), ['tb-draft-pennant', 'cost-tool:draft:pennant'][i])
  await p.reload()
  await shown(p)
  await p.click('#showall')
}
const details = (p) => p.evaluate(() => [...document.querySelectorAll('#list li[data-id]')].map((li) => {
  li.querySelector('.who').click()
  const d = document.querySelector('#detail')
  const rows = [d.querySelector('.dh b').textContent, ...[...d.querySelectorAll('tr')].map((t) => t.textContent)].map((s) => s.replace(/\s+/g, ''))
  d.close()
  return [li.dataset.id, rows]
}))
const a = new Map(await details(mock))
const b = await details(app)
const kinds = {}
for (const [id, rows] of b) {
  for (const [i, row] of rows.entries()) {
    checks++
    /* 見本は特徴・特殊の役割を英語で出している。投手・野手にそろえてから比べる */
    const was = a.get(id)[i].replace(/(?<=[（・])pitcher(?=）)/g, () => { orderOnly.role++; return '投手' }).replace(/(?<=[（・])batter(?=）)/g, () => { orderOnly.role++; return '野手' })
    if (was === row) continue
    const parts = (t) => (t.match(/(二刀流|投手|中継ぎ|オープナー|野手)\d+/g) ?? []).sort()
    if (row.startsWith('コスト') && JSON.stringify(parts(was)) === JSON.stringify(parts(row))) { orderOnly.detail++; continue }
    const injury = row.startsWith('特徴') && row.includes('けがの特徴あり')
    const kind = injury ? 'けがの特徴の文言' : row.slice(0, 4)
    kinds[kind] = (kinds[kind] ?? 0) + 1
    if (!injury) note(`${id} 詳細`, was, row)
  }
}
console.log(`detail: ${b.length} 人、行の差の内訳 ${JSON.stringify(kinds)}`)
await browser.close()
await server.close()
console.log(`見本だけが出す外の世界の投手・野手の警告 ${orderOnly.outside} 件`)
console.log(`役割の表示を読み替えた数 ${orderOnly.role}`)
console.log(`順だけの差: 詳細のコスト欄 ${orderOnly.detail} 件、契約の選択肢の並び [${[...orderOnly.select].join(' | ')}]`)
console.log(`確認 ${checks}、差 ${diffs.total ?? 0}`)
for (const d of diffs.slice(0, 15)) console.log(JSON.stringify(d).slice(0, 400))
process.exitCode = diffs.total ? 1 : 0
