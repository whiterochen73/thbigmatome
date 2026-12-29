// Test Basis: thbig-team-builder-design.md §5・§7・§8.2
import { test, expect } from '@playwright/test'
import { readFileSync } from 'node:fs'
import { startServer } from './server.js'
import { watch, setConfig, ready, isPc, tab, listIds, draft, expectClean, overflow } from './helpers.js'

let server
test.beforeAll(async () => { server = await startServer() })
test.afterAll(async () => { await server.close() })
test.beforeEach(() => { server.state.status = {}; server.state.once = {}; server.state.requests.length = 0 })

const open = async (page, url = server.url) => { await page.goto(url); await ready(page) }
const TOTAL = 14

for (const initialList of ['button', 'all']) {
  for (const icons of ['all', 'none']) {
    test(`§8.2-4 initialList=${initialList} icons=${icons}: はみ出し・操作できない部品・CSP 違反が無い`, async ({ page }) => {
      const log = await watch(page)
      await setConfig(page, { initialList, icons })
      await open(page)
      if (initialList === 'button') {
        await expect(page.locator('#showall')).toHaveText(`全員を表示 ${TOTAL}人`)
        expect(await listIds(page)).toEqual([])
        await expectClean(page, '最初')
        await page.click('#showall')
      }
      expect((await listIds(page)).length).toBe(TOTAL)
      expect(await page.locator('svg').count() > 0).toBe(icons === 'all')
      await expectClean(page, '一覧')
      await page.locator('#list .who').first().click()
      await expectClean(page, '詳細')
      await page.click('#detail [data-d=close]')
      for (const i of [0, 1, 2]) await page.locator('#list [data-act=cmp]').nth(i).click()
      await expectClean(page, '見比べの帯')
      await page.click('#tray [data-tray=open]')
      await expectClean(page, '見比べ')
      await page.click('#compare [data-d=close]')
      await page.click('#tray [data-tray=clear]')
      for (let i = 0; i < TOTAL; i++) await page.locator('#list [data-act=add]').nth(i).click()
      await expectClean(page, '全員を入れた一覧')
      await tab(page, 't')
      await page.click('#field summary')
      await page.click('#share')
      await expectClean(page, '組む')
      await page.locator('#members [data-act=squad]').first().click()
      await expectClean(page, '2軍あり')
      if (icons === 'none') {
        await expect(page.locator('#members [data-act=add]').first()).toHaveText('−')
        await expect(page.locator('#members [data-act=add]').first()).toHaveAttribute('aria-label', /を外す$/)
      }
      expect(log.csp).toEqual([])
      expect(log.errors).toEqual([])
      expect(log.requests.filter((u) => !u.startsWith(server.url))).toEqual([])
    })
  }
}

test('§7-1・§7-2 絞り込みは条件に合う全員、件数と合う。最初の並びはプール順と背番号順', async ({ page }) => {
  await open(page)
  await page.click('#showall')
  const rows = () => page.$$eval('#list li[data-id]', (a) => a.map((li) => [li.querySelector('.who .meta:last-child').textContent, li.querySelector('.no').textContent]))
  const order = await rows()
  const rank = (t) => ['東方', 'ハチナイ', '球詠', 'PM', 'AP', '完走カード'].findIndex((p) => t.includes(p))
  const keys = order.map(([meta, no]) => rank(meta) * 10000 + parseInt(no, 10))
  expect(keys).toEqual([...keys].sort((a, b) => a - b))
  await page.fill('#max', '5')
  const costs = await page.$$eval('#list li .c', (a) => a.map((e) => +e.firstChild.textContent))
  expect(costs.every((c) => c <= 5)).toBe(true)
  await expect(page.locator('#count b')).toHaveText(String((await listIds(page)).length))
  await expect(page.locator('#count')).toContainText('コスト「-」1人は対象外')
  await page.click('[data-k=role] [data-v=f]')
  await page.click('#pos [data-p=SS]')
  await expect(page.locator('#chips [data-clear]:not([data-clear="*"])')).toHaveText(['野手 ×', 'コスト 5以下 ×', '守備 SS ×'])
  await page.click('#chips [data-clear="*"]')
  expect((await listIds(page)).length).toBe(TOTAL)
})

