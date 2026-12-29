/* 集計・絞り込み・並び・契約。画面の部品に触らない */
import { POS } from './derive.js'

export { POS }
export const CONTRACT_LABEL = { two: '二刀流', pit: '投手', rel: '中継ぎ', opn: 'オープナー', fld: '野手' }
export const FIELD = ['C', '1B', '2B', '3B', 'SS', 'LF', 'CF', 'RF', 'DH']
const PITCH = ['pit', 'rel', 'opn']
const ORDER = ['two', 'pit', 'fld', 'rel', 'opn']

export function createModel(entries, competition) {
  return {
    comp: competition,
    entries,
    byId: new Map(entries.map((e) => [e.id, e])),
    types: new Map(competition.teamTypes.map((t) => [t.id, t])),
    pools: new Map(competition.pools.map(([k, label], i) => [k, { label, order: i }])),
  }
}

export const emptyTeam = (model) => ({ type: model.comp.teamTypes[0].id, m: [], f: {} })
export const cost = (e, k) => e.con[k || e.def] ?? null
export const mainNo = (e) => e.nos[0] || ''
export const fullName = (e) => e.name + (e.variant ? `（${e.variant}）` : '')
export const poolOrder = (model, e) => model.pools.get(e.pool)?.order ?? model.pools.size
export const poolName = (model, e) => model.pools.get(e.pool)?.label ?? ''
export const isOutside = (model, e, type) =>
  e.series === 'original' || !(model.types.get(type) ?? model.comp.teamTypes[0]).native.includes(e.series)
export const defList = (e) => POS.filter((p) => e.defense[p])
export const stam = (e) => [e.start !== '' ? '先' + e.start : '', e.relief !== '' ? '中' + e.relief : ''].filter(Boolean).join(' ')

export function defText(e, first) {
  let ps = defList(e)
  const d = (p) => `${e.defense[p][0]}${e.defense[p][1]}`
  const of = ['LF', 'CF', 'RF']
  let out
  const allOf = of.every((p) => e.defense[p]) && new Set(of.map(d)).size === 1
  if (allOf && !of.includes(first)) {
    ps = ps.filter((p) => !of.includes(p))
    out = ps.map((p) => p + ' ' + d(p))
    out.push('OF ' + d('LF'))
  } else {
    out = ps.map((p) => p + ' ' + d(p))
  }
  if (first && e.defense[first]) out.sort((a, b) => b.startsWith(first + ' ') - a.startsWith(first + ' '))
  return out
}

/* ---- 探す ---- */
export const blankFilter = () => ({ role: '', min: '', max: '', pos: '', q: '', range: '', err: '', throws: '', bats: '', speed: '', outside: '', pool: [], same: '' })
export const norm = (s) => String(s ?? '').normalize('NFKC').replace(/\s+/g, '').toLowerCase()
  .replace(/[ぁ-ゖ]/g, (c) => String.fromCharCode(c.charCodeAt(0) + 96))

const multi = (e) => 'two' in e.con || ('pit' in e.con && 'fld' in e.con)

/* 2 枚組などは、投手・野手や守備位置の条件と両立する契約だけを見る */
export function contracts(e, role, pos) {
  let ks = ORDER.filter((k) => k in e.con)
  if (ks.includes(e.def)) ks = [e.def, ...ks.filter((k) => k !== e.def)]
  if (multi(e)) {
    if (role === 'p' || pos === 'P') ks = ks.filter((k) => k !== 'fld')
    if (role === 'f' || (pos && pos !== 'P')) ks = ks.filter((k) => !PITCH.includes(k))
  }
  return ks
}

/* いまの条件で数える契約と値。範囲に入る契約があればそれ */
export function view(e, F) {
  const ks = contracts(e, F.role, F.pos)
  const k = ks.find((x) => (F.min === '' || e.con[x] >= +F.min) && (F.max === '' || e.con[x] <= +F.max))
  if (k) return { k, v: e.con[k], in: true }
  const none = F.min === '' && F.max === ''
  return { k: ks[0] || e.def, v: none ? cost(e, ks[0]) : null, in: none }
}

