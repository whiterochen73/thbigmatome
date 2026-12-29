// Test Basis: cmd_3106/subtask_3106m（読み込み中・失敗の表示、壊れた保存）・thbig-team-builder-design.md §5・§8.2
import { test, expect } from '@playwright/test'
import { startServer } from './server.js'
import { watch, ready, draft } from './helpers.js'

let server
test.beforeAll(async () => { server = await startServer() })
test.afterAll(async () => { await server.close() })
test.beforeEach(() => { server.state.status = {}; server.state.once = {}; server.state.requests.length = 0 })

const hang = (page, glob) => page.route(glob, () => {})
const script = (page, glob, body) => page.route(glob, (route) => route.fulfill({ contentType: 'text/javascript', body }))
const loading = async (page) => {
  await expect(page.locator('#status')).toBeVisible()
  await expect(page.locator('#statusmsg')).toHaveText('読み込み中')
  await expect(page.locator('#retry')).toBeHidden()
  await expect(page.locator('#app')).toBeHidden()
}
const failed = async (page, reason) => {
  await expect(page.locator('#statusmsg')).toHaveText('データを読み込めません')
  await expect(page.locator('#status')).toHaveAttribute('data-reason', reason)
  await expect(page.locator('#retry')).toBeVisible()
  await expect(page.locator('#app')).toBeHidden()
}

for (const glob of ['**/js/main.js', '**/js/calc.js', '**/data/cards.json', '**/competitions/pennant.json']) {
  test(`取得が返らない(${glob}): 読み込み中を出し、20 秒で文と再読み込みのボタン`, async ({ page }) => {
    const log = await watch(page)
    await page.clock.install()
    await hang(page, glob)
    await page.goto(server.url, { waitUntil: 'commit' })
    await loading(page)
    await page.clock.fastForward(19000)
    await loading(page)
    await page.clock.fastForward(1100)
    await failed(page, 'timeout')
    expect(log.csp).toEqual([])
  })
}

for (const path of ['js/main.js', 'js/calc.js', 'js/views.js']) {
  test(`JS の取得が失敗する(${path}): 文と再読み込みのボタン`, async ({ page }) => {
    const log = await watch(page)
    server.state.status = { [path]: 500 }
    await page.goto(server.url)
    await failed(page, 'script')
    server.state.status = {}
    await page.click('#retry')
    await ready(page)
    await expect(page.locator('#status')).toBeHidden()
    expect(log.csp).toEqual([])
  })
}

test('JS が壊れている(構文エラー): 文と再読み込みのボタン', async ({ page }) => {
  await script(page, '**/js/derive.js', 'export const =')
  await page.goto(server.url)
  await failed(page, 'script')
})

test('失敗の理由は、後から 20 秒が過ぎても書き替わらない', async ({ page }) => {
  await page.clock.install()
  server.state.status = { 'js/calc.js': 500 }
  await page.goto(server.url)
  await failed(page, 'script')
  await page.clock.fastForward(21000)
  await failed(page, 'script')
})

test('データの取得が失敗する: 理由は data', async ({ page }) => {
  server.state.status = { 'data/cards.json': 500 }
  await page.goto(server.url)
  await failed(page, 'data')
})

test('起動中の例外: 文と再読み込みのボタン。作りかけの画面は出さない', async ({ page }) => {
  await script(page, '**/js/views.js', 'export const esc = (s) => s\nexport const createViews = () => { throw new Error("boom") }')
  await page.goto(server.url)
  await failed(page, 'exception')
})

test('再読み込みのボタンは、共有URLの # を残す', async ({ page }) => {
  server.state.once = { 'data/cards.json': 500 }
  const hash = '#t=' + Buffer.from(JSON.stringify({ c: 'pennant', type: 'normal', m: [['164', 'fld', 1]], f: {} })).toString('base64url')
  await page.goto(server.url + hash)
  await failed(page, 'data')
  await page.evaluate(() => { window.before = true })
  const nav = page.waitForRequest((r) => r.isNavigationRequest())
  await page.click('#retry')
  await nav
  await ready(page)
  expect(await page.evaluate(() => window.before)).toBeUndefined()
  /* # が残っていれば、共有された編成が入る */
  expect((await draft(page))?.m).toEqual([['164', 'fld', 1]])
})

test('20 秒の後にデータが届いたら、画面を出して文を消す', async ({ page }) => {
  await page.clock.install()
  let release
  const gate = new Promise((r) => { release = r })
  await page.route('**/data/cards.json', async (route) => { await gate; await route.continue() })
  await page.goto(server.url, { waitUntil: 'commit' })
  await loading(page)
  await page.clock.fastForward(20100)
  await failed(page, 'timeout')
  release()
  /* 失敗の表示が出た後なので、ready() は使わない */
  await page.locator('#app:not([hidden])').waitFor()
  await expect(page.locator('#status')).toBeHidden()
})

test('boot.js も取れない時: 読み込み中を出し、20 秒の後に失敗の文と再読み込みのリンク', async ({ page }) => {
  server.state.status = { 'js/boot.js': 500 }
  await page.goto(server.url)
  await expect(page.locator('#statusmsg')).toHaveText('読み込み中')
  await expect(page.locator('#retry')).toBeHidden()
  await expect(page.locator('#statuslate')).toBeHidden()
  await expect(page.locator('#retry')).toBeVisible({ timeout: 25000 })
  await expect(page.locator('#statuslate')).toHaveText('データを読み込めません')
  await expect(page.locator('#statuslate')).toBeVisible()
  await expect(page.locator('#statusmsg')).toBeHidden()
})

for (const [name, saved] of [
  ['id が toString を持つ物', '{"m":[[{"toString":1},"fld",1]]}'],
  ['出す人が toString を持つ物', '{"m":[],"f":{"SS":{"toString":1}}}'],
  ['JSON でない', '{{'],
  ['深すぎる入れ子', '['.repeat(100000) + ']'.repeat(100000)],
]) {
  test(`壊れた保存(${name}): その保存を使わずに起動する`, async ({ page }) => {
    const log = await watch(page)
    await page.addInitScript((v) => localStorage.setItem('cost-tool:draft:pennant', v), saved)
    await page.goto(server.url)
    await ready(page)
    await expect(page.locator('#status')).toBeHidden()
    expect(log.errors).toEqual([])
  })
}

test('壊れた共有URL(id が toString を持つ物): 起動する', async ({ page }) => {
  const log = await watch(page)
  const hash = '#t=' + Buffer.from('{"c":"pennant","m":[[{"toString":1},"fld",1]]}').toString('base64url')
  await page.goto(server.url + hash)
  await ready(page)
  expect(log.errors).toEqual([])
})