test('§7-3 並び順の選択肢は決めた一覧と一致する', async ({ page }) => {
  await open(page)
  await expect(page.locator('#sort option')).toHaveText(['プール順', 'コストが低い順', 'コストが高い順', '走力順', '守備力順', '名前順'])
  await page.click('#showall')
  await page.selectOption('#sort', 'cd')
  const cs = await page.$$eval('#list li .c', (a) => a.map((e) => (e.firstChild.textContent === '-' ? -1 : +e.firstChild.textContent)))
  expect(cs).toEqual([...cs].sort((a, b) => b - a))
  await expect(page.locator('#list li.pool')).toHaveCount(0)
})

test('§8.2 編成・契約・出す人が再読み込み後も残り、共有URLで同じ編成になる', async ({ page, browser }) => {
  await open(page)
  await page.fill('#q', '有原'); await page.click('#list [data-act=add]')
  await page.fill('#q', '紫安'); await page.click('#list [data-act=add]')
  await page.fill('#q', '')
  await tab(page, 't')
  await page.locator('#members [data-con]').selectOption('rel')
  await page.click('#field summary')
  await page.selectOption('[data-fpos=DH]', '433')
  const before = await draft(page)
  expect(before).toEqual({ type: 'normal', m: [['164', 'rel', 1], ['433', 'fld', 1]], f: { DH: '433' } })
  expect(await page.evaluate(() => Object.keys(localStorage))).toEqual(['cost-tool:draft:pennant'])
  await page.reload(); await ready(page)
  expect(await draft(page)).toEqual(before)

  await tab(page, 't')
  await page.click('#share')
  const url = await page.inputValue('#url')
  expect(url.startsWith(server.url + '#t=')).toBe(true)
  const ctx = await browser.newContext({ viewport: page.viewportSize() })
  const other = await ctx.newPage()
  await open(other, url)
  expect(await draft(other)).toEqual(before)
  expect(other.url()).toBe(server.url)
  /* 今の案がある時は置き換える前に尋ねる */
  await tab(other, 't')
  await other.locator('#members [data-act=add]').first().click()
  await other.goto('about:blank'); await open(other, url)
  await expect(other.locator('#shared')).toContainText('共有された案 2人')
  expect((await draft(other)).m.length).toBe(1)
  await other.click('#take')
  expect(await draft(other)).toEqual(before)
  await ctx.close()
  /* サーバーへは条件も編成も送らない */
  expect(server.state.requests.filter((p) => p.includes('t='))).toEqual([])
})

const hash = (o) => '#t=' + Buffer.from(JSON.stringify(o)).toString('base64url')

test('§8.2 古い共有URLは今のデータに無い人数を知らせ、壊れた共有URLは今の案を変えない', async ({ page }) => {
  const log = await watch(page)
  await open(page, server.url + hash({ c: 'pennant', m: [['164', 'two', 1], ['99999', 'fld', 1]] }))
  await expect(page.locator('#shared')).toContainText('今のデータに無い選手 1人')
  expect((await draft(page)).m).toEqual([['164', 'two', 1]])
  await expectClean(page, '共有の知らせ')
  for (const h of ['#t=%%%', '#t=AAAA', hash(null), hash({ c: 'pennant', m: [null] }).slice(0, 9)]) {
    await page.goto('about:blank'); await open(page, server.url + h)
    expect((await draft(page)).m).toEqual([['164', 'two', 1]])
  }
  expect(log.errors).toEqual([])
})

test('§8.2 localStorage・sessionStorage が使えなくても開いて組める', async ({ page }) => {
  const log = await watch(page)
  await page.addInitScript(() => {
    for (const k of ['localStorage', 'sessionStorage']) Object.defineProperty(window, k, { get() { throw new DOMException('denied', 'SecurityError') } })
  })
  await open(page)
  await page.click('#showall')
  await page.locator('#list [data-act=add]').first().click()
  await expect(page.locator('#tabs [data-tab=t]')).not.toHaveText('組む 0/200')
  expect(log.errors).toEqual([])
})

test('壊れた保存でも開く', async ({ page }) => {
  await open(page)
  for (const v of ['{', 'null', '{"m":1,"f":"x"}']) {
    await page.evaluate((v) => localStorage.setItem('cost-tool:draft:pennant', v), v)
    await page.reload(); await ready(page)
    await expect(page.locator('#tabs [data-tab=t]')).toHaveText('組む 0/200')
  }
})

