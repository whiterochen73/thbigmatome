// Test Basis: context/thbig-team-builder-design.md §2（合言葉）・§5（CSP）・§8.3。見た目は画面側の app/app.css に合わせる
// 本物の nginx に向けて順に走らせる。回数の制限を使うので、429 の試験は最後に置く（run_browser.py が版ごとに制限を消す）
const fs = require('node:fs')
const path = require('node:path')
const { test, expect } = require('@playwright/test')

const URL_ = process.env.GATE_URL
const WORD = process.env.GATE_WORD
const words = require('../fixtures/words.json')
const GATE = path.join(__dirname, '../../gate')
const ACC = 'rgb(23, 74, 126)'
const BAD = 'rgb(161, 35, 26)'
const INK = 'rgb(27, 32, 38)'

async function watch(page) {
  const log = { csp: [], requests: [], errors: [] }
  page.on('request', (r) => log.requests.push(r))
  page.on('pageerror', (e) => log.errors.push(e.message))
  await page.exposeFunction('__csp', (v) => log.csp.push(v))
  await page.addInitScript(() => addEventListener('securitypolicyviolation', (e) => window.__csp(`${e.violatedDirective} ${e.blockedURI}`)))
  return log
}

const sent = (log) => log.requests.filter((r) => r.url().endsWith('/enter'))

async function submit(page, word) {
  await page.fill('#word', word)
  await page.click('#enter')
}

/* 失敗の後: 文が出て、ボタンが戻り、入力が全部選ばれている */
async function failed(page, text, word) {
  await expect(page.locator('#message')).toHaveText(text)
  await expect(page.locator('#enter')).toBeEnabled()
  await expect(page.locator('#word')).toBeFocused()
  expect(await page.$eval('#word', (e) => [e.selectionStart, e.selectionEnd, e.value.length])).toEqual([0, word.length, word.length])
}

const styleOf = (page, selector, props) =>
  page.$eval(selector, (e, keys) => Object.fromEntries(keys.map((k) => [k, getComputedStyle(e)[k]])), props)

/* 文字と背景の明るさの比 */
const contrast = (page, selector) => page.$eval(selector, (el) => {
  const rgb = (s) => s.match(/[\d.]+/g).map(Number)
  const lum = ([r, g, b]) => {
    const f = (c) => { const x = c / 255; return x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4 }
    return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
  }
  const bgOf = (node) => {
    for (; node; node = node.parentElement) {
      const c = rgb(getComputedStyle(node).backgroundColor)
      if (c.length < 4 || c[3] > 0) return c
    }
    return [255, 255, 255]
  }
  const [a, b] = [lum(rgb(getComputedStyle(el).color)), lum(bgOf(el))].sort((x, y) => y - x)
  return (a + 0.05) / (b + 0.05)
})

test('合言葉の後も # が残り、共有した編成が開く', async ({ page, browser }) => {
  const log = await watch(page)
  await page.goto(URL_)
  await submit(page, ` ${WORD}　`)
  await page.locator('#app:not([hidden])').waitFor()
  await page.click('#showall')
  for (const i of [0, 1]) await page.locator('#list [data-act=add]').nth(i).click()
  if (page.viewportSize().width < 1000) await page.click('#tabs [data-tab=t]')
  await page.click('#share')
  const shared = await page.inputValue('#url')
  expect(shared.startsWith(URL_ + '#t=')).toBe(true)
  const draft = () => localStorage.getItem('cost-tool:draft:pennant')
  const team = await page.evaluate(draft)
  expect(JSON.parse(team).m).toHaveLength(2)

  // Cookie も保存した編成も無い人が、共有 URL を開く
  const ctx = await browser.newContext({ viewport: page.viewportSize(), ignoreHTTPSErrors: true })
  const other = await ctx.newPage()
  const otherLog = await watch(other)
  await other.goto(shared)
  await expect(other.locator('h1')).toHaveText('コスト検索・チーム編成')
  expect(other.url()).toBe(shared)
  await submit(other, WORD)
  await other.locator('#app:not([hidden])').waitFor()
  await expect.poll(() => other.evaluate(draft)).toBe(team)
  // # の中身はサーバーへ送られない
  expect(otherLog.requests.map((r) => r.url()).filter((u) => u.includes('t=') && !u.includes('#'))).toEqual([])
  expect([...log.csp, ...otherLog.csp, ...log.errors, ...otherLog.errors]).toEqual([])
  await ctx.close()
})