function matches(model, e, F, team, teamChars) {
  if (F.role === 'p' && !e.pit) return false
  if (F.role === 'f' && !e.fld) return false
  if (F.pos && !e.defense[F.pos]) return false
  if (!view(e, F).in) return false
  if (F.range || F.err) {
    const ps = F.pos ? [F.pos] : defList(e)
    if (!ps.some((p) => {
      const d = e.defense[p]
      return (!F.range || d[0] >= +F.range) && (!F.err || (d[1] && d[1] <= F.err))
    })) return false
  }
  if (F.throws && e.throws !== F.throws) return false
  if (F.bats && e.bats !== F.bats) return false
  if (F.speed && !(e.speed >= +F.speed)) return false
  if (F.outside && isOutside(model, e, team.type) !== (F.outside === 'only')) return false
  if (F.pool.length && !F.pool.includes(e.pool)) return false
  if (F.same && model.comp.uniqueCharacter && teamChars.get(e.char)?.some((id) => id !== e.id)) return false
  if (F.q) {
    const q = norm(F.q)
    if (/^\d+$/.test(q)) {
      if (!e.nos.includes(q)) return false
    } else if (!norm(e.name + e.variant).includes(q)) return false
  }
  return true
}

export const byNo = (model) => (a, b) =>
  poolOrder(model, a) - poolOrder(model, b) ||
  parseInt(mainNo(a), 10) - parseInt(mainNo(b), 10) ||
  mainNo(a).localeCompare(mainNo(b)) ||
  +a.id - +b.id

/* 並び順の選択肢はこの一覧だけ(設計 §7) */
export const SORTS = [
  { value: 'no', label: 'プール順' },
  { value: 'ca', label: 'コストが低い順' },
  { value: 'cd', label: 'コストが高い順' },
  { value: 'sp', label: '走力順' },
  { value: 'df', label: '守備力順' },
  { value: 'nm', label: '名前順' },
]

function comparator(model, sort, F) {
  const base = byNo(model)
  const bestRange = (e) => (F.pos ? e.defense[F.pos]?.[0] ?? -1 : Math.max(-1, ...defList(e).map((p) => e.defense[p][0])))
  const by = {
    no: () => 0,
    ca: (a, b) => (view(a, F).v ?? 1e9) - (view(b, F).v ?? 1e9),
    cd: (a, b) => (view(b, F).v ?? -1) - (view(a, F).v ?? -1),
    sp: (a, b) => (b.speed ?? -1) - (a.speed ?? -1),
    df: (a, b) => bestRange(b) - bestRange(a),
    nm: (a, b) => a.name.localeCompare(b.name, 'ja'),
  }[sort]
  return (a, b) => by(a, b) || base(a, b)
}

function charMap(model, team) {
  const chars = new Map()
  for (const [id] of team.m) {
    const c = model.byId.get(id).char
    chars.set(c, [...(chars.get(c) ?? []), id])
  }
  return chars
}

export function search(model, F, sort, team) {
  const chars = charMap(model, team)
  return model.entries.filter((e) => matches(model, e, F, team, chars)).sort(comparator(model, sort, F))
}

export function chipLabels(model, F) {
  const a = []
  if (F.role) a.push(['role', F.role === 'p' ? '投手' : '野手'])
  if (F.min !== '') a.push(['min', `コスト ${F.min}以上`])
  if (F.max !== '') a.push(['max', `コスト ${F.max}以下`])
  if (F.pos) a.push(['pos', '守備 ' + F.pos])
  if (F.range) a.push(['range', `守備力 ${F.range}以上`])
  if (F.err) a.push(['err', `失策 ${F.err}以上`])
  if (F.throws) a.push(['throws', F.throws + '投'])
  if (F.bats) a.push(['bats', F.bats + '打'])
  if (F.speed) a.push(['speed', `走力 ${F.speed}以上`])
  if (F.outside) a.push(['outside', F.outside === 'only' ? '外の世界' : '外の世界を除く'])
  if (F.pool.length) a.push(['pool', model.comp.pools.filter((p) => F.pool.includes(p[0])).map((p) => p[1]).join('・')])
  if (F.same) a.push(['same', '同キャラを除く'])
  if (F.q) a.push(['q', `「${F.q}」`])
  return a
}

/* ---- 集計 ---- */
export function capFor(comp, n) {
  const caps = comp.firstSquad.caps
  const hit = caps.find(([min]) => n >= min)
  return hit ? hit[1] : caps[caps.length - 1][1]
}

