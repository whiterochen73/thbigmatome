/* 共有URL。# より後ろはサーバーへ送られない */
import { clean, isText } from './calc.js'

const b64 = (s) => btoa(String.fromCharCode(...new TextEncoder().encode(s))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
const unb64 = (s) => new TextDecoder().decode(Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), (c) => c.charCodeAt(0)))

export const encodeShare = (competitionId, team) => '#t=' + b64(JSON.stringify({ c: competitionId, type: team.type, m: team.m, f: team.f }))

/* #t= の形でない・壊れている・違う大会なら null。missing は今のデータに無い選手の人数 */
export function readShare(model, hash) {
  const h = /^#t=([\w-]+)$/.exec(hash)
  if (!h) return null
  let o
  try {
    o = JSON.parse(unb64(h[1]))
  } catch {
    return null
  }
  if (!o || typeof o !== 'object' || o.c !== model.comp.id) return null
  const ids = (Array.isArray(o.m) ? o.m : []).filter((x) => Array.isArray(x) && isText(x[0])).map((x) => x[0])
  const missing = new Set(ids.filter((id) => !model.byId.has(id))).size
  return { team: clean(model, o), missing }
}