test('見た目: 画面側と同じ色で明るい配色に固定し、はみ出さず、押せる大きさがある', async ({ page }, info) => {
  const log = await watch(page)
  await page.emulateMedia({ colorScheme: 'dark' })
  await page.goto(URL_)
  expect((await styleOf(page, 'body', ['backgroundColor', 'color', 'colorScheme']))).toEqual(
    { backgroundColor: 'rgb(255, 255, 255)', color: INK, colorScheme: 'light' })
  expect(await styleOf(page, '#enter', ['backgroundColor', 'borderTopColor', 'borderTopLeftRadius'])).toEqual(
    { backgroundColor: 'rgb(255, 255, 255)', borderTopColor: 'rgb(138, 148, 158)', borderTopLeftRadius: '4px' })
  await expect(page.locator('#word')).toHaveAttribute('type', 'text')
  // iOS は 16px 未満の入力欄に触れると画面を拡大する
  expect(parseFloat((await styleOf(page, '#word', ['fontSize'])).fontSize)).toBeGreaterThanOrEqual(16)

  await page.focus('#word')
  await page.keyboard.press('Tab')
  expect(await styleOf(page, '#enter', ['outlineStyle', 'outlineWidth', 'outlineColor'])).toEqual(
    { outlineStyle: 'solid', outlineWidth: '2px', outlineColor: ACC })

  await page.route('**/enter', (r) => r.fulfill({ status: 401 }))
  await submit(page, 'machigai-no-kotoba')
  await expect(page.locator('#message')).toHaveText('合言葉が違います')
  expect((await styleOf(page, '#message', ['color'])).color).toBe(BAD)
  for (const s of ['h1', '#enter', '#word', '#message']) expect(await contrast(page, s), s).toBeGreaterThanOrEqual(4.5)
  for (const s of ['#word', '#enter']) {
    const box = await page.locator(s).boundingBox()
    expect(box.width, s).toBeGreaterThanOrEqual(44)
    expect(box.height, s).toBeGreaterThanOrEqual(44)
    expect(box.x + box.width, s).toBeLessThanOrEqual(page.viewportSize().width)
  }
  expect(await page.evaluate(() => document.documentElement.scrollWidth - innerWidth)).toBeLessThanOrEqual(0)
  expect(log.requests.map((r) => r.url()).filter((u) => u.endsWith('/favicon.ico'))).toEqual([])
  expect([...log.csp, ...log.errors]).toEqual([])
  if (process.env.GATE_SHOTS) {
    const name = info.project.name === 'sp390' ? 'gate-sp.png' : 'gate-pc.png'
    await page.screenshot({ path: path.join(process.env.GATE_SHOTS, name) })
  }
})

test('401: 文が出て、入力し直せる', async ({ page }) => {
  const log = await watch(page)
  await page.goto(URL_)
  await submit(page, 'machigai-401')
  await failed(page, '合言葉が違います', 'machigai-401')
  expect(log.csp).toEqual([])
})

test('通信の失敗とそのほかの応答: 文が出て、入力し直せる', async ({ page }) => {
  const log = await watch(page)
  await page.goto(URL_)
  await page.route('**/enter', (r) => r.abort())
  await submit(page, 'machigai-net')
  await failed(page, 'つながりません', 'machigai-net')
  await page.unroute('**/enter')
  await page.route('**/enter', (r) => r.fulfill({ status: 502 }))
  await submit(page, 'machigai-502')
  await failed(page, 'つながりません', 'machigai-502')
  expect([...log.csp, ...log.errors]).toEqual([])
})

test('連打しても送るのは 1 回', async ({ page }) => {
  const log = await watch(page)
  await page.goto(URL_)
  let release
  const held = new Promise((r) => { release = r })
  await page.route('**/enter', async (r) => { await held; await r.fulfill({ status: 401 }) })
  await submit(page, 'renda-no-kotoba')
  await expect(page.locator('#enter')).toBeDisabled()
  for (let i = 0; i < 3; i++) {
    await page.press('#word', 'Enter')
    await page.click('#enter', { force: true })
    await page.evaluate(() => document.getElementById('gate').requestSubmit())
  }
  release()
  await expect(page.locator('#enter')).toBeEnabled()
  expect(sent(log)).toHaveLength(1)
})

test('ブラウザが送る X-Word が words.json の全部と一致する', async ({ page }) => {
  const got = []
  await page.route('**/enter', (r) => { got.push(r.request().headers()['x-word']); return r.fulfill({ status: 401 }) })
  await page.goto(URL_)
  for (const [i, w] of words.entries()) {
    await submit(page, w.input)
    await expect.poll(() => got.length).toBe(i + 1)
    await expect(page.locator('#enter')).toBeEnabled()
  }
  expect(words.length).toBeGreaterThan(0)
  expect(got).toEqual(words.map((w) => w.sha256))
})

test('http で開いた時も、失敗の文が出る', async ({ page }) => {
  const log = await watch(page)
  const types = { html: 'text/html; charset=utf-8', css: 'text/css', js: 'text/javascript', svg: 'image/svg+xml' }
  await page.route('http://gate.test/**', (r) => {
    const name = new URL(r.request().url()).pathname.replace('/cost/', '') || 'gate.html'
    const file = path.join(GATE, name)
    if (!fs.existsSync(file)) return r.fulfill({ status: 404 })
    return r.fulfill({ body: fs.readFileSync(file), contentType: types[name.split('.').pop()] })
  })
  await page.goto('http://gate.test/cost/')
  expect(await page.evaluate(() => isSecureContext)).toBe(false)
  await submit(page, 'http-no-kotoba')
  await failed(page, 'つながりません', 'http-no-kotoba')
  expect(sent(log)).toHaveLength(0)
  expect(log.errors).toEqual([])
})

test('429: 文が出て、入力し直せる', async ({ page }) => {
  const log = await watch(page)
  await page.goto(URL_)
  let text = ''
  let word = ''
  for (let i = 0; i < 10 && text !== 'しばらく待ってから入れてください'; i++) {
    word = `machigai-429-${i}`
    await Promise.all([page.waitForResponse((r) => r.url().endsWith('/enter')), submit(page, word)])
    await expect(page.locator('#enter')).toBeEnabled()
    text = await page.locator('#message').innerText()
  }
  await failed(page, 'しばらく待ってから入れてください', word)
  expect(log.csp).toEqual([])
})
