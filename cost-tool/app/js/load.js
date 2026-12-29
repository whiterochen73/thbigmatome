/* データの取得。参照はすべて相対パス */
export const RELOAD_KEY = 'cost-tool:reload'
export const FORMAT = 1

class HttpError extends Error {
  constructor(status) {
    super(`HTTP ${status}`)
    this.status = status
  }
}

/* 通行の Cookie が切れていたら 1 回だけ読み直し、合言葉の画面を出す。
   印を残せない時は、繰り返しを防ぐため読み直さない */
export function reloadOnce(session, reload) {
  if (session.get(RELOAD_KEY) || !session.set(RELOAD_KEY, '1')) return false
  reload()
  return true
}

export async function loadData({ competition, fetch, reload, session }) {
  const json = async (url) => {
    const res = await fetch(url, { cache: 'no-cache', credentials: 'same-origin' })
    if (!res.ok) throw new HttpError(res.status)
    return res.json()
  }
  try {
    const comp = await json(`./competitions/${competition}.json`)
    const [meta, cards, costs] = await Promise.all([json('./data/meta.json'), json('./data/cards.json'), json(`./data/${comp.costs}`)])
    if ([comp, meta, cards, costs].some((d) => d?.format !== FORMAT) || !Array.isArray(cards.entries) || !costs.entries) {
      return { status: 'error' }
    }
    session.remove(RELOAD_KEY)
    return { status: 'ok', comp, meta, cards, costs }
  } catch (e) {
    if (e.status === 403 && reloadOnce(session, reload)) return { status: 'reload' }
    return { status: 'error' }
  }
}
