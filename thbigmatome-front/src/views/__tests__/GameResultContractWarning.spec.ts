import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import ja from '@/locales/ja.json'
import GameResult from '../GameResult.vue'

// 試合日ページの「要確認の帯」: 2027 の時点に選べない契約の選手（cmd_2010。契約の切り替えの設計 §6.4.1）。
// 保存は止めず、帯と登録の段（チーム編成）の状態（要確認・赤）に出す。
// GameResult.spec.ts は 1 ファイルで 4GB 近いヒープを使う（base でも RSS 約 5GB）ため、別ファイルに分ける。PC 幅だけで確かめる。

const { mockGet, mockPut, mockPatch, mockPush, routeQuery } = vi.hoisted(() => ({
  mockGet: vi.fn(),
  mockPut: vi.fn(),
  mockPatch: vi.fn(),
  mockPush: vi.fn(),
  routeQuery: { value: {} as Record<string, string> },
}))

// 埋め込む 3 つの部品。渡された props（asOfDate / readonly）を data 属性で見えるようにする差し替え
const { embedStub } = vi.hoisted(() => {
  const embedStub = async (name: string) => {
    const { defineComponent, h } = await import('vue')
    return {
      default: defineComponent({
        name,
        props: {
          teamId: { type: Number, default: undefined },
          gameDayActions: { type: Boolean, default: false },
          asOfDate: { type: String, default: undefined },
          readonly: { type: Boolean, default: false },
        },
        setup(props) {
          return () =>
            h('div', {
              'data-embed': name,
              'data-as-of': props.asOfDate,
              'data-readonly': String(props.readonly),
            })
        },
      }),
    }
  }
  return { embedStub }
})
vi.mock('@/views/TeamMembers.vue', () => embedStub('TeamMembers'))
vi.mock('@/components/season/SeasonRosterTab.vue', () => embedStub('SeasonRosterTab'))
vi.mock('@/components/season/SeasonAbsenceTab.vue', () => embedStub('SeasonAbsenceTab'))

vi.mock('axios', () => ({
  default: {
    get: mockGet,
    put: mockPut,
    patch: mockPatch,
    defaults: { baseURL: '', withCredentials: false, headers: { common: {} } },
    interceptors: { request: { use: vi.fn() }, response: { use: vi.fn() } },
  },
}))

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { teamId: '1', scheduleId: '100' }, query: routeQuery.value }),
  useRouter: () => ({ push: mockPush }),
  onBeforeRouteLeave: vi.fn(),
  onBeforeRouteUpdate: vi.fn(),
}))

const i18n = createI18n({ legacy: false, locale: 'ja', messages: { ja } })

const gameResponse = {
  team_id: 1,
  team_name: '豊玉',
  season_id: 1,
  game_date: '2026-06-10',
  game_number: 5,
  announced_starter_id: null,
  stadium: '',
  home_away: null,
  designated_hitter_enabled: null,
  opponent_team_id: null,
  opponent_team: '',
  score: 6,
  opponent_score: 5,
  starting_lineup: null,
}

// サーバが返す試合日とみなす種別（SeasonSchedule::GAME_DATE_TYPES）
const GAME_DATE_TYPES = ['game_day', 'interleague_game_day', 'playoff_day']

const seasonResponse = {
  game_date_types: GAME_DATE_TYPES,
  current_date: '2026-06-10',
  // 今の範囲: 6/9 の結果の翌日〜次の試合日(6/10)。登録・離脱を操作できるのは 6/10 だけ
  current_range: { start_date: '2026-06-10', end_date: '2026-06-10' },
  season_schedules: [
    { id: 99, date: '2026-06-09', date_type: 'game_day' },
    { id: 100, date: '2026-06-10', date_type: 'game_day' },
    { id: 101, date: '2026-06-11', date_type: 'travel_day' },
    { id: 102, date: '2026-06-12', date_type: 'game_day' },
  ],
}

interface MountDayOptions {
  warnings?: Array<{ player_id: number; message: string }> | Error
  roster?: Array<{ player_id: number; player_name: string }>
}

