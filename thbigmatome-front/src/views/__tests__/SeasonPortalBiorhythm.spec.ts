import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import { createRouter, createMemoryHistory } from 'vue-router'
import { createPinia, setActivePinia } from 'pinia'
import SeasonPortal from '../SeasonPortal.vue'
import ja from '@/locales/ja.json'

// Test Basis: context/thbig-dugout-biorhythm-display-design.md §5.4 UI-1（現在日の帯）・UI-2（カレンダーのマス。節気と土用の初日にだけ印）・UI-3（日の詳細: 節気と期間・該当選手と効果）・§7 冒頭（2026-12-15 Operator: 該当はカードの全員。1 軍 2 軍の印・既定の効果は無い）・
//   §6 段 2 受け入れ基準「該当なしの日に欄が出ないこと」・INV-B05（表の範囲外は何も出さない）・裁定 AMB-39（リリー 2 枚は別々）

const { mockGet } = vi.hoisted(() => ({ mockGet: vi.fn() }))
vi.mock('axios', () => ({
  default: {
    get: mockGet,
    post: vi.fn(),
    patch: vi.fn(),
    defaults: { baseURL: '', withCredentials: false, headers: { common: {} } },
    interceptors: { request: { use: vi.fn() }, response: { use: vi.fn() } },
  },
}))
vi.mock('@/components/season/SeasonRosterTab.vue', () => ({
  default: { name: 'SeasonRosterTab', template: '<div />' },
}))
vi.mock('@/components/season/SeasonAbsenceTab.vue', () => ({
  default: { name: 'SeasonAbsenceTab', template: '<div />' },
}))
vi.mock('@/views/TeamMembers.vue', () => ({
  default: { name: 'TeamMembers', template: '<div />' },
}))
vi.mock('@/components/season/PromotionHistoryTab.vue', () => ({
  default: { name: 'PromotionHistoryTab', template: '<div />' },
}))

const vuetify = createVuetify({ components, directives })
const i18n = createI18n({ legacy: false, locale: 'ja', messages: { ja } })

const GAME_DATE_TYPES = ['game_day', 'interleague_game_day', 'playoff_day']

const calendar = [
  { name: '清明', kind: 'sekki', start_date: '2016-04-04', end_date: '2016-04-20' },
  { name: '穀雨', kind: 'sekki', start_date: '2016-04-21', end_date: '2016-05-04' },
  { name: '春の土用', kind: 'doyo', start_date: '2016-04-17', end_date: '2016-05-04' },
]
const player = (id: number, name: string, terms: string[], effect: string | null = null) => ({
  player_id: id,
  player_name: name,
  terms,
  effect,
})
const schedules = [
  '2016-04-03',
  '2016-04-04',
  '2016-04-17',
  '2016-04-18',
  '2016-04-19',
  '2016-04-21',
].map((date, i) => ({ id: i + 1, date, date_type: 'game_day', game_result: null }))
const baseSeason = {
  id: 1,
  current_date: '2016-04-18',
  current_range: { start_date: '2016-04-18', end_date: '2016-04-18' },
  season_schedules: schedules,
  biorhythm_calendar: calendar,
  // 日ごとの引きは画面が暦の行と突き合わせる。4/4 は清明、4/18 は清明と春の土用
  biorhythm_players: [
    player(1, 'リリーホワイト', ['春分', '清明']),
    player(2, 'リリーブラック', ['春分', '清明']),
    player(3, '摩多羅 隠岐奈', ['春の土用', '夏の土用', '秋の土用'], 'ホームラン'),
    player(4, '穀雨の人', ['穀雨']),
  ],
}

const mounted: Array<{ unmount: () => void }> = []
async function mountPortal(season: object) {
  localStorage.setItem('sp_view', 'calendar')
  mockGet.mockImplementation((url: string) => {
    if (url.includes('/season'))
      return Promise.resolve({ data: { game_date_types: GAME_DATE_TYPES, ...season } })
    if (url.includes('/schedules')) return Promise.resolve({ data: [] })
    if (url.includes('/teams/')) return Promise.resolve({ data: { id: 1, name: 'チームA' } })
    return Promise.reject(new Error(`Unexpected GET: ${url}`))
  })
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/', component: { template: '<div />' } },
      { path: '/teams/:teamId/season', name: 'SeasonPortal', component: { template: '<div />' } },
      {
        path: '/teams/:teamId/season/schedules/:scheduleId/game',
        name: 'GameResult',
        component: { template: '<div />' },
      },
    ],
  })
  await router.push('/teams/1/season')
  setActivePinia(createPinia())
  const wrapper = mount(SeasonPortal, {
    props: { teamId: 1 },
    global: { plugins: [vuetify, i18n, router] },
  })
  await flushPromises()
  mounted.push(wrapper)
  return wrapper
}

const cellOf = (wrapper: Awaited<ReturnType<typeof mountPortal>>, day: string) =>
  wrapper
    .findAll('.day-cell')
    .find(
      (c) => c.find('.day-number').text() === day && !c.classes().includes('not-current-month'),
    )!

