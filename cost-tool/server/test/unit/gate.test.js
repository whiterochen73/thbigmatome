// Test Basis: context/thbig-team-builder-design.md §2.2 表記の統一・§8.3 の 5
const test = require('node:test')
const assert = require('node:assert')
const crypto = require('node:crypto')
const { normalizeWord } = require('../../gate/gate.js')
const words = require('../fixtures/words.json')

test('words.json の 6 組で同じ値を出す', () => {
  assert.strictEqual(words.length, 6)
  for (const w of words) {
    assert.strictEqual(normalizeWord(w.input), w.normalized)
    assert.strictEqual(crypto.createHash('sha256').update(normalizeWord(w.input)).digest('hex'), w.sha256)
  }
})

test('空白だけの入力は空になる', () => {
  assert.strictEqual(normalizeWord(' \u3000\t\u00a0\ufeff'), '')
})
