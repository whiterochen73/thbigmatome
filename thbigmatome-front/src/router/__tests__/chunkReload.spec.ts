import { describe, expect, it, vi } from 'vitest'
import { createMemoryHistory, createRouter, type Router } from 'vue-router'
import { installChunkReload, isChunkLoadError } from '../chunkReload'

// Test Basis: cmd_3030 subtask_3030a「やること 1」
const Page = { render: () => null }
const chunkError = () =>
  new TypeError('Failed to fetch dynamically imported module: https://x.test/assets/A-1.js')

const memoryStorage = (): Storage => {
  const map = new Map<string, string>()
  return {
    getItem: (k: string) => map.get(k) ?? null,
    setItem: (k: string, v: string) => void map.set(k, v),
    removeItem: (k: string) => void map.delete(k),
  } as Storage
}

// ページの読み込み 1 回分。storage を使い回すと「読み直した後のページ」になる
// initial を null にすると、最初の移動をテスト側が行う（読み直した直後は移動先が最初の移動になる）
async function boot(
  storage: () => Storage,
  current = 'https://x.test/',
  base = '/',
  initial: string | null = '/',
) {
  const failures = new Map<string, () => Error>()
  const lazy = (path: string) => () => {
    const fail = failures.get(path)
    return fail ? Promise.reject(fail()) : Promise.resolve(Page)
  }
  const router: Router = createRouter({
    history: createMemoryHistory(base),
    routes: [
      { path: '/', component: Page },
      { path: '/ok', component: Page },
      { path: '/a', component: lazy('/a') },
      { path: '/b', component: lazy('/b') },
    ],
  })
  const location = { href: current, assign: vi.fn(), reload: vi.fn() }
  const history = { state: null, replaceState: vi.fn() }
  const notify = vi.fn()
  installChunkReload(router, { storage, location, history, notify })
  if (initial) await router.push(initial)
  const go = (to: string) => router.push(to).catch(() => {})
  return { router, failures, location, history, notify, go }
}

const reloadedPage = (storage: () => Storage) => boot(storage, 'https://x.test/a', '/', null)

const shared = () => {
  const s = memoryStorage()
  return () => s
}

describe('部品の読み込み失敗の判定', () => {
  it.each([
    'Failed to fetch dynamically imported module: https://x.test/assets/A.js',
    'error loading dynamically imported module: https://x.test/assets/A.js',
    'Importing a module script failed.',
    'Unable to preload CSS for /assets/A.css',
  ])('%s は対象', (message) => {
    expect(isChunkLoadError(new TypeError(message))).toBe(true)
  })

  it.each([
    new TypeError('Failed to fetch'),
    new Error('Network Error'),
    new Error('Request failed with status code 404'),
    new TypeError("Cannot read properties of undefined (reading 'id')"),
    undefined,
    'dynamically imported module',
  ])('%s は対象外', (error) => {
    expect(isChunkLoadError(error)).toBe(false)
  })
})

