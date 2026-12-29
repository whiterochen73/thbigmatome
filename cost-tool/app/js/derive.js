/* cards.json・コスト・大会の設定から、画面の計算が使う 1 人分の形を作る(設計 §3.5) */
export const POS = ['P', 'C', '1B', '2B', '3B', 'SS', 'LF', 'CF', 'RF']
const EXPAND = { OF: ['LF', 'CF', 'RF'], LR: ['LF', 'RF'], CR: ['CF', 'RF'], LC: ['LF', 'CF'] }
const HAND = { right: '右', left: '左', switch: '両' }
const KIND_LABEL = { pitcher: '投手', fielder: '野手' }
const INJURY_TRAIT_TEXT = 'けがの特徴あり（カードの画像で確認）'

const str = (v) => (v === null || v === undefined ? '' : String(v))
const ROLE_LABEL = { pitcher: '投手', batter: '野手' }
const withNotes = (x) => {
  const notes = [x.condition, x.role && ROLE_LABEL[x.role]].filter(Boolean)
  return x.name + (notes.length ? `（${notes.join('・')}）` : '')
}

function cardInfo(c) {
  const traits = c.traits.map(withNotes)
  if (c.uniqueTraits && !traits.includes(c.uniqueTraits)) traits.push('固有: ' + c.uniqueTraits)
  if (c.injuryTraits.length) traits.push(INJURY_TRAIT_TEXT)
  return {
    seq: c.seq, kind: KIND_LABEL[c.kind], no: c.number, speed: str(c.speed), bunt: str(c.bunt),
    steal: c.steal ? `${c.steal[0]}-${c.steal[1]}` : '', injury: str(c.injury),
    traits, abil: c.abilities.map(withNotes), image: c.image,
  }
}

function defenses(cards) {
  const defense = {}
  const width = {}
  const cond = []
  for (const c of cards) {
    for (const d of c.defenses) {
      const text = `${d.range}${d.error ?? ''}`
      if (d.condition) {
        cond.push(`${d.position} ${text}（${d.condition}）`)
        continue
      }
      const positions = EXPAND[d.position] ?? [d.position]
      for (const p of positions) {
        /* 同じ位置に 2 行あれば、広げた位置の数が少ない行を使う */
        if (positions.length <= (width[p] ?? 9)) {
          defense[p] = [d.range, d.error ?? '', d.throwing ?? '']
          width[p] = positions.length
        }
      }
    }
  }
  return { defense, cond }
}

function derive(entry, cost, set, competition) {
  const cards = entry.cards
  const has = (k) => cards.some((c) => c.kind === k)
  const con = {}
  for (const k of competition.contracts) {
    if (Object.hasOwn(cost.contracts, k)) con[k] = cost.contracts[k]
  }
  const first = cards[0].kind === 'pitcher' ? 'pit' : 'fld'
  const def = 'two' in con ? 'two' : first in con ? first : ['pit', 'fld', 'rel', 'opn'].find((k) => k in con) ?? first
  const pitcher = cards.find((c) => c.kind === 'pitcher')
  const last = cards[cards.length - 1]
  return {
    id: entry.id, name: entry.name, variant: entry.variant ?? '', set: entry.set, setName: set.name, series: set.series,
    pool: entry.pool, nos: [...new Set(cards.map((c) => c.number))].sort(), char: entry.character,
    pit: has('pitcher') || 'two' in con, fld: has('fielder') || 'two' in con || 'fld' in con,
    con, def, fc: cost.fieldCost, ...defenses(cards),
    throws: HAND[last.throws] ?? '', bats: HAND[last.bats] ?? '', speed: last.speed,
    start: pitcher ? (pitcher.reliefOnly ? 'R' : str(pitcher.starterStamina)) : '',
    relief: pitcher ? str(pitcher.reliefStamina) : '',
    cards: cards.map(cardInfo),
  }
}

export function deriveEntries(cardsDoc, costDoc, competition) {
  const sets = new Map(cardsDoc.sets.map((s) => [s.key, s]))
  const usable = new Set(competition.cardSets)
  return cardsDoc.entries
    .filter((e) => usable.has(e.set))
    .map((e) => derive(e, costDoc.entries[e.id] ?? { contracts: {}, fieldCost: null }, sets.get(e.set), competition))
}