describe('SeasonPortal のバイオリズム', () => {
  beforeEach(() => vi.clearAllMocks())
  afterEach(() => {
    mounted.splice(0).forEach((w) => w.unmount())
    document.body.innerHTML = ''
    localStorage.removeItem('sp_view')
  })

  describe('UI-1 現在日の帯', () => {
    it('土用と重なる日は「清明・春の土用」と、その日に当たる選手（所属・軍を問わず全員）と効果を出す。効果は記載のある選手だけ', async () => {
      const w = await mountPortal(baseSeason)
      const strip = w.find('[data-testid="now-biorhythm"]')
      expect(strip.find('[data-testid="bio-term"]').text()).toBe('清明・春の土用')
      const items = strip.findAll('[data-testid="bio-hit"]')
      expect(items.map((e) => e.find('[data-testid="bio-name"]').text())).toEqual([
        'リリーホワイト',
        'リリーブラック',
        '摩多羅 隠岐奈',
      ])
      expect(items[0].find('[data-testid="bio-effect"]').exists()).toBe(false)
      expect(items[2].find('[data-testid="bio-effect"]').text()).toBe('ホームラン')
      expect(strip.text()).not.toMatch(/1の球|5の球/)
    })

    it('節気はあるが該当選手がいない日は、節気名だけ出して選手の欄を出さない', async () => {
      const w = await mountPortal({
        ...baseSeason,
        current_date: '2016-04-19',
        biorhythm_players: [player(4, '穀雨の人', ['穀雨'])],
      })
      const strip = w.find('[data-testid="now-biorhythm"]')
      expect(strip.find('[data-testid="bio-term"]').text()).toBe('清明・春の土用')
      expect(strip.find('[data-testid="bio-hits"]').exists()).toBe(false)
    })

    it('表の範囲外の日（節気の前日）は帯に何も出さない', async () => {
      const w = await mountPortal({ ...baseSeason, current_date: '2016-04-03' })
      expect(w.find('[data-testid="now-biorhythm"]').exists()).toBe(false)
    })

    it('API が暦の行を返さない（キー無し）場合も壊れず、何も出さない', async () => {
      const legacy: Record<string, unknown> = { ...baseSeason }
      delete legacy.biorhythm_calendar
      delete legacy.biorhythm_players
      const w = await mountPortal(legacy)
      expect(w.find('[data-testid="now-strip"]').exists()).toBe(true)
      expect(w.find('[data-testid="now-biorhythm"]').exists()).toBe(false)
      expect(w.find('[data-testid="calendar-bio-mark"]').exists()).toBe(false)
    })
  })

  describe('UI-2 カレンダーのマス', () => {
    it('節気と土用の初日のマスにだけ名前の印が出る。前日・2 日目・終わりの日には出ない', async () => {
      const w = await mountPortal(baseSeason)
      const marks = (day: string) =>
        cellOf(w, day)
          .findAll('[data-testid="calendar-bio-mark"]')
          .map((e) => e.text())
      expect(marks('4')).toEqual(['清明'])
      expect(marks('17')).toEqual(['春の土用'])
      expect(marks('21')).toEqual(['穀雨'])
      for (const d of ['3', '5', '18', '19', '20']) expect(marks(d)).toEqual([])
    })

    it('当月でないマス（前後の月の日）には印を出さない', async () => {
      const w = await mountPortal(baseSeason)
      const outside = w.findAll('.day-cell.not-current-month')
      expect(outside.length).toBeGreaterThan(0)
      for (const c of outside)
        expect(c.find('[data-testid="calendar-bio-mark"]').exists()).toBe(false)
    })
  })

  describe('UI-3 日の詳細', () => {
    it('節気と期間・土用と期間・該当選手と効果を出す。1 軍・2 軍の印は無い', async () => {
      const w = await mountPortal(baseSeason)
      await cellOf(w, '18').trigger('click')
      await flushPromises()
      const detail = document.body.querySelector('[data-testid="detail-bio"]')!
      expect(detail).not.toBeNull()
      const terms = Array.from(detail.querySelectorAll('[data-testid="bio-detail-term"]')).map(
        (e) => e.textContent!.replace(/\s+/g, ' ').trim(),
      )
      expect(terms).toEqual(['清明 4/4〜4/20', '春の土用 4/17〜5/4'])
      const names = Array.from(detail.querySelectorAll('[data-testid="bio-name"]')).map(
        (e) => e.textContent,
      )
      expect(names).toEqual(['リリーホワイト', 'リリーブラック', '摩多羅 隠岐奈'])
      expect(detail.querySelector('[data-testid="bio-squad"]')).toBeNull()
    })

    it('リリーホワイトとリリーブラックは別々の項目で出る', async () => {
      const w = await mountPortal(baseSeason)
      await cellOf(w, '4').trigger('click')
      await flushPromises()
      const names = Array.from(
        document.body.querySelectorAll('[data-testid="detail-bio"] [data-testid="bio-name"]'),
      ).map((e) => e.textContent)
      expect(names).toEqual(['リリーホワイト', 'リリーブラック'])
    })

    it('該当選手がいない日は節気と期間だけで、選手の欄を出さない', async () => {
      const w = await mountPortal({
        ...baseSeason,
        biorhythm_players: [player(4, '穀雨の人', ['穀雨'])],
      })
      await cellOf(w, '19').trigger('click')
      await flushPromises()
      expect(document.body.querySelector('[data-testid="detail-bio"]')).not.toBeNull()
      expect(
        document.body.querySelector('[data-testid="detail-bio"] [data-testid="bio-hits"]'),
      ).toBeNull()
    })

    it('表の範囲外の日（節気の前日）は詳細に節気の欄を出さない', async () => {
      const w = await mountPortal(baseSeason)
      await cellOf(w, '3').trigger('click')
      await flushPromises()
      expect(document.body.querySelector('[data-testid="detail-bio"]')).toBeNull()
    })
  })
})