export function totals(model, team) {
  const { comp } = model
  const t = { total: 0, n: 0, first: 0, n1: 0, unknown: 0, out: [], dup: [] }
  const chars = new Map()
  for (const [id, k, sq] of team.m) {
    const e = model.byId.get(id)
    const v = cost(e, k)
    t.n++
    t.total += v ?? 0
    if (v === null) t.unknown++
    if (sq === 1) {
      t.n1++
      t.first += v ?? 0
      if (isOutside(model, e, team.type)) t.out.push([e, k])
    }
    chars.set(e.char, [...(chars.get(e.char) ?? []), e])
  }
  t.dup = comp.uniqueCharacter ? [...chars.values()].filter((a) => a.length > 1) : []
  t.cap = capFor(comp, t.n1)
  const count = (ks) => t.out.filter(([, k]) => ks.includes(k)).length
  t.op = count([...PITCH, 'two'])
  t.of = count(['fld', 'two'])
  t.pOnly = count(PITCH)
  t.fOnly = count(['fld'])
  /* 内訳の警告は Dugout と同じ出方: 外の世界枠の全員が片側だけの時。5 人以上でも反対側が 1 人いれば出さない */
  const oneSide = (n) => !!comp.outside && n > comp.outside.perRole && n === t.out.length
  t.outP = oneSide(t.pOnly)
  t.outF = oneSide(t.fOnly)
  t.outBal = t.outP || t.outF
  return t
}

export function remain(model, t) {
  const { comp } = model
  const all = comp.totalCap === null ? Infinity : comp.totalCap - t.total
  if (t.n1 >= comp.firstSquad.max) return all
  return Math.min(all, capFor(comp, Math.max(comp.firstSquad.min, t.n1 + 1)) - t.first)
}

export function problems(model, t) {
  const { comp } = model
  const p = []
  if (comp.totalCap !== null && t.total > comp.totalCap) p.push(`合計コスト ${t.total - comp.totalCap} 超過`)
  if (t.first > t.cap) p.push(`1軍コスト ${t.first - t.cap} 超過`)
  if (t.n > comp.roster.max) p.push(`人数 ${t.n - comp.roster.max}人超過`)
  if (t.n1 > comp.firstSquad.max) p.push(`1軍 ${t.n1 - comp.firstSquad.max}人超過`)
  if (comp.outside) {
    if (t.out.length > comp.outside.max) p.push(`外の世界枠 ${t.out.length - comp.outside.max}人超過`)
    if (t.outP) p.push(`外の世界の投手 ${comp.outside.perRole}人まで`)
    if (t.outF) p.push(`外の世界の野手 ${comp.outside.perRole}人まで`)
  }
  for (const a of t.dup) p.push('同キャラ重複: ' + a.map((e) => fullName(e) + ' ' + e.setName).join(' / '))
  return p
}

/* 1軍で守れる人。野手の位置は投手契約を除く(4.05) */
export const filled = (model, team, pos) => team.m.filter(([id, k, sq]) => {
  const e = model.byId.get(id)
  return sq === 1 && !!e.defense[pos] && (pos === 'P' ? !multi(e) || k !== 'fld' : k !== 'pit')
}).length

/* フィールドに出せるのは 1軍で投手契約でない人。守備位置は守れる人だけ(DH は守備を問わない) */
export const canPlay = (model, [id, k, sq], pos) => sq === 1 && k !== 'pit' && (pos === 'DH' || !!model.byId.get(id).defense[pos])

/* 二刀流・野手は野手コスト、二刀流でない投手は 1(3.04)。値が無ければ null */
export const fieldCost = (e, k) => (k === 'two' || k === 'fld' ? e.fc : 1)

export function fieldTotals(model, team) {
  const r = { total: 0, n: 0, unknown: 0 }
  for (const pos of FIELD) {
    const id = team.f[pos]
    if (!id) continue
    const v = fieldCost(model.byId.get(id), team.m.find((m) => m[0] === id)[1])
    r.n++
    r.total += v ?? 0
    if (v === null) r.unknown++
  }
  return r
}

/* 外から来た値(共有URL・保存)は型を確かめてから使う。String() に渡すと配列が文字列になり、toString を持つ物は例外になる */
export const isText = (v) => typeof v === 'string'

/* 保存・共有URL から来た値を、今のデータで使える形にする */
export function clean(model, o) {
  const type = model.types.has(o?.type) ? o.type : model.comp.teamTypes[0].id
  const seen = new Set()
  const m = []
  for (const x of Array.isArray(o?.m) ? o.m : []) {
    if (!Array.isArray(x)) continue
    const e = isText(x[0]) ? model.byId.get(x[0]) : undefined
    if (!e || seen.has(e.id)) continue
    seen.add(e.id)
    m.push([e.id, isText(x[1]) && Object.hasOwn(e.con, x[1]) ? x[1] : e.def, x[2] === 2 ? 2 : 1])
  }
  const f = {}
  const used = new Set()
  for (const pos of FIELD) {
    const id = isText(o?.f?.[pos]) ? o.f[pos] : ''
    const x = m.find((y) => y[0] === id)
    if (x && !used.has(id) && canPlay(model, x, pos)) {
      f[pos] = id
      used.add(id)
    }
  }
  return { type, m, f }
}
