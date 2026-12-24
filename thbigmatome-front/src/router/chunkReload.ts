// Dugout の更新後、前から開いていた画面は古い hash の部品を取りに行って 404 になる。
// 画面の移動で部品が読めなかった時は、移動先をブラウザごと 1 回だけ読み直して新しい版にする
import type { Router } from 'vue-router'

// 読み直す直前に書き、読み直した後のページが起動時に消す。読み直しをまたいで 1 回分だけ残る
const MARK_KEY = 'chunkReload'

// Chrome・Firefox・Safari の動的 import の失敗と、vite の CSS の preload の失敗
const CHUNK_ERROR =
  /(Failed to fetch|error loading) dynamically imported module|Importing a module script failed|Unable to preload CSS/i

export interface ChunkReloadOptions {
  notify: () => void
  storage?: () => Storage
  location?: Pick<Location, 'href' | 'assign' | 'reload'>
  history?: Pick<History, 'state' | 'replaceState'>
}

export function isChunkLoadError(error: unknown): boolean {
  return error instanceof Error && CHUNK_ERROR.test(error.message)
}

export function installChunkReload(
  router: Router,
  {
    notify,
    storage = () => window.sessionStorage,
    location = window.location,
    history = window.history,
  }: ChunkReloadOptions,
): void {
  // このページが読み直しで開かれ、まだ一度も移動に成功していない
  let reloaded = false
  try {
    reloaded = storage().getItem(MARK_KEY) !== null
    storage().removeItem(MARK_KEY)
  } catch {
    // sessionStorage が使えない。下の setItem か、ここで読めた印で繰り返しを止める
  }

  // 最後に始まった移動。後の移動に追い越された古い失敗で、今の画面を読み直さないために持つ
  let latest: string | undefined
  router.beforeEach((to) => {
    latest = to.fullPath
  })
  router.afterEach((_to, _from, failure) => {
    if (!failure) reloaded = false
  })

  // 印を残せた時だけ true。残せないと読み直しを止める手立てが無いので、読み直さない
  const mark = (): boolean => {
    try {
      const store = storage()
      if (store.getItem(MARK_KEY) === null) store.setItem(MARK_KEY, '1')
      return true
    } catch {
      return false
    }
  }

  router.onError((error, to) => {
    // listener があると vue-router は誤りを出さないので、ここで出す
    console.error(error)
    if (!isChunkLoadError(error) || to.fullPath !== latest) return
    if (reloaded || !mark()) {
      notify()
      return
    }
    const href = router.resolve(to).href
    const target = new URL(href, location.href)
    const current = new URL(location.href)
    // hash しか違わない URL への assign はページを読み直さない
    if (target.hash && target.pathname + target.search === current.pathname + current.search) {
      history.replaceState(history.state, '', href)
      location.reload()
    } else {
      location.assign(href)
    }
  })
}
