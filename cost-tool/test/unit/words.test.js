import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, readdirSync, existsSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { join } from 'node:path'

const root = fileURLToPath(new URL('../../', import.meta.url))
const files = (dir) => readdirSync(join(root, dir), { withFileTypes: true })
  .flatMap((d) => (d.isDirectory() ? files(join(dir, d.name)) : [join(dir, d.name)]))
const text = (f) => readFileSync(join(root, f), 'utf8')
const sources = () => files('app').filter((f) => /\.(js|html|css|json)$/.test(f))

test('§7-4 画面の文言に推奨を表す語が無い', () => {
  assert.ok(sources().length > 8)
  for (const f of sources()) assert.doesNotMatch(text(f), /おすすめ|推奨|人気|ランキング|最強|コスパ/, f)
})

test('§7-3 README の先頭に Operator の言葉を引く', () => {
  const head = text('README.md').split('\n').slice(0, 8).join('\n')
  assert.ok(head.includes('「特定の選手を推奨するようなレコメンド機能は絶対につけないこと。チーム作りは制約の範囲で自由でなければならないので」'))
})

test('§5 CSP: style 属性・インラインの script と style・外部の URL が無い', () => {
  for (const f of sources().filter((f) => !f.startsWith(join('app', 'licenses')))) {
    const s = text(f)
    assert.doesNotMatch(s, /\sstyle\s*=|<style[\s>]|\son[a-z]+\s*=\s*["']/i, f)
    assert.doesNotMatch(s, /<script(?![^>]*\ssrc=)/i, f)
    assert.doesNotMatch(s, /(src|href)\s*=\s*["']https?:|url\(\s*["']?https?:|fetch\(\s*["'`]https?:/i, f)
  }
})

test('§1.3 参照はすべて相対パス', () => {
  for (const f of sources()) assert.doesNotMatch(text(f), /(src|href)\s*=\s*["']\/|fetch\(\s*["'`]\/|from\s+["']\//, f)
})

test('§1.4 localStorage.clear() と Service Worker を使わない', () => {
  for (const f of sources()) assert.doesNotMatch(text(f), /\.clear\(\)\s*;?\s*\/\/storage|localStorage\.clear|serviceWorker/, f)
})

test('§8.2 アイコンの表記: 配布元の LICENSE・Apache 2.0 の全文・変換の記載', () => {
  for (const f of ['index.html', 'MDI-LICENSE.txt', 'Apache-2.0.txt']) assert.ok(existsSync(join(root, 'app/licenses', f)), f)
  assert.ok(text('app/licenses/Apache-2.0.txt').includes('END OF TERMS AND CONDITIONS'))
  assert.ok(text('app/licenses/MDI-LICENSE.txt').includes('Pictogrammers Free License'))
  assert.match(text('app/licenses/index.html'), /SVG/)
})

test('§8.2 config の 1 か所: initialList と icons', async () => {
  const { CONFIG } = await import('../../app/js/config.js')
  assert.deepEqual([CONFIG.initialList, CONFIG.icons], ['button', 'all'])
})
