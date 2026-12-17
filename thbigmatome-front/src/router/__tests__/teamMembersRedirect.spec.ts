import { beforeEach, describe, expect, it, vi } from 'vitest'
import type { NavigationGuard, RouteLocationNormalized } from 'vue-router'

const get = vi.hoisted(() => vi.fn())
vi.mock('@/plugins/axios', () => ({ default: { get } }))

import router from '../index'

// Test Basis: thbig-dugout-roster-correction-design.md §6.7・§8.7（RC-UI-07）
const guardOf = (): NavigationGuard => {
  const record = router.getRoutes().find((r) => r.path === '/teams/:teamId/members')
  const g = record?.beforeEnter
  const fn = Array.isArray(g) ? g[0] : g
  if (!fn) throw new Error('beforeEnter が無い')
  return fn as NavigationGuard
}
const to = (teamId: string) =>
  ({ params: { teamId }, query: {}, path: `/teams/${teamId}/members` }) as unknown as RouteLocationNormalized
const run = (teamId: string) => guardOf()(to(teamId), to(teamId), vi.fn())

describe('/teams/:teamId/members の振り分け', () => {
  beforeEach(() => get.mockReset())

  it('has_season が真ならシーズン画面のチーム編成タブへ回す', async () => {
    get.mockResolvedValue({ data: { id: 1, has_season: true } })
    const result = await run('1')
    expect(get).toHaveBeenCalledWith('/teams/1')
    expect(result).toEqual({ name: 'SeasonPortal', params: { teamId: '1' }, query: { tab: 'members' } })
    const resolved = router.resolve(result as { name: string; params: { teamId: string }; query: { tab: string } })
    expect(resolved.fullPath).toBe('/teams/1/season?tab=members')
  })

  it('has_season が偽ならそのまま TeamMembers を開く', async () => {
    get.mockResolvedValue({ data: { id: 2, has_season: false } })
    const result = await run('2')
    expect(result === undefined || result === true).toBe(true)
  })

  it('GET /teams/:id が失敗してもそのまま開く', async () => {
    get.mockRejectedValueOnce({ response: { status: 500 } })
    const result = await run('1')
    expect(result === undefined || result === true).toBe(true)
  })

  it('ルートの題は「チーム編成」のまま', () => {
    const r = router.getRoutes().find((x) => x.path === '/teams/:teamId/members')
    expect(r?.meta.title).toBe('チーム編成')
  })
})
