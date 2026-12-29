import test from 'node:test'
import assert from 'node:assert/strict'
import { totals, problems, remain, capFor, clean, fieldTotals, canPlay, filled } from '../../app/js/calc.js'
import { build, competition, teamOf } from './helpers.js'

const ids = (n, from = 1) => Array.from({ length: n }, (_, i) => from + i)
/* 合計が sum になる n 人。先頭の 1 人で端数を持つ */
const costsSum = (n, sum) => build(ids(n).map((id) => ({ id, contracts: { fld: id === 1 ? sum - (n - 1) : 1 } })))

test('§3.7 totalCap: 200 ちょうどは違反なし、201 は 1 超過', () => {
  for (const [sum, over] of [[200, []], [201, ['合計コスト 1 超過']]]) {
    const m = costsSum(40, sum)
    const t = totals(m, teamOf(m, ids(40), (i) => (i === 0 || i > 20 ? 2 : 1)))
    assert.equal(t.total, sum)
    assert.deepEqual(problems(m, t).filter((p) => p.startsWith('合計')), over)
  }
})

test('§3.7 1軍コストの上限: 25〜29 人の上限ちょうどと 1 超過。24 人は 25 人の上限', () => {
  const caps = { 24: 114, 25: 114, 26: 117, 27: 119, 28: 120, 29: 120, 30: 120 }
  for (const [n, cap] of Object.entries(caps).map(([a, b]) => [+a, b])) {
    assert.equal(capFor(competition(), n), cap, `${n}人`)
    for (const d of [0, 1]) {
      const m = costsSum(n, cap + d)
      const t = totals(m, teamOf(m, ids(n)))
      assert.deepEqual([t.first, t.cap], [cap + d, cap])
      assert.equal(problems(m, t).includes(`1軍コスト 1 超過`), d === 1, `${n}人 ${cap + d}`)
    }
  }
})

test('§3.7 1軍の人数: 29 人は可、30 人は 1 人超過。人数は 50 まで', () => {
  const m = build(ids(51).map((id) => ({ id, contracts: { fld: 1 } })))
  const p = (n, sq) => problems(m, totals(m, teamOf(m, ids(n), sq)))
  assert.deepEqual(p(29, () => 1), [])
  assert.ok(p(30, () => 1).includes('1軍 1人超過'))
  assert.deepEqual(p(50, () => 2), [])
  assert.ok(p(51, () => 2).includes('人数 1人超過'))
})

const outside = (cons) => build(cons.map((c, i) => ({ id: i + 1, set: 'hachinai6.1', pool: 'hachinai', contracts: { [c]: 1 }, kinds: [c === 'fld' ? 'fielder' : 'pitcher'] })))
const outProblems = (cons) => { const m = outside(cons); return problems(m, totals(m, teamOf(m, ids(cons.length)))) }

test('§3.7 外の世界枠: 投手カードでも契約が野手なら野手だけに数える（cmd_3109）', () => {
  const m = build([{ id: 1, set: 'tamayomi2', pool: 'tamayomi', contracts: { fld: 3 }, kinds: ['pitcher'] }])
  const t = totals(m, teamOf(m, [1]))
  assert.deepEqual([t.out.length, t.op, t.of, t.pOnly, t.fOnly], [1, 0, 1, 0, 1])
})

test('§3.7 外の世界枠: 1軍の 4 人は可、5 人は超過', () => {
  assert.deepEqual(outProblems(['fld', 'fld', 'pit', 'pit']), [])
  assert.ok(outProblems(['fld', 'fld', 'fld', 'pit', 'pit']).includes('外の世界枠 1人超過'))
})

test('§3.7 外の世界枠 perRole: 投手だけ 4 人・野手だけ 4 人は不可。中継ぎ・オープナーは投手', () => {
  assert.deepEqual(outProblems(['pit', 'pit', 'rel', 'opn']), ['外の世界の投手 3人まで'])
  assert.deepEqual(outProblems(['fld', 'fld', 'fld', 'fld']), ['外の世界の野手 3人まで'])
})

test('§3.7 外の世界枠 perRole: 二刀流を含む 4 人は投手だけ・野手だけに数えない', () => {
  assert.deepEqual(outProblems(['pit', 'pit', 'pit', 'two']), [])
  assert.deepEqual(outProblems(['fld', 'fld', 'fld', 'two']), [])
})

test('§3.7 外の世界枠: 2軍は数えない。チーム種別の native で変わる', () => {
  const m = outside(['fld', 'fld', 'fld', 'fld', 'fld'])
  assert.equal(totals(m, teamOf(m, ids(5), () => 2)).out.length, 0)
  assert.equal(totals(m, teamOf(m, ids(5), () => 1, 'hachinai')).out.length, 0)
})

test('§3.7 uniqueCharacter: 同キャラは 1軍・2軍をまたいで違反。false なら数えない', () => {
  const specs = [{ id: 1, character: 'a' }, { id: 2, character: 'a' }]
  const m = build(specs)
  const t = totals(m, teamOf(m, [1, 2], (i) => i + 1))
  assert.equal(t.dup.length, 1)
  assert.ok(problems(m, t)[0].startsWith('同キャラ重複: '))
  const free = build(specs, { ...competition(), uniqueCharacter: false })
  assert.equal(totals(free, teamOf(free, [1, 2])).dup.length, 0)
})