describe('画面の移動で部品が読めない時', () => {
  it('1 回目は移動先を query・hash 込みで読み直す', async () => {
    const page = await boot(shared())
    page.failures.set('/a', chunkError)
    await page.go('/a?tab=roster&x=1#top')
    expect(page.location.assign).toHaveBeenCalledExactlyOnceWith('/a?tab=roster&x=1#top')
    expect(page.notify).not.toHaveBeenCalled()
  })

  it('base があれば付けて読み直す', async () => {
    const page = await boot(shared(), 'https://x.test/app/', '/app/')
    page.failures.set('/a', chunkError)
    await page.go('/a')
    expect(page.location.assign).toHaveBeenCalledExactlyOnceWith('/app/a')
  })

  it('読み直した後も失敗したら、読み直さず知らせる', async () => {
    const storage = shared()
    const first = await boot(storage)
    first.failures.set('/a', chunkError)
    await first.go('/a')
    const second = await reloadedPage(storage)
    second.failures.set('/a', chunkError)
    await second.go('/a')
    expect(second.location.assign).not.toHaveBeenCalled()
    expect(second.location.reload).not.toHaveBeenCalled()
    expect(second.notify).toHaveBeenCalledOnce()
  })

  it('読み直しが成功した後の新しい失敗は、また読み直す', async () => {
    const storage = shared()
    const first = await boot(storage)
    first.failures.set('/a', chunkError)
    await first.go('/a')
    const second = await reloadedPage(storage)
    await second.go('/a')
    second.failures.set('/b', chunkError)
    await second.go('/b')
    expect(second.location.assign).toHaveBeenCalledExactlyOnceWith('/b')
    expect(second.notify).not.toHaveBeenCalled()
  })

  it('読み直した後に知らせを出しても、別の画面を開けた後はまた読み直す', async () => {
    const storage = shared()
    const first = await boot(storage)
    first.failures.set('/a', chunkError)
    await first.go('/a')
    const second = await reloadedPage(storage)
    second.failures.set('/a', chunkError)
    await second.go('/a')
    await second.go('/ok')
    await second.go('/a')
    expect(second.location.assign).toHaveBeenCalledExactlyOnceWith('/a')
  })

  it('読み直しが取り消されて同じページに残った時は、次の失敗でまた読み直す', async () => {
    const page = await boot(shared())
    page.failures.set('/a', chunkError)
    await page.go('/a')
    await page.go('/a')
    expect(page.location.assign).toHaveBeenCalledTimes(2)
  })

  it('部品でない誤りでは読み直さない', async () => {
    const page = await boot(shared())
    page.failures.set('/a', () => new Error('Request failed with status code 500'))
    await page.go('/a')
    expect(page.location.assign).not.toHaveBeenCalled()
    expect(page.notify).not.toHaveBeenCalled()
  })

  // onError を足すと vue-router は誤りをコンソールに出さなくなるので、こちらで出す
  it('移動中の誤りは、部品の失敗でなくてもコンソールに出す', async () => {
    const spy = vi.spyOn(console, 'error').mockImplementation(() => {})
    const error = new Error('boom')
    const page = await boot(shared())
    page.failures.set('/a', () => error)
    await page.go('/a')
    expect(spy).toHaveBeenCalledWith(error)
    spy.mockRestore()
  })

  it('後の移動に追い越された古い失敗では読み直さない', async () => {
    let reject: (e: Error) => void = () => {}
    const page = await boot(shared())
    page.router.addRoute({
      path: '/slow',
      component: () => new Promise<typeof Page>((_, r) => (reject = r)),
    })
    const slow = page.go('/slow')
    await vi.waitFor(() => expect(String(reject)).not.toBe('() => {}'))
    await page.go('/ok')
    reject(chunkError())
    await slow
    expect(page.location.assign).not.toHaveBeenCalled()
    expect(page.router.currentRoute.value.path).toBe('/ok')
  })

  it('今の URL と hash だけが違う時は、URL を置き換えて再読み込みする', async () => {
    const page = await boot(shared(), 'https://x.test/a?q=1')
    page.failures.set('/a', chunkError)
    await page.go('/a?q=1#sec')
    expect(page.history.replaceState).toHaveBeenCalledWith(null, '', '/a?q=1#sec')
    expect(page.location.reload).toHaveBeenCalledOnce()
    expect(page.location.assign).not.toHaveBeenCalled()
  })

  it.each(['getItem', 'setItem', 'access'])(
    'sessionStorage が例外を投げる時（%s）は、読み直さず知らせる',
    async (where) => {
      const fail = () => {
        throw new Error('SecurityError')
      }
      const storage = () => {
        if (where === 'access') fail()
        return { ...memoryStorage(), [where]: fail } as Storage
      }
      const page = await boot(storage)
      page.failures.set('/a', chunkError)
      await page.go('/a')
      expect(page.location.assign).not.toHaveBeenCalled()
      expect(page.location.reload).not.toHaveBeenCalled()
      expect(page.notify).toHaveBeenCalledOnce()
    },
  )
})
