/* 合成データ。本番と同じ cards.json / costs の形を作り、deriveEntries を通す */
import { readFileSync } from 'node:fs'
import { deriveEntries } from '../../app/js/derive.js'
import { createModel } from '../../app/js/calc.js'

const read = (p) => JSON.parse(readFileSync(new URL(p, import.meta.url), 'utf8'))
export const competition = () => read('../../app/competitions/pennant.json')
export const sampleCards = () => read('../fixtures/data/cards.json')
export const sampleCosts = () => read('../fixtures/data/costs/pennant.json')

export const SETS = [
  { key: 'THBIG2026', name: 'THBIG2026', series: 'touhou' },
  { key: 'hachinai6.1', name: 'ハチナイ6.1', series: 'hachinai' },
  { key: 'PM2027', name: 'PM2027', series: 'original' },
  { key: 'tamayomi2', name: '球詠2', series: 'tamayomi' },
]

export function card(kind, over = {}) {
  return {
    seq: 1, kind, number: '1', throws: 'right', bats: 'right', speed: 3, bunt: 3, injury: 5,
    steal: [1, 2], starterStamina: kind === 'pitcher' ? 5 : null, reliefStamina: kind === 'pitcher' ? 2 : null,
    reliefOnly: false,
    defenses: kind === 'pitcher'
      ? [{ position: 'P', range: 3, error: 'C', throwing: null, condition: null }]
      : [{ position: 'SS', range: 3, error: 'B', throwing: null, condition: null }],
    traits: [], abilities: [], uniqueTraits: null, injuryTraits: [], image: '1-000000000000.webp', ...over,
  }
}

/* spec: {id, contracts, fieldCost?, set?, pool?, kinds?, character?, name?, cards?} */
export function build(specs, comp = competition()) {
  const costs = { format: 1, competition: 'pennant', costName: 'test', rulesYear: 2027, entries: {} }
  const entries = specs.map((s, i) => {
    const id = String(s.id ?? i + 1)
    const contracts = s.contracts ?? { fld: 1 }
    costs.entries[id] = { contracts, fieldCost: s.fieldCost === undefined ? (contracts.fld ?? 1) : s.fieldCost }
    const kinds = s.kinds ?? (('pit' in contracts || 'rel' in contracts) && !('fld' in contracts) ? ['pitcher'] : ['fielder'])
    return {
      id, name: s.name ?? `選手${id}`, variant: s.variant ?? null, set: s.set ?? 'THBIG2026', pool: s.pool ?? 'touhou',
      character: s.character ?? `char${id}`,
      cards: s.cards ?? kinds.map((k) => card(k, { number: String(s.number ?? id), ...(s.card ?? {}) })),
    }
  })
  const list = deriveEntries({ format: 1, sets: SETS, entries }, costs, comp)
  return createModel(list, comp)
}

/* 全員 1軍または 2軍の編成。契約は最初の契約 */
export function teamOf(model, ids, squad = () => 1, type = 'normal') {
  return { type, m: ids.map((id, i) => [String(id), model.byId.get(String(id)).def, squad(i)]), f: {} }
}