test('データの取得の失敗は表示と再読み込みのボタンを出す', async ({ page }) => {
  server.state.status = { 'data/cards.json': 500 }
  await page.goto(server.url)
  await expect(page.locator('#statusmsg')).toHaveText('データを読み込めません')
  await expect(page.locator('#app')).toBeHidden()
  await expectClean(page, '失敗')
  server.state.status = {}
  await page.click('#retry')
  await ready(page)
})

test('§8.2-7 データの取得が 403 なら 1 回だけ読み直し、繰り返さない', async ({ page }) => {
  server.state.status = { 'data/cards.json': 403 }
  await page.goto(server.url)
  await expect(page.locator('#statusmsg')).toHaveText('データを読み込めません')
  await page.waitForTimeout(500)
  expect(server.state.requests.filter((p) => p === '/cost/').length).toBe(2)
})

test('§8.2-6 画像は詳細・見比べ・拡大を開いた時だけ読む', async ({ page }) => {
  const images = () => server.state.requests.filter((p) => p.includes('/img/'))
  await open(page)
  await page.click('#showall')
  await page.locator('#list [data-act=add]').first().click()
  await tab(page, 't'); await tab(page, 'f')
  expect(images()).toEqual([])
  await page.locator('#list .who').first().click()
  await expect.poll(() => page.$$eval('#detail img', (a) => a.every((i) => i.complete && i.naturalWidth > 0))).toBe(true)
  const opened = images().length
  expect(opened).toBeGreaterThan(0)
  expect(opened).toBeLessThanOrEqual(2)
})

test('§8.2-6 別の置き場(/x/)でも動き、外への通信が無い', async ({ page }) => {
  const x = await startServer({ base: '/x/' })
  const log = await watch(page)
  await open(page, x.url)
  await page.click('#showall')
  await page.locator('#list .who').first().click()
  await expect.poll(() => page.$$eval('#detail img', (a) => a.every((i) => i.complete && i.naturalWidth > 0))).toBe(true)
  await page.click('#detail [data-d=close]')
  await tab(page, 't')
  await page.locator('a[href="./licenses/index.html"]:visible').first().click()
  await expect(page.locator('h1')).toHaveText('ライセンス')
  await expectClean(page, 'ライセンス')
  expect(log.requests.filter((u) => !u.startsWith(x.url))).toEqual([])
  expect(x.state.requests.filter((p) => !p.startsWith('/x/'))).toEqual([])
  expect(log.csp).toEqual([])
  expect(log.errors).toEqual([])
  await x.close()
})

