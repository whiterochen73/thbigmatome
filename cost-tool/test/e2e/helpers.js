import { expect } from '@playwright/test'

export async function watch(page) {
  const log = { errors: [], requests: [], csp: [] }
  page.on('console', (m) => { if (m.type() === 'error' || m.type() === 'warning') log.errors.push(m.text()) })
  page.on('pageerror', (e) => log.errors.push(e.message))
  page.on('request', (r) => log.requests.push(r.url()))
  await page.exposeFunction('__csp', (v) => log.csp.push(v))
  await page.addInitScript(() => addEventListener('securitypolicyviolation', (e) => window.__csp(`${e.violatedDirective} ${e.blockedURI}`)))
  return log
}

export const setConfig = (page, over) => page.route('**/js/config.js', (route) => route.fulfill({
  contentType: 'text/javascript',
  body: `export const CONFIG = ${JSON.stringify({ competition: 'pennant', initialList: 'button', icons: 'all', ...over })}`,
}))

/* 画面が出ない時は、失敗の種類(data・timeout・exception・script)か読み込み中かを出して落とす */
export async function ready(page) {
  await page.locator('#app:not([hidden]), #status[data-state=error]').first().waitFor()
  const reason = await page.evaluate(() => (document.getElementById('app').hidden ? document.getElementById('status').dataset.reason : null))
  expect(reason, '画面が出ない').toBeNull()
}
export const isPc = (page) => page.viewportSize().width >= 1000
export const tab = async (page, t) => { if (!isPc(page)) await page.click(`#tabs [data-tab=${t}]`) }
export const listIds = (page) => page.$$eval('#list li[data-id]', (a) => a.map((e) => e.dataset.id))
export const draft = (page) => page.evaluate(() => JSON.parse(localStorage.getItem('cost-tool:draft:pennant')))

/* 横のはみ出し(px)。ページと、主な入れ物の中 */
export const overflow = (page) => page.evaluate(() => {
  const bad = [['page', document.documentElement.scrollWidth - innerWidth]]
  for (const s of ['#top', '#list', '#team', '#scroll', '#filters', '#tray', '#tabs', '#shared', 'dialog[open]', '#sum']) {
    for (const el of document.querySelectorAll(s)) if (el.getClientRects().length) bad.push([s, el.scrollWidth - el.clientWidth])
  }
  return bad.filter(([, v]) => v > 0)
})

/* 文字が切れている部品と、押せないボタン(小さい・名前が無い・ほかの部品に覆われる) */
export const broken = (page) => page.evaluate(() => {
  const scope = document.querySelector('dialog[open]') ?? document.body
  const out = []
  for (const el of scope.querySelectorAll('button, select, input, summary, a')) {
    if (!el.getClientRects().length || el.disabled || el.closest('details:not([open]) > :not(summary)')) continue
    el.scrollIntoView({ block: 'center', inline: 'nearest' })
    const r = el.getBoundingClientRect()
    const label = `${el.tagName} ${el.id || el.getAttribute('aria-label') || el.textContent.trim().slice(0, 20)}`
    const min = el.matches('.ic') ? 40 : 24
    if (r.width < min || r.height < min) out.push(`小さい ${label} ${r.width}x${r.height}`)
    const name = el.getAttribute('aria-label') || el.textContent.trim() || el.closest('label')?.textContent.trim()
    if (!name) out.push(`名前なし ${label}`)
    const hit = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2)
    if (hit !== el && !el.contains(hit) && !hit?.contains(el)) out.push(`覆われる ${label} <- ${hit?.tagName}#${hit?.id}`)
    if (el.tagName === 'BUTTON' && !el.matches('.who,.zb') && (el.scrollWidth - el.clientWidth > 1 || el.scrollHeight - el.clientHeight > 1)) out.push(`はみ出し ${label}`)
  }
  scrollTo(0, 0)
  return out
})

/* 文字と背景の明るさの比が基準に足りない所 */
export const lowContrast = (page) => page.evaluate(() => {
  const rgb = (s) => s.match(/[\d.]+/g).map(Number)
  const lum = ([r, g, b]) => {
    const f = (c) => { const x = c / 255; return x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4 }
    return 0.2126 * f(r) + 0.7152 * f(g) + 0.0722 * f(b)
  }
  const bgOf = (el) => {
    for (; el; el = el.parentElement) {
      const c = rgb(getComputedStyle(el).backgroundColor)
      if (c.length < 4 || c[3] > 0) return c
    }
    return [255, 255, 255]
  }
  const root = document.querySelector('dialog[open]') ?? document.body
  const bad = new Set()
  const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT)
  for (let n = walker.nextNode(); n; n = walker.nextNode()) {
    const el = n.parentElement
    if (!n.textContent.trim() || !el.getClientRects().length || el.closest('option, :disabled, script')) continue
    const s = getComputedStyle(el)
    const [a, b] = [lum(rgb(s.color)), lum(bgOf(el))].sort((x, y) => y - x)
    const ratio = (a + 0.05) / (b + 0.05)
    const large = parseFloat(s.fontSize) >= 24 || (parseFloat(s.fontSize) >= 18.66 && +s.fontWeight >= 700)
    if (ratio < (large ? 3 : 4.5)) bad.add(`${n.textContent.trim().slice(0, 12)} ${ratio.toFixed(2)}`)
  }
  return [...bad]
})

export async function expectClean(page, what) {
  expect(await overflow(page), `横のはみ出し(${what})`).toEqual([])
  expect(await broken(page), `操作できない部品(${what})`).toEqual([])
  expect(await lowContrast(page), `コントラスト(${what})`).toEqual([])
  expect(await page.evaluate(() => document.body.innerText), `推奨を表す語(${what})`).not.toMatch(/おすすめ|推奨|人気|ランキング|最強|コスパ/)
}
