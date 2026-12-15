import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import ja from '@/locales/ja.json'
import GameResult from '../GameResult.vue'

// Test Basis: context/thbig-dugout-biorhythm-display-design.md §5.4 UI-5（試合日ページの見出し。日付の下に節気名と、その日に当たる選手と効果）・§7 冒頭（2026-12-15 Operator: 該当はカードの全員。既定の効果は出さない）・
//   §5.4「該当選手がいない日は選手の欄そのものを出さない」・INV-B05（表の範囲外は出さない）・§6 段 2「4 か所に配線」・裁定 AMB-39

const { mockGet, mockPut, mockPatch, mockPush } = vi.hoisted(() => ({
  mockGet: vi.fn(),
  mockPut: vi.fn(),
  mockPatch: vi.fn(),
  mockPush: vi.fn(),
}))
const { embedStub } = vi.hoisted(() => {
  const embedStub = async (name: string) => {
    const { defineComponent, h } = await import('vue')
    return {
      default: defineComponent({ name, setup: () => () => h('div', { 'data-embed': name }) }),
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
  useRoute: () => ({ params: { teamId: '1', scheduleId: '100' }, query: {} }),
  useRouter: () => ({ push: mockPush }),
  onBeforeRouteLeave: vi.fn(),
  onBeforeRouteUpdate: vi.fn(),
}))

const i18n = createI18n({ legacy: false, locale: 'ja', messages: { ja } })

const gameResponse = {
  team_id: 1,
  team_name: '豊玉',
  season_id: 1,
  game_date: '2016-04-18',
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
const seasonResponse = {
  game_date_types: ['game_day', 'interleague_game_day', 'playoff_day'],
  current_date: '2016-04-18',
  current_range: { start_date: '2016-04-18', end_date: '2016-04-18' },
  season_schedules: [{ id: 100, date: '2016-04-18', date_type: 'game_day' }],
}
const hit = (id: number, name: string, effect: string | null) => ({
  player_id: id,
  player_name: name,
  terms: ['春分', '清明'],
  effect,
})
const bio = {
  sekki: { name: '清明', start_date: '2016-04-04', end_date: '2016-04-20' },
  doyo: { name: '春の土用', start_date: '2016-04-17', end_date: '2016-05-04' },
  names: ['清明', '春の土用'],
  hits: [
    hit(1, 'リリーホワイト', null),
    hit(2, 'リリーブラック', null),
    hit(3, '摩多羅 隠岐奈', 'ホームラン'),
  ],
}

const mounted: Array<{ unmount: () => void }> = []
async function mountDay(biorhythm: unknown) {
  mockGet.mockImplementation((url: string) => {
    if (url === '/game/100') return Promise.resolve({ data: { ...gameResponse, biorhythm } })
    if (url === '/teams') return Promise.resolve({ data: [] })
    if (url === '/pitcher_appearances') return Promise.resolve({ data: [] })
    if (url === '/player_absences') return Promise.resolve({ data: [] })
    if (url === '/teams/1/season') return Promise.resolve({ data: seasonResponse })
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

describe('GameResult 見出しのバイオリズム（UI-5）', () => {
  beforeEach(() => vi.clearAllMocks())
  afterEach(() => {
    mounted.splice(0).forEach((w) => w.unmount())
    vi.restoreAllMocks()
  })

  it('見出しの中に節気名（土用と重なる日は「清明・春の土用」）と 該当選手・効果を出す。リリー 2 人は別々', async () => {
    const w = await mountDay(bio)
    const head = w.find('[data-testid="game-day-head"]')
    const area = head.find('[data-testid="head-biorhythm"]')
    expect(area.exists()).toBe(true)
    expect(area.find('[data-testid="bio-term"]').text()).toBe('清明・春の土用')
    const items = area.findAll('[data-testid="bio-hit"]')
    expect(items.map((e) => e.find('[data-testid="bio-name"]').text())).toEqual([
      'リリーホワイト',
      'リリーブラック',
      '摩多羅 隠岐奈',
    ])
    expect(items[2].find('[data-testid="bio-effect"]').text()).toBe('ホームラン')
    // 記載の無いカードは名前だけ（既定の 1 の球は出さない）。1 軍・2 軍の印も無い
    expect(items[0].find('[data-testid="bio-effect"]').exists()).toBe(false)
    expect(area.text()).not.toMatch(/1の球|5の球/)
    expect(area.find('[data-testid="bio-squad"]').exists()).toBe(false)
  })

  it('該当選手が 0 人の日は節気名だけで、選手の欄を出さない', async () => {
    const w = await mountDay({ ...bio, hits: [] })
    const area = w.find('[data-testid="head-biorhythm"]')
    expect(area.find('[data-testid="bio-term"]').exists()).toBe(true)
    expect(area.find('[data-testid="bio-hits"]').exists()).toBe(false)
  })

  it('表の範囲外の日（biorhythm が null）・API がキーを返さない場合は何も出さない', async () => {
    expect((await mountDay(null)).find('[data-testid="head-biorhythm"]').exists()).toBe(false)
    expect((await mountDay(undefined)).find('[data-testid="head-biorhythm"]').exists()).toBe(false)
  })
})