test('キーボードで検索・追加・詳細・見比べ・拡大・契約まで操作でき、フォーカスが残る', async ({ page }) => {
  await open(page)
  const focused = () => page.evaluate(() => {
    const a = document.activeElement
    return [a.closest('[data-id]')?.dataset.id ?? '', a.dataset.act ?? a.dataset.d ?? a.id ?? a.tagName]
  })
  const tabTo = async (selector) => {
    for (let i = 0; i < 300; i++) {
      if (await page.evaluate((s) => document.activeElement.matches(s), selector)) return
      await page.keyboard.press('Tab')
    }
    throw new Error('Tab で届かない ' + selector)
  }
  await tabTo('#showall'); await page.keyboard.press('Enter')
  const first = (await listIds(page))[0]
  expect((await focused())[0]).toBe(first)
  await tabTo('[data-act=add]'); await page.keyboard.press('Enter')
  expect(await focused()).toEqual([first, 'add'])
  await page.keyboard.press('Shift+Tab'); await page.keyboard.press('Shift+Tab'); await page.keyboard.press('Enter')
  await expect(page.locator('#detail')).toBeVisible()
  await tabTo('#detail [data-d=add]'); await page.keyboard.press('Enter')
  expect((await focused())[1]).toBe('add')
  await page.keyboard.press('Escape')
  await expect(page.locator('#detail')).toBeHidden()
  await tabTo('[data-act=cmp]'); await page.keyboard.press('Enter')
  await tabTo('#list li:nth-of-type(3) [data-act=cmp]'); await page.keyboard.press('Enter')
  await tabTo('#tray [data-tray=open]'); await page.keyboard.press('Enter')
  await tabTo('#compare [data-zoom]'); await page.keyboard.press('Enter')
  await expect(page.locator('#zoom')).toBeVisible()
  await page.keyboard.press('Escape')
  await expect(page.locator('#zoom')).toBeHidden()
  await page.keyboard.press('Escape')
  await expect(page.locator('#compare')).toBeHidden()
  /* 条件を外した後も行き先がある */
  await page.fill('#q', '有原')
  await page.focus('#chips [data-clear=q]'); await page.keyboard.press('Enter')
  expect(await page.evaluate(() => document.activeElement !== document.body)).toBe(true)
  /* 組む: 追加・2軍へ移す */
  await page.fill('#q', '有原'); await page.click('#list [data-act=add]')
  await tab(page, 't')
  await page.focus('#members .mem[data-id="164"] [data-act=squad]'); await page.keyboard.press('Enter')
  expect(await focused()).toEqual(['164', 'squad'])
  await page.focus('#members .mem[data-id="164"] [data-con]'); await page.keyboard.press('ArrowDown')
  expect(await page.evaluate(() => document.activeElement.hasAttribute('data-con'))).toBe(true)
  const board = page.locator('#board [data-board=C]')
  await board.focus(); await page.keyboard.press('Enter')
  expect(await page.evaluate(() => document.activeElement !== document.body)).toBe(true)
  await expect(page.locator('#chips')).toContainText('守備 C')
  /* 最後の 1 人をキーボードで外しても、行き先がある */
  await tab(page, 't')
  await page.focus('#members .mem[data-id="164"] [data-act=add]'); await page.keyboard.press('Enter')
  await expect(page.locator('#members .mem')).toHaveCount(0)
  expect(await page.evaluate(() => document.activeElement !== document.body)).toBe(true)
})

test('連打: 追加ボタンを続けて押しても重複せず、合言葉以外の部品も壊れない', async ({ page }) => {
  await open(page)
  await page.click('#showall')
  const add = page.locator('#list [data-act=add]').first()
  /* 一覧がずれないので、2 回目も同じボタンに当たって外れる */
  await add.dblclick()
  expect((await draft(page)).m).toEqual([])
  await page.evaluate(() => localStorage.clear())
  await page.reload(); await ready(page); await page.click('#showall')
  for (let i = 0; i < 5; i++) await add.click()
  expect((await draft(page)).m.length).toBe(1)
  await page.fill('#min', 'abc<img>'); await expect(page.locator('#min')).toHaveValue('')
  await page.fill('#q', '<img src=x onerror=alert(1)>')
  await expect(page.locator('#chips img')).toHaveCount(0)
  expect((await listIds(page)).length).toBe(0)
  await tab(page, 't')
  await page.click('#clear')
  expect((await draft(page)).m.length).toBe(1)
  await page.click('#clear')
  expect((await draft(page)).m.length).toBe(0)
  expect(await overflow(page)).toEqual([])
  expect(isPc(page) || !(await page.locator('#list').isVisible())).toBe(true)
})

test('§3.7 null の決まりは画面に出さない(totalCap・outside・fieldCapReference・uniqueCharacter)', async ({ page }) => {
  const log = await watch(page)
  const comp = JSON.parse(readFileSync(new URL('../../app/competitions/pennant.json', import.meta.url), 'utf8'))
  await page.route('**/competitions/pennant.json', (r) => r.fulfill({ json: { ...comp, totalCap: null, outside: null, fieldCapReference: null, uniqueCharacter: false } }))
  await open(page)
  await page.click('#showall')
  await page.locator('#list [data-act=add]').first().click()
  await expect(page.locator('#tabs [data-tab=t]')).toHaveText(/^組む \d+$/)
  await tab(page, 't')
  await expect(page.locator('#field')).toBeHidden()
  await expect(page.locator('select.ttype:visible')).toHaveCount(0)
  await expect(page.locator('[data-f=outside]')).toBeHidden()
  await expect(page.locator('[data-f=same]')).toBeHidden()
  expect(await page.evaluate(() => document.querySelector('#sum').textContent)).not.toMatch(/残り|外の世界|同キャラ/)
  await expect(page.locator('#warn')).not.toContainText('外の世界')
  await expectClean(page, 'null の決まり')
  expect(log.errors).toEqual([])
})

