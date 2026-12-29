import test from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'

const json = (p) => JSON.parse(readFileSync(new URL(p, import.meta.url), 'utf8'))

/* server/ の試験と合言葉の画面は CommonJS。直下の package.json で type を決めると壊れる */
test('§8 cost-tool 直下の package.json は server/ の読み方を変えない', () => {
  assert.equal(json('../../package.json').type, undefined)
  assert.equal(json('../../app/js/package.json').type, 'module')
})
