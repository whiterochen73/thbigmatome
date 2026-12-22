import { describe, it, expect, vi, beforeEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import { createRouter, createMemoryHistory } from 'vue-router'
import TeamMembers from '../TeamMembers.vue'
import realJa from '@/locales/ja.json'

// Test Basis: context/thbig-dugout-cost-version-impl-design.md §3.4（C-13）・§6.2（CV-INV08）・§3.3（行の cost_list_id、GET /teams/:id/cost_list）。
// D-2・D-3: シーズンの無いチームは行ごとに版が違ってよい。試合日が切り替えの前と後で版が替わる

vi.mock('@/plugins/axios', () => ({
  default: {
    get: vi.fn(),
    post: vi.fn(),
    defaults: { baseURL: '', withCredentials: false, headers: { common: {} } },
    interceptors: { request: { use: vi.fn() }, response: { use: vi.fn() } },
  },
}))
vi.mock('@/composables/useSnackbar', () => ({ useSnackbar: () => ({ showSnackbar: vi.fn() }) }))

import axios from '@/plugins/axios'

const vuetify = createVuetify({ components, directives })
const i18n = createI18n({ legacy: false, locale: 'ja', messages: { ja: realJa } })

const OLD = {
  id: 100,
  name: '2026年12月版',
  start_date: '2026-12-01',
  end_date: '2026-12-31',
  rules_year: null,
}
const NEW = {
  id: 200,
  name: '2027年版',
  start_date: '2027-01-01',
  end_date: null,
  rules_year: 2027,
}
const SWITCH_DATE = '2027-01-01'

const costRow = (costId: number, normal: number) => ({
  id: costId * 10 + normal,
  cost_id: costId,
  player_id: 1,
  player_card_id: null,
  normal_cost: normal,
  relief_only_cost: null,
  pitcher_only_cost: null,
  fielder_only_cost: null,
  two_way_cost: null,
})

// 版 100 では base、版 200 では base + 10 のコストを持つ選手
function makePlayer(id: number, base: number, overrides: Record<string, unknown> = {}) {
  return {
    id,
    name: `選手${id}`,
    short_name: `選${id}`,
    number: String(id),
    position: 'pitcher',
    throwing_hand: 'right_throw',
    batting_hand: 'right_bat',
    player_type_ids: [],
    cost_players: [
      { ...costRow(100, base), player_id: id },
      { ...costRow(200, base + 10), player_id: id },
    ],
    selected_cost_type: 'normal_cost',
    current_cost: base,
    excluded_from_team_total: false,
    available_cost_types: ['normal_cost'],
    ...overrides,
  }
}

const costListFor = (date?: string) => (date && date >= SWITCH_DATE ? NEW : OLD)

type Urls = string[]
function setupMocks(opts: {
  teamPlayers?: Record<string, unknown>[]
  candidates?: Record<string, unknown>[]
  costList?: (date?: string) => unknown
}) {
  const calls: Urls = []
  vi.mocked(axios.get).mockImplementation((url: string, config?: unknown) => {
    calls.push(url)
    const params = (config as { params?: { target_date?: string } } | undefined)?.params
    if (url.endsWith('/cost_list'))
      return Promise.resolve({
        data: { cost_list: (opts.costList ?? costListFor)(params?.target_date) },
      })
    if (url.endsWith('/team_players')) return Promise.resolve({ data: opts.teamPlayers ?? [] })
    if (url.match(/\/teams\/\d+$/))
      return Promise.resolve({
        data: { id: 1, name: '紅魔館', short_name: 'KMK', is_active: true, has_season: true },
      })
    if (url.endsWith('/season')) return Promise.resolve({ data: {} })
    if (url === '/team_registration_players')
      return Promise.resolve({ data: opts.candidates ?? [] })
    if (url === '/player-types') return Promise.resolve({ data: [] })
    if (url === '/player_cards') return Promise.resolve({ data: { player_cards: [] } })
    return Promise.resolve({ data: {} })
  })
  return calls
}

async function mountView(props: Record<string, unknown> = {}) {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/teams/:teamId/members', name: 'TeamMembers', component: { template: '<div />' } },
    ],
  })
  router.push('/teams/1/members')
  await router.isReady()
  const wrapper = mount(TeamMembers, {
    props,
    global: { plugins: [vuetify, i18n, router] },
  })
  await flushPromises()
  return wrapper
}