/* 2 人分の場所を先に測り、同じ場所を続けて押す */
for (const [what, prepare] of [
  ['一覧の先頭', async (page) => { await page.click('#showall') }],
  ['下へ送った一覧', async (page) => { await page.click('#showall'); await page.locator('#list [data-act=add]').nth(6).evaluate((e) => e.scrollIntoView({ block: 'center' })) }],
  ['2 行だけの一覧', async (page) => { await page.click('#pools [data-pool=ap]') }],
]) {
  test(`続けて 2 人入れても一覧がずれない(${what})`, async ({ page }) => {
    await open(page)
    await prepare(page)
    const buttons = page.locator('#list [data-act=add]')
    const from = what === '下へ送った一覧' ? 5 : 0
    const spot = async (i) => {
      const b = await buttons.nth(from + i).boundingBox()
      return { id: await buttons.nth(from + i).evaluate((e) => e.closest('[data-id]').dataset.id), x: b.x + b.width / 2, y: b.y + b.height / 2 }
    }
    const [one, two] = [await spot(0), await spot(1)]
    await page.mouse.click(one.x, one.y)
    await page.mouse.click(two.x, two.y)
    expect((await draft(page)).m.map((m) => m[0])).toEqual([one.id, two.id])
    /* 外して 0 人に戻る時も動かない */
    await page.mouse.click(two.x, two.y)
    await page.mouse.click(one.x, one.y)
    expect((await draft(page)).m).toEqual([])
    await page.mouse.click(one.x, one.y)
    expect((await draft(page)).m.map((m) => m[0])).toEqual([one.id])
    expect(await overflow(page)).toEqual([])
  })
}

test('最初の画面に帯は増えない。空の編成で開き直すと集計の帯は出ない(390px)', async ({ page }) => {
  await open(page)
  await expect(page.locator('#sum')).toBeVisible({ visible: isPc(page) })
  await page.click('#showall')
  const add = page.locator('#list [data-act=add]').first()
  await add.click(); await add.click()
  await tab(page, 't'); await tab(page, 'f')
  await expect(page.locator('#sum')).toBeVisible({ visible: isPc(page) })
})

test('§2.1 データが 403 で読み直しても、共有URLの # が残って編成が開く', async ({ page }) => {
  server.state.once = { 'data/cards.json': 403 }
  await open(page, server.url + hash({ c: 'pennant', m: [['164', 'two', 1]] }))
  expect((await draft(page)).m).toEqual([['164', 'two', 1]])
  expect(server.state.requests.filter((p) => p === '/cost/').length).toBe(2)
})

test('§2.2 開いている間に Cookie が切れると、画像の取得から 1 回だけ読み直す', async ({ page }) => {
  await open(page)
  await page.click('#showall')
  server.state.status = { 'img/': 403, 'data/': 403 }
  await page.locator('#list .who').first().click()
  await expect(page.locator('#statusmsg')).toHaveText('データを読み込めません')
  expect(server.state.requests.filter((p) => p === '/cost/').length).toBe(2)
})

/* ヘッドレスは favicon を自分から取らないので、/favicon.ico が出ないことはここでは確かめられない。
   指す先が置き場の中で、CSP を通って取れることを見る */
test('favicon は置き場の中を指し、CSP を通って取れる', async ({ page }) => {
  const log = await watch(page)
  for (const path of ['', 'licenses/index.html']) {
    server.state.requests.length = 0
    await page.goto(server.url + path)
    /* 起動の途中で移ると取得が中断して失敗の扱いになるので、画面が出るのを待つ */
    if (path === '') await ready(page)
    const href = await page.locator('link[rel=icon]').evaluate((e) => e.href)
    expect(href).toBe(server.url + 'favicon.svg')
    await page.evaluate((src) => new Promise((done) => { const i = new Image(); i.onload = i.onerror = done; i.src = src }), href)
    expect(server.state.requests).toContain('/cost/favicon.svg')
  }
  expect(log.csp).toEqual([])
  expect(log.errors).toEqual([])
})