test('§8.2 コストの無い人: 編成に入り、合計に入っていない人数を数える', () => {
  const m = build([{ id: 1, contracts: {}, fieldCost: null }, { id: 2, contracts: { fld: 4 } }])
  const t = totals(m, teamOf(m, [1, 2]))
  assert.deepEqual([t.total, t.first, t.unknown, t.n], [4, 4, 1, 2])
})

test('§3.7 null の決まり(totalCap・outside)は確かめない', () => {
  const comp = { ...competition(), totalCap: null, outside: null, firstSquad: { min: 25, max: 29, caps: [[25, 9999]] } }
  const m = build(ids(6).map((id) => ({ id, set: 'hachinai6.1', pool: 'hachinai', contracts: { fld: 100 } })), comp)
  const t = totals(m, teamOf(m, ids(6)))
  assert.deepEqual(problems(m, t), [])
  assert.equal(remain(m, t), 9999 - 600)
  const none = build([{ id: 1 }], { ...comp, firstSquad: { min: 25, max: 29, caps: [[25, 114]] } })
  assert.equal(remain(none, totals(none, teamOf(none, []))), 114)
})

test('remain: 1軍が満員なら合計の残り、満員でなければ 1軍の上限の残りとの小さい方', () => {
  const m = costsSum(29, 100)
  assert.equal(remain(m, totals(m, teamOf(m, ids(29)))), 100)
  assert.equal(remain(m, totals(m, teamOf(m, []))), 114)
})

test('見本 template.html 397〜402 行(ルールの原文は未確認) 出す人: 投手契約は出せない。中継ぎ・オープナーは 1、二刀流・野手は野手コスト', () => {
  const m = build([
    { id: 1, contracts: { pit: 3 }, kinds: ['pitcher'] },
    { id: 2, contracts: { rel: 2 }, kinds: ['pitcher'], fieldCost: 9 },
    { id: 3, contracts: { two: 12 }, kinds: ['fielder'], fieldCost: 12 },
  ])
  const team = teamOf(m, [1, 2, 3])
  assert.deepEqual(team.m.map((x) => canPlay(m, x, 'DH')), [false, true, true])
  team.f = { DH: '2', SS: '3' }
  assert.deepEqual(fieldTotals(m, team), { total: 13, n: 2, unknown: 0 })
  assert.equal(filled(m, team, 'SS'), 1)
})

test('§8.2 clean: 前の版の契約は最初の契約にし、条件に合わない出す人は捨てる', () => {
  const m = build([{ id: 1, contracts: { fld: 2 } }, { id: 2, contracts: { fld: 3 } }])
  const r = clean(m, { type: 'normal', m: [['1', 'nor', 1], ['2', 'nor', 2], ['1', 'fld', 1], ['999', 'fld', 1]], f: { DH: '2', SS: '1', '1B': '1', P: '1', C: 'zzz' } })
  assert.deepEqual(r, { type: 'normal', m: [['1', 'fld', 1], ['2', 'fld', 2]], f: { SS: '1' } })
})

test('§8.2 clean: 形の違う値・継承されたキーで壊れない', () => {
  const m = build([{ id: 1, contracts: { fld: 2 } }])
  const empty = { type: 'normal', m: [], f: {} }
  for (const o of [null, undefined, 1, 'x', [], { m: 1, f: 'x' }, { m: {} }, { m: [null, 1, 'a', {}] }, { type: '__proto__', f: null }]) {
    assert.deepEqual(clean(m, o), empty, JSON.stringify(o))
  }
  const r = clean(m, { type: 'constructor', m: [['1', 'constructor', 1], ['__proto__', 'fld', 1], ['toString', 'fld', 1]] })
  assert.deepEqual(r, { type: 'normal', m: [['1', 'fld', 1]], f: {} })
})

/* cmd_3106/subtask_3106m: 外の世界枠の内訳の警告は Dugout と同じ出方（Team.outside_world_balance_ok? を写した式と突き合わせる） */
const dugoutBalanceOk = (cons) => cons.length < 4 ||
  (cons.some((c) => c !== 'fld') && cons.some((c) => c === 'fld' || c === 'two'))

test('§3.7 外の世界枠 Dugout と同じ: 3〜6 人の全部の内訳で、投手・野手の警告の有無が一致する', () => {
  const kinds = ['pit', 'rel', 'opn', 'fld', 'two']
  let n = 0
  const walk = (cons, from) => {
    if (cons.length >= 3) {
      const p = outProblems(cons)
      assert.equal(p.some((x) => /の(投手|野手) 3人まで/.test(x)), !dugoutBalanceOk(cons), cons.join(' '))
      assert.equal(p.includes('外の世界の投手 3人まで'), !dugoutBalanceOk(cons) && cons[0] !== 'fld', cons.join(' '))
      n++
    }
    if (cons.length < 6) for (let i = from; i < kinds.length; i++) walk([...cons, kinds[i]], i)
  }
  walk([], 0)
  assert.equal(n, 35 + 70 + 126 + 210)
})

test('§3.7 外の世界枠 Dugout と同じ: 投手 4 人と野手 1 人は超過だけ、投手 5 人は超過と投手の警告', () => {
  assert.deepEqual(outProblems(['pit', 'pit', 'pit', 'pit', 'fld']), ['外の世界枠 1人超過'])
  assert.deepEqual(outProblems(['pit', 'pit', 'pit', 'pit', 'pit']), ['外の世界枠 1人超過', '外の世界の投手 3人まで'])
  const m = outside(['pit', 'pit', 'pit', 'pit', 'fld'])
  assert.equal(totals(m, teamOf(m, ids(5))).outBal, false)
})