const costListCalls = () =>
  vi.mocked(axios.get).mock.calls.filter(([url]) => (url as string).endsWith('/cost_list'))
const teamPlayersCalls = () =>
  vi.mocked(axios.get).mock.calls.filter(([url]) => (url as string).endsWith('/team_players'))

describe('TeamMembers コスト表を時点の版で引く', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    vi.mocked(axios.post).mockReset()
  })

  // Test Basis: §6.2 C-13
  it('初めに /teams/:id/cost_list を読み、/costs は読まない（target_date を付ける）', async () => {
    const calls = setupMocks({ teamPlayers: [makePlayer(1, 5, { cost_list_id: 100 })] })
    await mountView({ asOfDate: '2026-12-20' })

    expect(calls).toContain('/teams/1/cost_list')
    expect(calls).not.toContain('/costs')
    expect(costListCalls()[0][1]).toMatchObject({ params: { target_date: '2026-12-20' } })
  })

  // Test Basis: §3.4（asOfDate が無い時はシーズンの現在日と同じ値を送る）
  it('asOfDate が無ければシーズンの現在日を target_date に使う', async () => {
    setupMocks({ teamPlayers: [] })
    vi.mocked(axios.get).mockImplementation((url: string, config?: unknown) => {
      if (url.endsWith('/season')) return Promise.resolve({ data: { current_date: '2027-01-05' } })
      if (url.endsWith('/cost_list')) {
        const d = (config as { params?: { target_date?: string } }).params?.target_date
        return Promise.resolve({ data: { cost_list: costListFor(d) } })
      }
      if (url.match(/\/teams\/\d+$/))
        return Promise.resolve({ data: { id: 1, name: 'x', short_name: 'x', is_active: true } })
      return Promise.resolve({ data: [] })
    })
    await mountView()

    expect(costListCalls()[0][1]).toMatchObject({ params: { target_date: '2027-01-05' } })
  })

  // Test Basis: §6.2 C-13・境界（切り替えの前と後）
  it.each([
    ['切り替えの前日', '2026-12-31', 100],
    ['切り替えの日', '2027-01-01', 200],
  ])('%s（%s）はサーバーが決めた版で表示する', async (_label, date, costId) => {
    setupMocks({ teamPlayers: [makePlayer(1, 5, { cost_list_id: costId })] })
    const wrapper = await mountView({ asOfDate: date })

    const expected = costId === 100 ? 5 : 15
    expect(wrapper.text()).toContain(`${expected} / 200`)
  })

  // Test Basis: §6.2 C-13（行の cost_list_id で合計を数える）・D-2・D-3
  it('行の cost_list_id で合計を数える（行ごとに版が違ってよい）', async () => {
    setupMocks({
      teamPlayers: [
        makePlayer(1, 5, { cost_list_id: 100 }), // 旧版の 5
        makePlayer(2, 7, { cost_list_id: 200 }), // 新版の 17
      ],
      costList: () => NEW,
    })
    const wrapper = await mountView()

    expect(wrapper.text()).toContain('22 / 200')
  })

  // Test Basis: §3.4（rowCostListId = p.cost_list_id ?? selectedCostListId）
  it('行に cost_list_id が無ければ画面の版で数える', async () => {
    setupMocks({ teamPlayers: [makePlayer(1, 5)], costList: () => NEW })
    const wrapper = await mountView()

    expect(wrapper.text()).toContain('15 / 200')
  })

  // Test Basis: §6.2 C-13（版の id が変わったら選手を読み直す）
  it('asOfDate を替えて版の id が変われば、版を取り直して選手を読み直す', async () => {
    setupMocks({ teamPlayers: [makePlayer(1, 5, { cost_list_id: 100 })] })
    const wrapper = await mountView({ asOfDate: '2026-12-31' })
    expect(costListCalls()).toHaveLength(1)
    const playersBefore = teamPlayersCalls().length
    const vm = wrapper.vm as unknown as { selectedCostListId: number | null }
    expect(vm.selectedCostListId).toBe(100)

    await wrapper.setProps({ asOfDate: '2027-01-01' })
    await flushPromises()

    expect(costListCalls()).toHaveLength(2)
    expect(costListCalls()[1][1]).toMatchObject({ params: { target_date: '2027-01-01' } })
    expect(vm.selectedCostListId).toBe(200)
    expect(teamPlayersCalls().length).toBeGreaterThan(playersBefore)
    expect(teamPlayersCalls().at(-1)![1]).toMatchObject({ params: { target_date: '2027-01-01' } })
  })

  // Test Basis: §3.4（同じなら今どおり fetchTeamPlayers だけ。選手の全件などは読み直さない）
  it('asOfDate を替えても版の id が同じなら、選手の一覧だけを読み直す（候補は読み直さない）', async () => {
    setupMocks({ teamPlayers: [makePlayer(1, 5, { cost_list_id: 100 })] })
    const wrapper = await mountView({ asOfDate: '2026-12-10' })
    const candidatesBefore = vi
      .mocked(axios.get)
      .mock.calls.filter(([u]) => u === '/team_registration_players').length
    const playersBefore = teamPlayersCalls().length

    await wrapper.setProps({ asOfDate: '2026-12-20' })
    await flushPromises()

    expect(
      vi.mocked(axios.get).mock.calls.filter(([u]) => u === '/team_registration_players').length,
    ).toBe(candidatesBefore)
    expect(teamPlayersCalls().length).toBe(playersBefore + 1)
    expect((wrapper.vm as unknown as { selectedCostListId: number }).selectedCostListId).toBe(100)
  })

  // Test Basis: §6.2 C-13・境界（cost_list が null）
  it('cost_list が null なら選手を読まず、読み込み表示を閉じる', async () => {
    const calls = setupMocks({ teamPlayers: [makePlayer(1, 5)], costList: () => null })
    const wrapper = await mountView()

    expect(calls).not.toContain('/costs')
    expect(teamPlayersCalls()).toHaveLength(0)
    expect(
      (wrapper.vm as unknown as { selectedCostListId: number | null }).selectedCostListId,
    ).toBe(null)
    expect((wrapper.vm as unknown as { loading: boolean }).loading).toBe(false)
  })

  // Test Basis: §6.2 C-13（足した選手は画面の版で数える）・§3.4（saveTeamMembers は画面の版の id を送る）
  it('画面で足した選手は画面の版で数え、保存は画面の版の cost_list_id を送る', async () => {
    const candidate = makePlayer(9, 3)
    setupMocks({
      teamPlayers: [makePlayer(1, 5, { cost_list_id: 100 })],
      candidates: [candidate],
      costList: () => NEW,
    })
    vi.mocked(axios.post).mockResolvedValue({ data: {} })
    const wrapper = await mountView({ asOfDate: '2027-01-05' })
    expect(wrapper.text()).toContain('5 / 200') // 既存の行は行の版（100）の 5

    const vm = wrapper.vm as unknown as { selectedPlayer: unknown; addPlayer: () => void }
    vm.selectedPlayer = candidate
    await flushPromises()
    vm.addPlayer()
    await flushPromises()

    // 5（行の版 100）+ 13（画面の版 200 の 3+10）
    expect(wrapper.text()).toContain('18 / 200')

    const save = wrapper.findAll('.v-btn').find((b) => b.text().includes('保存'))
    expect(save, '保存ボタン').toBeTruthy()
    await save!.trigger('click')
    await flushPromises()
    expect(vi.mocked(axios.post).mock.calls[0][1]).toMatchObject({ cost_list_id: 200 })
  })
})