describe('GameResult 試合日ページ: 選べない契約の要確認', () => {
  const mounted: Array<{ unmount: () => void }> = []

  beforeEach(() => {
    vi.clearAllMocks()
    routeQuery.value = {}
    Object.defineProperty(window, 'innerWidth', { configurable: true, writable: true, value: 1280 })
  })

  afterEach(() => {
    mounted.splice(0).forEach((w) => w.unmount())
  })

  async function mountDay(opts: MountDayOptions = {}) {
    const { warnings = [], roster = [] } = opts
    mockGet.mockImplementation((url: string) => {
      if (url === '/game/100') return Promise.resolve({ data: gameResponse })
      if (url === '/teams') return Promise.resolve({ data: [] })
      if (url === '/pitcher_appearances') return Promise.resolve({ data: [] })
      if (url === '/player_absences') return Promise.resolve({ data: [] })
      if (url === '/teams/1/season') return Promise.resolve({ data: seasonResponse })
      if (url === '/teams/1/roster') {
        return warnings instanceof Error
          ? Promise.reject(warnings)
          : Promise.resolve({ data: { contract_warnings: warnings, roster } })
      }
      return Promise.reject(new Error(`Unexpected GET ${url}`))
    })
    vi.spyOn(console, 'error').mockImplementation(() => {})
    const wrapper = mount(GameResult, {
      attachTo: document.body,
      global: {
        plugins: [createVuetify({ components, directives }), i18n],
        stubs: {
          TeamMemberSelect: true,
          TeamSelect: true,
          PitcherAppearanceTab: true,
          PitcherStatusTab: true,
          RouterLink: true,
        },
      },
    })
    await flushPromises()
    mounted.push(wrapper)
    return wrapper
  }

  type Wrapper = Awaited<ReturnType<typeof mountDay>>

  const banner = (wrapper: Wrapper) => wrapper.find('[data-testid="contract-banner"]')
  const membersState = (wrapper: Wrapper) =>
    wrapper.find('[data-testid="step-members"]').attributes('data-state')

  it('選べない契約が無ければ帯を出さず、チーム編成の段は状態を出さない（info）', async () => {
    const wrapper = await mountDay()
    expect(banner(wrapper).exists()).toBe(false)
    expect(membersState(wrapper)).toBe('info')
  })

  it('選べない契約があれば、選手名を並べた帯を出し、チーム編成の段を要確認（赤）にする', async () => {
    const wrapper = await mountDay({
      warnings: [
        { player_id: 1, message: 'x' },
        { player_id: 2, message: 'y' },
      ],
      roster: [
        { player_id: 1, player_name: '聖 白蓮' },
        { player_id: 2, player_name: '庭渡 久侘歌' },
      ],
    })
    expect(banner(wrapper).text()).toContain('選べない契約の選手がいます: 聖 白蓮、庭渡 久侘歌')
    expect(membersState(wrapper)).toBe('warn')
  })

  it('帯は役割色 state-warn の flat。名前が引けない時はサーバの文を出す', async () => {
    const wrapper = await mountDay({ warnings: [{ player_id: 9, message: '選手9の契約' }] })
    expect(banner(wrapper).classes()).toContain('bg-state-warn')
    expect(banner(wrapper).classes()).toContain('v-alert--variant-flat')
    expect(banner(wrapper).text()).toContain('選手9の契約')
  })

  it('取得に失敗しても画面は使える（帯なし・状態は info）', async () => {
    const wrapper = await mountDay({ warnings: new Error('boom') })
    expect(banner(wrapper).exists()).toBe(false)
    expect(membersState(wrapper)).toBe('info')
  })

  it('帯の「チーム編成を開く」でチーム編成の段へ移る', async () => {
    const wrapper = await mountDay({ warnings: [{ player_id: 1, message: 'x' }] })
    await wrapper.find('[data-testid="step-result"]').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="panel-members"]').isVisible()).toBe(false)
    await banner(wrapper).find('button').trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="panel-members"]').isVisible()).toBe(true)
  })
})
