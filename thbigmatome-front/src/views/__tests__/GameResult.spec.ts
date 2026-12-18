import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest'
import { onBeforeUnmount } from 'vue'
import { mount, flushPromises } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import ja from '@/locales/ja.json'
import GameResult from '../GameResult.vue'
import DateTypeDialog from '@/components/gameDay/DateTypeDialog.vue'
import FieldCostCalculator from '@/components/gameDay/FieldCostCalculator.vue'
import { appBarTitle } from '@/composables/useAppBarTitle'

const { mockGet, mockPut, mockPatch, mockPush, routeGuards, routeQuery } = vi.hoisted(() => ({
  mockGet: vi.fn(),
  mockPut: vi.fn(),
  mockPatch: vi.fn(),
  mockPush: vi.fn(),
  // ?tab= などの URL クエリ（テストごとに差し替える）
  routeQuery: { value: {} as Record<string, string> },
  // 画面が登録した離脱ガード（onBeforeRouteLeave / onBeforeRouteUpdate）。テストから直接呼ぶ
  routeGuards: {
    leave: null as null | (() => Promise<boolean> | boolean),
    update: null as null | (() => Promise<boolean> | boolean),
  },
}))

// 相手名を押して他チームの画面へ移る時の、選択中チームの切り替え（上の青い帯のチーム名）
const { mockSelectTeam } = vi.hoisted(() => ({ mockSelectTeam: vi.fn() }))
vi.mock('@/stores/teamSelection', () => ({
  useTeamSelectionStore: () => ({ selectTeam: mockSelectTeam }),
}))

// 埋め込む 3 つの部品（シーズンポータルのタブと同じ部品）。中身は別のスペックで検証しているので、ここでは
// 「いつ描画されるか」「何を渡されるか」を見る差し替え（マウント・アンマウント回数を数える）
const { embedLog, embedStub } = vi.hoisted(() => {
  const embedLog = {
    mounts: {} as Record<string, number>,
    unmounts: {} as Record<string, number>,
  }
  const embedStub = async (name: string) => {
    const { defineComponent, h, onBeforeUnmount } = await import('vue')
    return {
      default: defineComponent({
        name,
        props: {
          teamId: { type: Number, default: undefined },
          gameDayActions: { type: Boolean, default: false },
          // 開いた日の日付で読み書きする（asOfDate）。操作できない日は readonly
          asOfDate: { type: String, default: undefined },
          readonly: { type: Boolean, default: false },
          // SeasonAbsenceTab の区分の既定値（他の埋め込みは受け取らない）
          defaultPhase: { type: String, default: undefined },
        },
        setup(props) {
          embedLog.mounts[name] = (embedLog.mounts[name] ?? 0) + 1
          onBeforeUnmount(() => {
            embedLog.unmounts[name] = (embedLog.unmounts[name] ?? 0) + 1
          })
          return () =>
            h('div', {
              'data-embed': name,
              'data-default-phase': props.defaultPhase,
              'data-as-of': props.asOfDate,
              'data-readonly': String(props.readonly),
            })
        },
      }),
    }
  }
  return { embedLog, embedStub }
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
  onBeforeRouteLeave: (guard: () => Promise<boolean> | boolean) => {
    routeGuards.leave = guard
  },
  onBeforeRouteUpdate: (guard: () => Promise<boolean> | boolean) => {
    routeGuards.update = guard
  },
}))

const vuetify = createVuetify({ components, directives })
const i18n = createI18n({ legacy: false, locale: 'ja', messages: { ja } })

const gameResponse = {
  team_id: 1,
  team_name: '豊玉',
  season_id: 1,
  game_date: '2026-06-10',
  game_number: 5,
  announced_starter_id: null,
  stadium: '',
  stadium_code: null,
  local_stadium_name: null,
  // サーバが返す選択肢（config/game_stadiums.yml の一部。種別は 4 種を 1 件ずつ）
  stadium_choices: [
    { code: 'tokyo_dome', name: '東京ドーム', kind: 'home' },
    { code: 'koshien', name: '阪神甲子園球場', kind: 'home' },
    { code: 'kobe', name: 'ほっともっとフィールド神戸', kind: 'sub_home' },
    { code: 'gensokyo', name: '幻想郷スタジアム', kind: 'gensokyo' },
    { code: 'local', name: '地方球場', kind: 'local' },
  ],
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

async function mountView() {
  mockGet.mockImplementation((url: string) => {
    if (url === '/game/100') return Promise.resolve({ data: { ...gameResponse } })
    if (url === '/teams') return Promise.resolve({ data: [] })
    if (url === '/pitcher_appearances') return Promise.resolve({ data: [] })
    if (url === '/player_absences') return Promise.resolve({ data: [] })
    if (url === '/teams/1/season') return Promise.resolve({ data: seasonResponse })
    return Promise.reject(new Error(`Unexpected GET ${url}`))
  })
  const wrapper = mount(GameResult, {
    global: {
      plugins: [vuetify, i18n],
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
  return wrapper
}

// Test Basis: thbig-dugout-visual-stage5-mapping.md §5.5, §7 b2-20〜b2-23 / subtask_1787r 申し送り3
it('GameResult の四種の確認は destructive を付けない', async () => {
  const wrapper = await mountView()
  const open = vi.spyOn(wrapper.vm.confirmDialog!, 'open').mockResolvedValue(false)
  await wrapper.vm.updateDateType('travel_day')
  wrapper.vm.gameLogText = '既存ログ'
  const bytes = new TextEncoder().encode('新しいログ')
  await wrapper.vm.onGameLogFileChange({
    target: {
      files: [{ size: bytes.byteLength, arrayBuffer: async () => bytes.buffer }],
      value: 'x',
    },
  } as unknown as Event)
  wrapper.vm.gameData.score = 9
  await wrapper.vm.confirmDiscard()
  await wrapper.vm.goToGameDay(101)
  expect(open).toHaveBeenCalledTimes(4)
  for (const call of open.mock.calls) expect(call[2]).toBeUndefined()
  wrapper.unmount()
})

// cmd_1775 第1段 QC の残り(2): 得点は保存できたが投手の判定の作り直しに失敗した時、画面で分かるようにする
describe('GameResult 得点の保存', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('通常の保存は「保存しました」を success で表示する', async () => {
    const wrapper = await mountView()
    mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })

    await wrapper.vm.saveGame()

    expect(mockPut).toHaveBeenCalledWith(
      '/game/100',
      expect.objectContaining({ score: 6, opponent_score: 5 }),
    )
    expect(wrapper.vm.snackbarText).toBe('保存しました')
    expect(wrapper.vm.snackbarColor).toBe('success')
  })

  it('応答に warnings があれば、判定の作り直しに失敗し後で作り直しが必要と warning で表示する（長めに出す）', async () => {
    const wrapper = await mountView()
    mockPut.mockResolvedValueOnce({
      data: {
        id: 100,
        warnings: [
          '得点は保存しましたが、投手の判定の作り直しに失敗しました。後で作り直しが必要です',
        ],
      },
    })

    await wrapper.vm.saveGame()

    expect(wrapper.vm.snackbarText).toContain('判定の作り直しに失敗')
    expect(wrapper.vm.snackbarText).toContain('後で作り直しが必要')
    expect(wrapper.vm.snackbarColor).toBe('warning')
    expect(wrapper.vm.snackbarTimeout).toBeGreaterThan(3000)
  })

  it('warnings キーが無い応答（旧サーバ）でも通常の成功として扱う', async () => {
    const wrapper = await mountView()
    mockPut.mockResolvedValueOnce({ data: { id: 100 } })

    await wrapper.vm.saveGame()

    expect(wrapper.vm.snackbarText).toBe('保存しました')
  })

  it('保存自体が失敗したら従来どおりエラー表示', async () => {
    const wrapper = await mountView()
    mockPut.mockRejectedValueOnce(new Error('500'))
    vi.spyOn(console, 'error').mockImplementation(() => {})

    await wrapper.vm.saveGame()

    expect(wrapper.vm.snackbarText).toBe('保存に失敗しました')
    expect(wrapper.vm.snackbarColor).toBe('error')
  })
})

// cmd_1775 第3段 E12: 試合結果でノーゲームを選べる（精神疲労・精神崩壊は入れない — Operator 決定 2026-10-26）
describe('GameResult ノーゲーム', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  async function mountWith(extra: Record<string, unknown> = {}) {
    mockGet.mockImplementation((url: string) => {
      if (url === '/game/100') return Promise.resolve({ data: { ...gameResponse, ...extra } })
      if (url === '/teams') return Promise.resolve({ data: [] })
      if (url === '/pitcher_appearances') return Promise.resolve({ data: [] })
      if (url === '/teams/1/season') return Promise.resolve({ data: seasonResponse })
      return Promise.reject(new Error(`Unexpected GET ${url}`))
    })
    const wrapper = mount(GameResult, {
      global: {
        plugins: [vuetify, i18n],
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
    return wrapper
  }

  it('既定はノーゲームでない。勝敗は得点から決まる（6-5 は win、5-6 は lose、同点は draw）', async () => {
    const wrapper = await mountWith()
    expect(wrapper.vm.pitcherGameResult).toBe('win')
    wrapper.vm.gameData.score = 5
    wrapper.vm.gameData.opponent_score = 6
    expect(wrapper.vm.pitcherGameResult).toBe('lose')
    wrapper.vm.gameData.opponent_score = 5
    expect(wrapper.vm.pitcherGameResult).toBe('draw')
  })

  it('ノーゲームのチェックを入れると、得点に依らず投手へ渡す結果が no_game になる', async () => {
    const wrapper = await mountWith()
    const input = wrapper.find('[data-testid="no-game-checkbox"] input')
    expect(input.exists()).toBe(true)
    await input.setValue(true)
    expect(wrapper.vm.gameData.no_game).toBe(true)
    expect(wrapper.vm.pitcherGameResult).toBe('no_game')
  })

  it('チェックを外すと得点から決める結果に戻る', async () => {
    const wrapper = await mountWith({ no_game: true })
    expect(wrapper.vm.pitcherGameResult).toBe('no_game')
    await wrapper.find('[data-testid="no-game-checkbox"] input').setValue(false)
    expect(wrapper.vm.pitcherGameResult).toBe('win')
  })

  it('保存済みのノーゲーム（API の no_game: true）はチェックが入った状態で開く', async () => {
    const wrapper = await mountWith({ no_game: true })
    const input = wrapper.find('[data-testid="no-game-checkbox"] input')
    expect((input.element as HTMLInputElement).checked).toBe(true)
  })

  it('保存は no_game を PUT /game に含める', async () => {
    const wrapper = await mountWith()
    await wrapper.find('[data-testid="no-game-checkbox"] input').setValue(true)
    mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
    await wrapper.vm.saveGame()
    expect(mockPut).toHaveBeenCalledWith('/game/100', expect.objectContaining({ no_game: true }))
  })

  it('得点が無い（未入力）ときも no_game を選べる', async () => {
    const wrapper = await mountWith({ score: null, opponent_score: null })
    expect(wrapper.vm.pitcherGameResult).toBe('draw')
    await wrapper.find('[data-testid="no-game-checkbox"] input').setValue(true)
    expect(wrapper.vm.pitcherGameResult).toBe('no_game')
  })

  it('保存の成功後、登板記録タブの保存済み結果区分を再取得させる（判定が作り直されるため）。失敗時・タブ未表示でも保存は成功扱い', async () => {
    const refresh = vi.fn().mockResolvedValue(undefined)
    mockGet.mockImplementation((url: string) => {
      if (url === '/game/100') return Promise.resolve({ data: gameResponse })
      if (url === '/teams') return Promise.resolve({ data: [] })
      if (url === '/pitcher_appearances') return Promise.resolve({ data: [] })
      if (url === '/teams/1/season') return Promise.resolve({ data: seasonResponse })
      return Promise.reject(new Error(`Unexpected GET ${url}`))
    })
    const wrapper = mount(GameResult, {
      global: {
        plugins: [vuetify, i18n],
        stubs: {
          TeamMemberSelect: true,
          TeamSelect: true,
          PitcherAppearanceTab: {
            props: ['gameResult'],
            methods: { refreshSavedResultCategories: refresh },
            template: '<div data-testid="tab-stub">{{ gameResult }}</div>',
          },
          PitcherStatusTab: true,
          RouterLink: true,
        },
      },
    })
    await flushPromises()
    wrapper.vm.activeTab = 'pitchers'
    await flushPromises()
    expect(wrapper.find('[data-testid="tab-stub"]').text()).toBe('win')
    mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })

    await wrapper.vm.saveGame()

    expect(refresh).toHaveBeenCalledTimes(1)
    expect(wrapper.vm.snackbarText).toBe('保存しました')
  })

  it('登板記録タブがまだ開かれていなくても、保存は成功する（再取得の対象がいない）', async () => {
    const wrapper = await mountWith()
    mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
    await wrapper.vm.saveGame()
    expect(wrapper.vm.snackbarText).toBe('保存しました')
  })
})

// cmd_1783 試合日ページ: 同じ状態・同じ判定から、幅によって 2 つの形で描く。
//   PC 幅（md 以上 = 960px〜）: 上部のステッパー + タブ切り替え（順番は強制しない）
//   スマホ幅（960px 未満）    : 段を縦に積んで折りたたむ
// 状態表示・赤い帯・離脱ガード・前後の試合日は両方の形で同じ振る舞いを確かめる。
const PHONE_WIDTH = 390
const PC_WIDTH = 1280
const DEFAULT_WIDTH = 1024

// Vuetify の useDisplay は window.innerWidth から幅区分を決める（createVuetify の時点で読む）
function setViewportWidth(width: number) {
  Object.defineProperty(window, 'innerWidth', { configurable: true, writable: true, value: width })
}

interface MountDayOptions {
  game?: Record<string, unknown>
  appearances?: unknown[] | Error
  absences?: Array<{ start_date: string; phase: string }> | Error
  season?: Record<string, unknown> | Error
  width?: number
  query?: Record<string, string>
  // 登板記録タブの差し替え（マウント回数を数えるなど）
  pitcherStub?: unknown
  // 指定すると、シーズンの取得がこの Promise の解決まで終わらない（読み込み中の操作を再現する）
  seasonGate?: Promise<void>
}

const LAYOUTS = [
  { name: 'スマホ幅（縦積み・折りたたみ）', width: PHONE_WIDTH, kind: 'section' },
  { name: 'PC 幅（ステッパー + タブ）', width: PC_WIDTH, kind: 'step' },
] as const

describe.each(LAYOUTS)('GameResult 試合日ページ: $name', ({ width, kind }) => {
  // body に取り付けるので、テストごとに外す（ダイアログ・beforeunload の受け手が前のテストから残らないように）
  const mounted: Array<{ unmount: () => void }> = []

  beforeEach(() => {
    vi.clearAllMocks()
    routeGuards.leave = null
    routeGuards.update = null
    routeQuery.value = {}
    embedLog.mounts = {}
    embedLog.unmounts = {}
  })

  afterEach(() => {
    mounted.splice(0).forEach((w) => w.unmount())
    setViewportWidth(DEFAULT_WIDTH)
  })

  async function mountDay(opts: MountDayOptions = {}) {
    const { game = {}, appearances = [], absences = [], season = seasonResponse } = opts
    mockGet.mockImplementation((url: string) => {
      if (url === '/game/100') return Promise.resolve({ data: { ...gameResponse, ...game } })
      if (url === '/teams') return Promise.resolve({ data: [] })
      if (url === '/teams/1/roster') return Promise.resolve({ data: { roster: [] } })
      if (url === '/pitcher_appearances') {
        return appearances instanceof Error
          ? Promise.reject(appearances)
          : Promise.resolve({ data: appearances })
      }
      if (url === '/player_absences') {
        return absences instanceof Error
          ? Promise.reject(absences)
          : Promise.resolve({ data: absences })
      }
      if (url === '/teams/1/season') {
        if (season instanceof Error) return Promise.reject(season)
        const response = { data: { game_date_types: GAME_DATE_TYPES, ...season } }
        return opts.seasonGate ? opts.seasonGate.then(() => response) : Promise.resolve(response)
      }
      return Promise.reject(new Error(`Unexpected GET ${url}`))
    })
    vi.spyOn(console, 'error').mockImplementation(() => {})
    routeQuery.value = opts.query ?? {}
    setViewportWidth(opts.width ?? width)
    const wrapper = mount(GameResult, {
      attachTo: document.body,
      global: {
        plugins: [createVuetify({ components, directives }), i18n],
        stubs: {
          TeamMemberSelect: true,
          TeamSelect: true,
          PitcherAppearanceTab: (opts.pitcherStub as never) ?? true,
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

  // Test Basis: dh-registration-design DH-R06 / DH-R07
  describe('DH の選択欄', () => {
    const dhSelect = (w: Wrapper) => w.findComponent('[data-testid="dh-select"]')

    // Test Basis: dh-registration-design DH-R07
    it('保存値 null で選べる行は、DH ありを選んだ状態で開き、触れる', async () => {
      const wrapper = await mountDay({
        game: {
          designated_hitter_enabled: null,
          dh_selectable: true,
          dh_selectable_without_real_date: true,
          dh_fixed_from: '2026-12-20',
        },
      })
      expect(wrapper.vm.gameData.designated_hitter_enabled).toBe(true)
      expect(dhSelect(wrapper).props('disabled')).toBe(false)
      expect(wrapper.vm.setupDirty).toBe(false)
    })

    // Test Basis: dh-registration-design DH-R07
    it('保存値 false で選べる行は false のまま開く', async () => {
      const wrapper = await mountDay({
        game: {
          designated_hitter_enabled: false,
          dh_selectable: true,
          dh_selectable_without_real_date: true,
          dh_fixed_from: '2026-12-20',
        },
      })
      expect(wrapper.vm.gameData.designated_hitter_enabled).toBe(false)
    })

    // Test Basis: dh-registration-design DH-R06
    it('選べない行（real_date 2026-12-20）は DH あり固定で触れない', async () => {
      const wrapper = await mountDay({
        game: {
          designated_hitter_enabled: true,
          real_date: '2026-12-20',
          dh_selectable: false,
          dh_selectable_without_real_date: true,
          dh_fixed_from: '2026-12-20',
        },
      })
      expect(dhSelect(wrapper).props('disabled')).toBe(true)
      expect(wrapper.vm.gameData.designated_hitter_enabled).toBe(true)
    })

    // Test Basis: dh-registration-design DH-R06
    it('real_date を 2026-12-20 に変えると、その場で固定される（false だった値も true に直る）', async () => {
      const wrapper = await mountDay({
        game: {
          designated_hitter_enabled: false,
          real_date: '2026-12-19',
          dh_selectable: true,
          dh_selectable_without_real_date: true,
          dh_fixed_from: '2026-12-20',
        },
      })
      expect(dhSelect(wrapper).props('disabled')).toBe(false)
      wrapper.vm.gameData.real_date = '2026-12-20'
      await flushPromises()
      expect(dhSelect(wrapper).props('disabled')).toBe(true)
      expect(wrapper.vm.gameData.designated_hitter_enabled).toBe(true)
    })

    // Test Basis: dh-registration-design DH-R06
    it('real_date を 2026-12-19 に戻すと触れるようになる', async () => {
      const wrapper = await mountDay({
        game: {
          designated_hitter_enabled: true,
          real_date: '2026-12-20',
          dh_selectable: false,
          dh_selectable_without_real_date: true,
          dh_fixed_from: '2026-12-20',
        },
      })
      wrapper.vm.gameData.real_date = '2026-12-19'
      await flushPromises()
      expect(dhSelect(wrapper).props('disabled')).toBe(false)
    })

    // Test Basis: dh-registration-design DH-R06
    it('選べない行は、保存した後も DH あり固定のまま触れない', async () => {
      const wrapper = await mountDay({
        game: {
          designated_hitter_enabled: true,
          real_date: '2026-12-20',
          dh_selectable: false,
          dh_selectable_without_real_date: false,
          dh_fixed_from: '2026-12-20',
        },
      })
      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await wrapper.vm.saveGame()
      await flushPromises()
      expect(dhSelect(wrapper).props('disabled')).toBe(true)
      expect(wrapper.vm.gameData.designated_hitter_enabled).toBe(true)
    })

    // Test Basis: dh-registration-design DH-R06
    it('初回の結果の保存で選べなくなった時は、応答の判定で固定する（real_date が無い行）', async () => {
      const wrapper = await mountDay({
        game: {
          designated_hitter_enabled: true,
          dh_selectable: true,
          dh_selectable_without_real_date: true,
          dh_fixed_from: '2026-12-20',
        },
      })
      expect(dhSelect(wrapper).props('disabled')).toBe(false)
      mockPut.mockResolvedValueOnce({ data: { id: 100, dh_selectable_without_real_date: false } })
      await wrapper.vm.saveGame()
      await flushPromises()
      expect(dhSelect(wrapper).props('disabled')).toBe(true)
    })

    // Test Basis: dh-registration-design DH-R06
    it('real_date を空にしたら、サーバーが返した「real_date が無い時の判定」で当て直す', async () => {
      const wrapper = await mountDay({
        game: {
          designated_hitter_enabled: true,
          real_date: '2026-12-19',
          dh_selectable: true,
          dh_selectable_without_real_date: false,
          dh_fixed_from: '2026-12-20',
        },
      })
      wrapper.vm.gameData.real_date = null
      await flushPromises()
      expect(dhSelect(wrapper).props('disabled')).toBe(true)
    })
  })

  // Test Basis: thbig-dugout-2027-prep-design.md §8.1 GameResult・§7.2・Y27-P2・Y27-S5
  it('フィールドコストの段を開くと計算機が出て、limit に rule_set.field_cost_limit が渡る', async () => {
    const wrapper = await mountDay({
      game: { rule_set: { year: 2027, field_cost_limit: 70 } },
    })
    expect(wrapper.find('[data-testid="field-cost-calculator"]').exists()).toBe(false)
    wrapper.vm.pickStep('fieldCost')
    await flushPromises()
    const calc = wrapper.findComponent(FieldCostCalculator)
    expect(calc.exists()).toBe(true)
    expect(calc.props('limit')).toBe(70)
    expect(calc.props('teamId')).toBe(1)
    expect(calc.props('gameDate')).toBe('2026-06-10')
    expect(wrapper.find('[data-testid="fc-diff"]').exists()).toBe(true)
  })

  it('legacy の行（rules_year が null）でも、サーバーが返す上限 70 がそのまま渡る', async () => {
    const wrapper = await mountDay({
      game: { rule_set: { year: null, field_cost_limit: 70 } },
    })
    wrapper.vm.pickStep('fieldCost')
    await flushPromises()
    expect(wrapper.findComponent(FieldCostCalculator).props('limit')).toBe(70)
  })

  it('rule_set が無い応答では上限を渡さず、差を出さない', async () => {
    const wrapper = await mountDay()
    wrapper.vm.pickStep('fieldCost')
    await flushPromises()
    const calc = wrapper.findComponent(FieldCostCalculator)
    expect(calc.exists()).toBe(true)
    expect(calc.props('limit') ?? null).toBeNull()
    expect(wrapper.find('[data-testid="fc-diff"]').exists()).toBe(false)
  })

  it('試合の無い日には fieldCost の段が無い', async () => {
    const wrapper = await mountDay({
      season: {
        ...seasonResponse,
        season_schedules: [{ id: 100, date: '2026-06-10', date_type: 'travel_day' }],
      },
    })
    expect(wrapper.vm.steps.map((step: { id: string }) => step.id)).not.toContain('fieldCost')
  })

  // 段（スマホ幅）・ステップ（PC 幅）の状態。どちらの形でも同じ data-state を持つ
  const state = (wrapper: Wrapper, id: string) =>
    wrapper.find(`[data-testid="${kind}-${id}"]`).attributes('data-state')

  // 段・ステップの中身の入れ物（要約の文字を含む）
  const body = (wrapper: Wrapper, id: string) =>
    wrapper.find(`[data-testid="${kind === 'section' ? 'section' : 'panel'}-${id}"]`)

  // 行き先が見える状態か（スマホ幅 = 段が開いている、PC 幅 = そのステップが選ばれている）
  const isShown = (wrapper: Wrapper, id: string) =>
    kind === 'section' ? !!wrapper.vm.openSections[id] : body(wrapper, id).isVisible()

  const appearanceRows = (n: number) =>
    Array.from({ length: n }, (_, i) => ({ id: i + 1, pitcher_id: 10 + i }))

  // 画面幅を変える（Vuetify の useDisplay は resize を間引いて反映する）
  const resizeTo = async (newWidth: number) => {
    setViewportWidth(newWidth)
    window.dispatchEvent(new Event('resize'))
    await new Promise((r) => setTimeout(r, 200))
    await flushPromises()
  }

  // 「未保存の編集がある」と知らせてくる登板記録タブの差し替え（ボタンを押すと dirty-change を出す）
  const dirtyPitcherStub = {
    emits: ['dirty-change', 'saved'],
    template: '<button data-testid="make-dirty" @click="$emit(\'dirty-change\', true)" />',
  }

  // Test Basis: subtask_1783t Operator 指摘 1（2026-11-01）
  it('離脱は 1 段だけで、状態は記録の有無にかかわらず info 固定（件数は区分別に出る）', async () => {
    const wrapper = await mountDay({
      absences: [
        { start_date: '2026-06-10', phase: 'pre_game' },
        { start_date: '2026-06-10', phase: 'in_game' },
      ],
    })
    expect(wrapper.vm.steps.map((step: { id: string }) => step.id)).toEqual([
      'members',
      'roster',
      'absences',
      'pitcherStatus',
      'setup',
      'fieldCost',
      'result',
      'pitchers',
    ])
    expect(state(wrapper, 'absences')).toBe('info')
    expect(body(wrapper, 'absences').text()).toContain('試合前 1 件・試合中 1 件')
    expect(wrapper.find('[data-testid="link-in-game-absences"]').exists()).toBe(false)
    const inGameOnly = await mountDay({
      absences: [{ start_date: '2026-06-10', phase: 'in_game' }],
    })
    expect(state(inGameOnly, 'absences')).toBe('info')
    expect(body(inGameOnly, 'absences').text()).toContain('試合前 0 件・試合中 1 件')
    const preGameOnly = await mountDay({
      absences: [{ start_date: '2026-06-10', phase: 'pre_game' }],
    })
    expect(state(preGameOnly, 'absences')).toBe('info')
    expect(body(preGameOnly, 'absences').text()).toContain('試合前 1 件・試合中 0 件')
    const absent = await mountDay({ absences: [] })
    expect(state(absent, 'absences')).toBe('info')
    expect(body(absent, 'absences').text()).toContain('試合前 0 件・試合中 0 件')
  })

  // subtask_1783v の生存変異 M10: 段の件数は「開始日がこの試合日」の行だけを数える。別の日が開始日の行は数えない
  it('離脱の件数は、開始日がこの試合日の行だけを区分別に数える（別の日が開始日の行は数えない）', async () => {
    const wrapper = await mountDay({
      absences: [
        { start_date: '2026-06-09', phase: 'pre_game' },
        { start_date: '2026-06-09', phase: 'in_game' },
        { start_date: '2026-06-11', phase: 'pre_game' },
        { start_date: '2026-06-10', phase: 'in_game' },
        { start_date: '2026-06-10T00:00:00.000Z', phase: 'in_game' },
      ],
    })
    expect(body(wrapper, 'absences').text()).toContain('試合前 0 件・試合中 2 件')
  })

  // Test Basis: subtask_1783t Operator 指摘 1（旧 URL のまとめ先）
  it('?tab=in-game-absences は統合した離脱段を開く', async () => {
    const wrapper = await mountDay({ query: { tab: 'in-game-absences' } })
    expect(wrapper.vm.activeStep).toBe('absences')
    expect(isShown(wrapper, 'absences')).toBe(true)
  })

  // Test Basis: subtask_1783t Operator 指摘 2（2026-11-01）
  it('PC 内容部は重複見出しを消しリンクを残し、スマホの段見出しは残す', async () => {
    const wrapper = await mountDay()
    if (kind === 'step') {
      await wrapper.find('[data-testid="step-absences"]').trigger('click')
      const panel = wrapper.find('[data-testid="panel-absences"]')
      expect(panel.find('h2').exists()).toBe(false)
      expect(panel.find('[data-testid="link-absences"]').exists()).toBe(true)
    } else {
      expect(
        wrapper.find('[data-testid="section-absences"] .game-day-section__title').text(),
      ).toContain('3負傷・出場停止')
    }
  })

  // Test Basis: subtask_1783t Operator 指摘 3（2026-11-01）
  it('全日付種類の変更ダイアログの選択肢と見出しに同じ色とアイコンを付ける', async () => {
    const expected: Record<string, [string, string]> = {
      game_day: ['date-game', 'mdi-baseball-diamond'],
      playoff_day: ['date-game', 'mdi-trophy'],
      interleague_game_day: ['date-interleague', 'mdi-swap-horizontal'],
      interleague_reserve_day: ['date-interleague', 'mdi-swap-horizontal'],
      reserve_day: ['date-reserve', 'mdi-calendar-clock'],
      travel_day: ['date-travel', 'mdi-bus'],
      no_game_day: ['state-neutral', 'mdi-minus-circle-outline'],
      postponed: ['date-rain', 'mdi-weather-pouring'],
      no_game: ['date-rain', 'mdi-weather-pouring'],
    }
    const wrapper = await mountDay()
    const items = wrapper.findComponent(DateTypeDialog).props('items') as Array<{
      value: string
      title: string
      color: string
      icon: string
    }>
    for (const [dateType, [color, icon]] of Object.entries(expected)) {
      wrapper.vm.currentDateType = dateType
      await flushPromises()
      const chip = wrapper.find('[data-testid="date-type-headline"]')
      expect(chip.classes()).toContain(`bg-${color}`)
      expect(chip.html()).toContain(icon)
      if (dateType === 'postponed' || dateType === 'no_game')
        expect(chip.classes()).toContain('text-decoration-line-through')
      // 種別 no_game は新たに選べない（ノーゲームは真偽値）。移行前の行を表示する見出しだけ残す
      expect(items.filter((item) => item.value === dateType)).toEqual(
        dateType === 'no_game' ? [] : [expect.objectContaining({ color, icon })],
      )
    }
  })

  // Test Basis: subtask_1783t Operator 指摘 4（2026-11-01）
  it('前後のボタン組は両方・片方の各場合に右端へ寄る', async () => {
    for (const schedules of [
      seasonResponse.season_schedules,
      seasonResponse.season_schedules.filter((s) => s.id >= 100),
      seasonResponse.season_schedules.filter((s) => s.id <= 100),
    ]) {
      const wrapper = await mountDay({ season: { ...seasonResponse, season_schedules: schedules } })
      expect(wrapper.find('[data-testid="game-day-nav"]').classes()).toContain('ms-auto')
      expect(wrapper.find('[data-testid="game-day-nav"]').classes()).toContain('justify-end')
    }
  })

  it('補助として、シーズンポータルの該当タブへのリンクも残す', async () => {
    const wrapper = await mountDay()
    // 過去分の修正は、この試合日の日付でシーズン画面を開く（?date=）
    expect(wrapper.vm.membersRoute).toEqual({
      name: 'SeasonPortal',
      params: { teamId: '1' },
      query: { tab: 'members', date: '2026-06-10' },
    })
    expect(wrapper.vm.rosterRoute.query).toEqual({ tab: 'roster', date: '2026-06-10' })
    expect(wrapper.vm.absencesRoute.query).toEqual({ tab: 'absences', date: '2026-06-10' })
    expect(wrapper.find('[data-testid="link-members"]').text()).toBe('シーズンポータルで開く')
    expect(wrapper.find('[data-testid="link-roster"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="link-absences"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="link-in-game-absences"]').exists()).toBe(false)
  })

  // ───────── 埋め込んだ画面（選手登録・契約変更 / 登録・昇降格 / 負傷・出場停止） ─────────
  describe('埋め込んだ画面', () => {
    const EMBEDS = [
      { slug: 'members', component: 'TeamMembers' },
      { slug: 'roster', component: 'SeasonRosterTab' },
      { slug: 'absences', component: 'SeasonAbsenceTab' },
    ] as const

    // 段・ステップを開く（スマホ幅 = 段の見出しを押す、PC 幅 = ステップを選ぶ）
    const openStep = async (wrapper: Wrapper, slug: string) => {
      await wrapper
        .find(
          kind === 'section'
            ? `[data-testid="section-${slug}"] .game-day-section__title`
            : `[data-testid="step-${slug}"]`,
        )
        .trigger('click')
      await flushPromises()
    }
    // 開いた段・選んだステップから離れる（スマホ幅 = 同じ段を閉じる、PC 幅 = 結果のステップへ移る）
    const leaveStep = async (wrapper: Wrapper, slug: string) => {
      await wrapper
        .find(
          kind === 'section'
            ? `[data-testid="section-${slug}"] .game-day-section__title`
            : '[data-testid="step-result"]',
        )
        .trigger('click')
      await flushPromises()
    }

    it.each(EMBEDS)(
      '$slug: 開くまで描画せず、開くと $component が試合日用操作色の props で描画される',
      async ({ slug, component }) => {
        const wrapper = await mountDay({ appearances: appearanceRows(1) })
        expect(embedLog.mounts).toEqual({})
        expect(body(wrapper, slug).find('[data-embed]').exists()).toBe(false)

        await openStep(wrapper, slug)

        const embedded = body(wrapper, slug).find('[data-embed]')
        expect(embedded.attributes('data-embed')).toBe(component)
        // 他の部品は描画されない
        expect(embedLog.mounts).toEqual({ [component]: 1 })
        // Test Basis: thbig-dugout-visual-refresh-design.md §7 段2。
        // 試合日だけ action を使う。離脱の既定区分は試合前（AMB-25）。
        // 開いた日の日付で読み書きし（asOfDate）、今の範囲の日なので readonly ではない
        expect(body(wrapper, slug).findComponent({ name: component }).props()).toEqual({
          teamId: 1,
          gameDayActions: true,
          asOfDate: '2026-06-10',
          readonly: false,
        })
        // props 以外の属性を足していない（scoped style の識別子は除く。data-* はこの差し替えが出すもの）
        expect(Object.keys(embedded.attributes()).filter((k) => !k.startsWith('data-v-'))).toEqual([
          'data-embed',
          'data-as-of',
          'data-readonly',
        ])
        expect(isShown(wrapper, slug)).toBe(true)
      },
    )

    it('離れて戻っても、チーム編成とロスターは作り直さない（入力中の値を保つ）', async () => {
      const wrapper = await mountDay({ appearances: appearanceRows(1) })
      for (const slug of ['members', 'roster']) {
        await openStep(wrapper, slug)
        await leaveStep(wrapper, slug)
        await openStep(wrapper, slug)
      }
      expect(embedLog.mounts).toEqual({ TeamMembers: 1, SeasonRosterTab: 1 })
      expect(embedLog.unmounts).toEqual({})
    })

    it('離脱者の画面は 1 か所で、開くたびに作り直して取り直す', async () => {
      const wrapper = await mountDay({ appearances: appearanceRows(1) })
      await openStep(wrapper, 'absences')
      expect(embedLog.mounts.SeasonAbsenceTab).toBe(1)
      await leaveStep(wrapper, 'absences')
      await openStep(wrapper, 'absences')
      expect(embedLog.mounts.SeasonAbsenceTab).toBe(2)
      await leaveStep(wrapper, 'absences')
      await openStep(wrapper, 'absences')
      expect(embedLog.mounts.SeasonAbsenceTab).toBe(3)
      expect(body(wrapper, 'absences').find('[data-embed]').exists()).toBe(true)
    })

    // subtask_1783v の生存変異 M13: 離脱の段を開くたびに、離脱の一覧を取り直して件数を更新する
    it('離脱の段を開くたびに、離脱の一覧を取り直す（開いて閉じてもう一度開くと、もう一度取る）', async () => {
      const absenceGets = () =>
        mockGet.mock.calls.filter(([url]) => url === '/player_absences').length
      const wrapper = await mountDay({ appearances: appearanceRows(1) })
      const afterLoad = absenceGets()
      expect(afterLoad).toBeGreaterThanOrEqual(1)

      await openStep(wrapper, 'absences')
      expect(absenceGets()).toBe(afterLoad + 1)
      await leaveStep(wrapper, 'absences')
      await openStep(wrapper, 'absences')
      expect(absenceGets()).toBe(afterLoad + 2)
      // 離脱以外の段を開いても取り直さない
      await openStep(wrapper, 'setup')
      expect(absenceGets()).toBe(afterLoad + 2)
    })

    // subtask_1783v の生存変異 M8: 離脱の保存・削除で部品が changed を出したら、段の件数（試合前 N 件・試合中 M 件）を取り直す
    it('離脱の部品が changed を出したら、離脱の一覧を取り直して段の件数を更新する', async () => {
      const wrapper = await mountDay({
        appearances: appearanceRows(1),
        absences: [{ start_date: '2026-06-10', phase: 'pre_game' }],
      })
      await openStep(wrapper, 'absences')
      expect(body(wrapper, 'absences').text()).toContain('試合前 1 件・試合中 0 件')
      const absenceGets = () =>
        mockGet.mock.calls.filter(([url]) => url === '/player_absences').length
      const before = absenceGets()
      mockGet.mockImplementation((url: string) =>
        url === '/player_absences'
          ? Promise.resolve({
              data: [
                { start_date: '2026-06-10', phase: 'pre_game' },
                { start_date: '2026-06-10', phase: 'in_game' },
              ],
            })
          : Promise.resolve({ data: [] }),
      )

      body(wrapper, 'absences').findComponent({ name: 'SeasonAbsenceTab' }).vm.$emit('changed')
      await flushPromises()

      expect(absenceGets()).toBe(before + 1)
      expect(body(wrapper, 'absences').text()).toContain('試合前 1 件・試合中 1 件')
    })

    it('離脱の区分の既定値は試合前のまま', async () => {
      const wrapper = await mountDay({ appearances: appearanceRows(1) })
      await openStep(wrapper, 'absences')
      expect(body(wrapper, 'absences').find('[data-embed]').attributes('data-default-phase')).toBe(
        undefined,
      )
    })
  })

  it('得点あり・登板なし → 赤い帯（登板記録を入力してください）と、登板記録が要確認', async () => {
    const wrapper = await mountDay({ appearances: [] })
    expect(wrapper.find('[data-testid="mismatch-banner"]').text()).toContain('登板記録がありません')
    expect(state(wrapper, 'pitchers')).toBe('warn')
    expect(state(wrapper, 'result')).toBe('done')
    // 赤い帯の行き先が閉じたまま・隠れたままにならない
    expect(isShown(wrapper, 'pitchers')).toBe(true)
  })

  it('登板あり・得点なし → 赤い帯（得点が保存されていません）と、結果・登板記録が要確認', async () => {
    const wrapper = await mountDay({
      game: { score: null, opponent_score: null },
      appearances: appearanceRows(2),
    })
    expect(wrapper.find('[data-testid="mismatch-banner"]').text()).toContain(
      '得点が保存されていません',
    )
    expect(state(wrapper, 'result')).toBe('warn')
    expect(state(wrapper, 'pitchers')).toBe('warn')
    expect(isShown(wrapper, 'result')).toBe(true)
  })

  it('ノーゲーム + 登板あり + 得点なし → 帯は出ず、結果・登板記録とも済', async () => {
    const wrapper = await mountDay({
      game: { score: null, opponent_score: null, no_game: true },
      appearances: appearanceRows(2),
    })
    expect(wrapper.find('[data-testid="mismatch-banner"]').exists()).toBe(false)
    expect(state(wrapper, 'result')).toBe('done')
    expect(state(wrapper, 'pitchers')).toBe('done')
  })

  it('ノーゲーム + 登板なし → 帯は出ず、登板記録は「未入力」（D-11: ノーゲームでも疲労は計算する）', async () => {
    const wrapper = await mountDay({
      game: { score: null, opponent_score: null, no_game: true },
      appearances: [],
    })
    expect(wrapper.find('[data-testid="mismatch-banner"]').exists()).toBe(false)
    expect(state(wrapper, 'pitchers')).toBe('todo')
  })

  it('得点あり・登板あり → 帯なし、結果・登板記録とも済、進み具合は 登板記録まで点灯', async () => {
    const wrapper = await mountDay({ appearances: appearanceRows(3) })
    expect(wrapper.find('[data-testid="mismatch-banner"]').exists()).toBe(false)
    expect(state(wrapper, 'result')).toBe('done')
    expect(state(wrapper, 'pitchers')).toBe('done')
    expect(body(wrapper, 'pitchers').text()).toContain('登板 3 人')
    // 予告先発・対戦設定は未設定だが、結果が保存済みなので「なし」（急かさない）
    expect(state(wrapper, 'setup')).toBe('none')
    // 進み具合は 3 つの札（済）だけで、「3 / 3 済」の補足文字は出さない（cmd_1812）
    const pills = wrapper.findAll('.game-day-progress__pill [data-state]')
    expect(pills.map((pill) => pill.attributes('data-state'))).toEqual(['none', 'done', 'done'])
    expect(wrapper.find('[data-testid="game-day-progress-text"]').exists()).toBe(false)
    expect(wrapper.find('[data-testid="game-day-progress"]').exists()).toBe(false)
    // 見出しの文字「進み具合」は出さない（cmd_1813）。読み上げ用の aria-label は残す
    const group = wrapper.find('.game-day-progress')
    expect(group.text()).not.toContain('進み具合')
    expect(group.attributes('role')).toBe('group')
    expect(group.attributes('aria-label')).toBe('進み具合')
    expect(group.findAll('.game-day-progress__pill')).toHaveLength(3)
    expect(wrapper.text()).not.toContain('進み具合')
  })

  it('両方なし・試合日が来ている → 結果・登板記録とも未入力（黄）', async () => {
    const wrapper = await mountDay({ game: { score: null, opponent_score: null } })
    expect(state(wrapper, 'result')).toBe('todo')
    expect(state(wrapper, 'pitchers')).toBe('todo')
    expect(state(wrapper, 'setup')).toBe('todo')
    expect(wrapper.find('[data-testid="mismatch-banner"]').exists()).toBe(false)
  })

  it('両方なし・試合日が来ていない → 黄にしない（試合日前）', async () => {
    const wrapper = await mountDay({
      game: { score: null, opponent_score: null, game_date: '2026-06-20' },
    })
    expect(state(wrapper, 'result')).toBe('upcoming')
    expect(state(wrapper, 'pitchers')).toBe('upcoming')
    expect(state(wrapper, 'setup')).toBe('upcoming')
  })

  it('シーズンの現在日が取れない時も、急かさない（試合日前扱い）', async () => {
    const wrapper = await mountDay({
      game: { score: null, opponent_score: null },
      season: new Error('500'),
    })
    expect(state(wrapper, 'result')).toBe('upcoming')
    expect(wrapper.vm.prevSchedule).toBeNull()
    expect(wrapper.vm.nextSchedule).toBeNull()
  })

  it('登板記録の件数が取れない時は、登板なしの赤を出さない（件数不明）', async () => {
    const wrapper = await mountDay({ appearances: new Error('500') })
    expect(wrapper.find('[data-testid="mismatch-banner"]').exists()).toBe(false)
    expect(state(wrapper, 'pitchers')).toBe('info')
  })

  it('予告先発と相手が保存済みなら予告先発・対戦設定は済', async () => {
    const wrapper = await mountDay({
      game: { announced_starter_id: 5, opponent_team_id: 2 },
      appearances: appearanceRows(1),
    })
    expect(state(wrapper, 'setup')).toBe('done')
  })

  it('得点を 0 - 0 で保存済みでも「得点あり」として扱う（0 を未入力にしない）', async () => {
    const wrapper = await mountDay({ game: { score: 0, opponent_score: 0 }, appearances: [] })
    expect(wrapper.find('[data-testid="mismatch-banner"]').text()).toContain('登板記録がありません')
  })

  it('得点を編集すると結果が編集中になり、保存すると保存済みの値で判定し直す', async () => {
    const wrapper = await mountDay({ appearances: appearanceRows(1) })
    expect(state(wrapper, 'result')).toBe('done')
    wrapper.vm.gameData.score = 9
    await flushPromises()
    expect(state(wrapper, 'result')).toBe('editing')
    expect(wrapper.vm.hasUnsavedChanges).toBe(true)

    mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
    await wrapper.vm.saveGame()
    await flushPromises()
    expect(state(wrapper, 'result')).toBe('done')
    expect(wrapper.vm.hasUnsavedChanges).toBe(false)
  })

  it('保存済みの得点を空欄に戻して保存前なら、判定は保存済み（得点あり）のまま・編集中が出る', async () => {
    const wrapper = await mountDay({ appearances: appearanceRows(1) })
    wrapper.vm.gameData.score = ''
    await flushPromises()
    expect(state(wrapper, 'result')).toBe('editing')
    expect(wrapper.find('[data-testid="mismatch-banner"]').exists()).toBe(false)
  })

  it('空文字の得点と null の得点は同じ「未入力」で、編集中にならない', async () => {
    const wrapper = await mountDay({ game: { score: null, opponent_score: null } })
    wrapper.vm.gameData.score = ''
    await flushPromises()
    expect(wrapper.vm.resultDirty).toBe(false)
  })

  it('登板記録が未保存の編集を知らせたら、編集中になり離脱ガードの対象になる', async () => {
    const wrapper = await mountDay({ appearances: appearanceRows(1) })
    wrapper.vm.pitcherDirty = true
    await flushPromises()
    expect(state(wrapper, 'pitchers')).toBe('editing')
    expect(wrapper.vm.hasUnsavedChanges).toBe(true)
  })

  it('登板記録を保存したら件数を取り直し、状態が済になる', async () => {
    const wrapper = await mountDay({ appearances: [] })
    expect(state(wrapper, 'pitchers')).toBe('warn')
    mockGet.mockImplementation((url: string) => {
      if (url === '/pitcher_appearances') return Promise.resolve({ data: appearanceRows(2) })
      return Promise.reject(new Error(`Unexpected GET ${url}`))
    })
    await wrapper.vm.fetchAppearanceCount()
    await flushPromises()
    expect(state(wrapper, 'pitchers')).toBe('done')
    expect(wrapper.find('[data-testid="mismatch-banner"]').exists()).toBe(false)
  })

  it('要確認の帯のボタンで、該当の段・ステップへ移る（別のステップを開いていても）', async () => {
    // 登板あり・得点なし → 行き先は結果
    const wrapper = await mountDay({
      game: { score: null, opponent_score: null },
      appearances: appearanceRows(1),
    })
    if (kind === 'step') {
      await wrapper.find('[data-testid="step-pitchers"]').trigger('click')
      expect(body(wrapper, 'result').isVisible()).toBe(false)
    } else {
      wrapper.vm.openSections.result = false
      await flushPromises()
    }
    await wrapper.find('[data-testid="mismatch-banner"] button').trigger('click')
    await flushPromises()
    expect(isShown(wrapper, 'result')).toBe(true)
  })

  // ───────── 実日付・開始時刻・開催球場（cmd_1783 subtask_1783j 要望 1） ─────────
  describe('実日付・開始時刻・開催球場', () => {
    const field = (wrapper: Wrapper, id: string) => wrapper.findComponent(`[data-testid="${id}"]`)
    const pick = async (wrapper: Wrapper, id: string, value: string | null) => {
      field(wrapper, id).vm.$emit('update:modelValue', value)
      await flushPromises()
    }

    it('3 欄が出る。ゲーム内の球場は「球場」、リアルの開催は「チャンネル」で、名前がぶつからない', async () => {
      const wrapper = await mountDay()
      const setup = body(wrapper, 'setup')
      expect(setup.find('[data-testid="real-date"] input').attributes('type')).toBe('date')
      expect(setup.text()).toContain('試合日（リアルの日付）')
      expect(setup.text()).toContain('開始時刻（目安）')
      // ラベルは完全一致で見る（「TLB球場」などの選択肢の表示名とは別）
      const labels = setup.findAll('.v-input').map((e) => e.find('.v-field-label').text())
      expect(labels.filter((l) => l === '球場')).toHaveLength(1)
      expect(labels.filter((l) => l === 'チャンネル')).toHaveLength(1)
      expect(labels).not.toContain('球場（ゲーム内）')
      expect(labels).not.toContain('開催球場')
    })

    // 要望（Operator 2026-10-31）: 1 行目は従来の欄だけ、その下の別の行に今回足した 3 欄
    it('欄の並び: 1 行目は 予告先発 / 対戦相手 / H/A / 球場 / DH制、2 行目は 試合日 / 開始時刻 / チャンネル', async () => {
      const wrapper = await mountDay()
      const rowLabels = (testid: string) =>
        body(wrapper, 'setup')
          .findAll(`[data-testid="${testid}"] > .v-col`)
          // TeamMemberSelect / TeamSelect はスタブなので、ラベルは属性から読む
          .map((c) =>
            c.find('.v-field-label').exists()
              ? c.find('.v-field-label').text()
              : (c.element.firstElementChild?.getAttribute('label') ?? ''),
          )

      const setup = body(wrapper, 'setup')
      const rows = setup.findAll('.v-row')
      expect(rows).toHaveLength(2)
      expect(rows[0].attributes('data-testid')).toBe('setup-row-main')
      expect(rows[1].attributes('data-testid')).toBe('setup-row-real')

      expect(rowLabels('setup-row-main')).toEqual([
        '予告先発',
        '対戦相手',
        'ホーム/ビジター',
        '球場',
        expect.stringContaining('DH'),
      ])
      expect(rowLabels('setup-row-real')).toEqual([
        '試合日（リアルの日付）',
        '開始時刻（目安）',
        'チャンネル',
      ])
      // 各欄が属する行（取り違えを防ぐため testid でも確かめる）
      expect(rows[0].find('[data-testid="stadium"]').exists()).toBe(true)
      for (const id of ['real-date', 'real-start-time', 'venue']) {
        expect(rows[1].find(`[data-testid="${id}"]`).exists()).toBe(true)
        expect(rows[0].find(`[data-testid="${id}"]`).exists()).toBe(false)
      }
    })

    it('開始時刻の選択肢は 00:00〜23:30 の 30 分刻み 48 個、開催球場は 6 択（表示名つき）', async () => {
      const wrapper = await mountDay()
      const times = field(wrapper, 'real-start-time').props('items') as string[]
      expect(times).toHaveLength(48)
      expect(times[0]).toBe('00:00')
      expect(times[1]).toBe('00:30')
      expect(times[47]).toBe('23:30')
      expect(times.every((v) => /^([01]\d|2[0-3]):(00|30)$/.test(v))).toBe(true)

      const venues = field(wrapper, 'venue').props('items') as Array<{
        name: string
        value: string
      }>
      expect(venues).toEqual([
        { name: 'チャンネル1', value: 'ch1' },
        { name: 'チャンネル2', value: 'ch2' },
        { name: 'チャンネル3', value: 'ch3' },
        { name: 'チャンネル4', value: 'ch4' },
        { name: 'チャンネル5', value: 'ch5' },
        { name: 'TLB球場', value: 'tlb' },
      ])
    })

    it('保存済みの値が欄に出る。サーバが 3 列を返さない（旧サーバ）時も落ちず、未保存にならない', async () => {
      const wrapper = await mountDay({
        game: { real_date: '2026-11-03', real_start_time: '21:30', venue: 'tlb' },
      })
      expect(
        (wrapper.find('[data-testid="real-date"] input').element as HTMLInputElement).value,
      ).toBe('2026-11-03')
      expect(field(wrapper, 'real-start-time').props('modelValue')).toBe('21:30')
      expect(field(wrapper, 'venue').props('modelValue')).toBe('tlb')
      expect(wrapper.vm.hasUnsavedChanges).toBe(false)

      const old = await mountDay()
      expect(old.vm.hasUnsavedChanges).toBe(false)
    })

    it.each([
      [
        '実日付',
        async (w: Wrapper) => w.find('[data-testid="real-date"] input').setValue('2026-11-03'),
      ],
      ['開始時刻', async (w: Wrapper) => pick(w, 'real-start-time', '21:30')],
      ['チャンネル', async (w: Wrapper) => pick(w, 'venue', 'ch3')],
    ])('%sを選ぶと未保存（dirty）になり、保存で解除される', async (_name, act) => {
      const wrapper = await mountDay()
      expect(wrapper.vm.hasUnsavedChanges).toBe(false)
      await act(wrapper)
      expect(wrapper.vm.hasUnsavedChanges).toBe(true)
      expect(wrapper.vm.setupDirty).toBe(true)
      expect(state(wrapper, 'setup')).toBe('editing')

      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await wrapper.find('[data-testid="save-setup"]').trigger('click')
      await flushPromises()
      expect(wrapper.vm.hasUnsavedChanges).toBe(false)
      expect(wrapper.vm.setupDirty).toBe(false)
    })

    it('保存の PUT の body に 3 列が入り、ゲーム内の球場（stadium_code）も送られる', async () => {
      const wrapper = await mountDay()
      await wrapper.find('[data-testid="real-date"] input').setValue('2026-11-03')
      await pick(wrapper, 'real-start-time', '00:00')
      await pick(wrapper, 'venue', 'tlb')
      await pick(wrapper, 'stadium', 'koshien')

      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await wrapper.find('[data-testid="save-setup"]').trigger('click')
      await flushPromises()

      expect(mockPut).toHaveBeenCalledTimes(1)
      expect(mockPut.mock.calls[0][0]).toBe('/game/100')
      expect(mockPut.mock.calls[0][1]).toMatchObject({
        stadium_code: 'koshien',
        local_stadium_name: null,
        real_date: '2026-11-03',
        real_start_time: '00:00',
        venue: 'tlb',
      })
    })

    it('ゲーム内の球場だけを変えて保存しても、3 列は変わらず送られる（互いに独立）', async () => {
      const wrapper = await mountDay({
        game: { real_date: '2026-11-03', real_start_time: '21:30', venue: 'ch2' },
      })
      await pick(wrapper, 'stadium', 'tokyo_dome')
      expect(wrapper.vm.hasUnsavedChanges).toBe(true)

      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await wrapper.vm.saveGame()
      expect(mockPut.mock.calls[0][1]).toMatchObject({
        stadium_code: 'tokyo_dome',
        real_date: '2026-11-03',
        real_start_time: '21:30',
        venue: 'ch2',
      })
    })

    describe('球場の選択（stadium_code・地方球場名）', () => {
      const localNameField = (wrapper: Wrapper) =>
        wrapper.find('[data-testid="local-stadium-name"]')

      it('選択肢はサーバの stadium_choices の名前と並び順のまま', async () => {
        const wrapper = await mountDay()
        const items = field(wrapper, 'stadium').props('items') as Array<{
          code: string
          name: string
        }>
        expect(items.map((i) => i.name)).toEqual([
          '東京ドーム',
          '阪神甲子園球場',
          'ほっともっとフィールド神戸',
          '幻想郷スタジアム',
          '地方球場',
        ])
        expect(field(wrapper, 'stadium').props('itemValue')).toBe('code')
        expect(field(wrapper, 'stadium').props('itemTitle')).toBe('name')
      })

      it('選択肢が無い応答（古いサーバ）でも画面は落ちない', async () => {
        const wrapper = await mountDay({ game: { stadium_choices: undefined } })
        expect(field(wrapper, 'stadium').props('items')).toEqual([])
      })

      it('地方球場を選んだ時だけ「地方球場名」の欄が出る', async () => {
        const wrapper = await mountDay()
        expect(localNameField(wrapper).exists()).toBe(false)
        await pick(wrapper, 'stadium', 'koshien')
        expect(localNameField(wrapper).exists()).toBe(false)
        await pick(wrapper, 'stadium', 'local')
        expect(localNameField(wrapper).exists()).toBe(true)
        expect(body(wrapper, 'setup').text()).toContain('地方球場名')
      })

      it('地方球場名を入れて保存すると、コードと名前が送られる', async () => {
        const wrapper = await mountDay()
        await pick(wrapper, 'stadium', 'local')
        await localNameField(wrapper).find('input').setValue('牛久')
        expect(wrapper.vm.hasUnsavedChanges).toBe(true)

        mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
        await wrapper.vm.saveGame()
        expect(mockPut.mock.calls[0][1]).toMatchObject({
          stadium_code: 'local',
          local_stadium_name: '牛久',
        })
        expect(wrapper.vm.hasUnsavedChanges).toBe(false)
      })

      it('他の球場に替えると地方球場名が消え、null で送られる。空にしても同じ', async () => {
        const wrapper = await mountDay({
          game: { stadium_code: 'local', local_stadium_name: '牛久' },
        })
        expect(localNameField(wrapper).exists()).toBe(true)
        await pick(wrapper, 'stadium', 'koshien')
        expect(wrapper.vm.gameData.local_stadium_name).toBeNull()
        expect(localNameField(wrapper).exists()).toBe(false)

        mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
        await wrapper.vm.saveGame()
        expect(mockPut.mock.calls[0][1]).toMatchObject({
          stadium_code: 'koshien',
          local_stadium_name: null,
        })

        await pick(wrapper, 'stadium', 'local')
        await localNameField(wrapper).find('input').setValue('小牧')
        await pick(wrapper, 'stadium', null)
        expect(wrapper.vm.gameData).toMatchObject({ stadium_code: null, local_stadium_name: null })
      })

      it('読み込み直後は未保存でない。選び直して元に戻すと未保存でなくなる。名前だけの変更も未保存', async () => {
        const wrapper = await mountDay({
          game: { stadium_code: 'local', local_stadium_name: '牛久' },
        })
        expect(wrapper.vm.hasUnsavedChanges).toBe(false)
        await localNameField(wrapper).find('input').setValue('小牧')
        expect(wrapper.vm.hasUnsavedChanges).toBe(true)
        await localNameField(wrapper).find('input').setValue('牛久')
        expect(wrapper.vm.hasUnsavedChanges).toBe(false)
        await pick(wrapper, 'stadium', 'koshien')
        expect(wrapper.vm.hasUnsavedChanges).toBe(true)
      })

      it('stadium_code が空で元の自由記述がある行は、元の文字列を placeholder に出す。選べば出さない', async () => {
        const wrapper = await mountDay({ game: { stadium: '北海道' } })
        expect(field(wrapper, 'stadium').props('placeholder')).toBe('北海道')
        expect(field(wrapper, 'stadium').props('persistentPlaceholder')).toBe(true)
        expect(wrapper.vm.hasUnsavedChanges).toBe(false)
        await pick(wrapper, 'stadium', 'koshien')
        expect(field(wrapper, 'stadium').props('placeholder')).toBeUndefined()
      })

      it('元の自由記述 stadium は画面から書き換えない（選んでも stadium は元のまま）', async () => {
        const wrapper = await mountDay({ game: { stadium: '北海道' } })
        await pick(wrapper, 'stadium', 'tokyo_dome')
        expect(wrapper.vm.gameData.stadium).toBe('北海道')
      })
    })

    it('選び直して元の値に戻すと未保存でなくなる。選択を外す（null）と未保存になり、null で送る', async () => {
      const wrapper = await mountDay({ game: { venue: 'ch1' } })
      await pick(wrapper, 'venue', 'ch2')
      expect(wrapper.vm.hasUnsavedChanges).toBe(true)
      await pick(wrapper, 'venue', 'ch1')
      expect(wrapper.vm.hasUnsavedChanges).toBe(false)

      await pick(wrapper, 'venue', null)
      expect(wrapper.vm.hasUnsavedChanges).toBe(true)
      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await wrapper.vm.saveGame()
      expect(mockPut.mock.calls[0][1]).toMatchObject({ venue: null })
      expect(wrapper.vm.hasUnsavedChanges).toBe(false)
    })

    it('実日付を消す（空欄）と、未保存になる。null と空欄は同じ扱い（読み込み直後は未保存でない）', async () => {
      const wrapper = await mountDay({ game: { real_date: '2026-11-03' } })
      await wrapper.find('[data-testid="real-date"] input').setValue('')
      expect(wrapper.vm.hasUnsavedChanges).toBe(true)

      const empty = await mountDay({ game: { real_date: '' } })
      expect(empty.vm.hasUnsavedChanges).toBe(false)
    })

    it('未入力の黄色（段の状態）の判定に、3 項目は含めない（任意項目）', async () => {
      const unset = await mountDay()
      const filled = await mountDay({
        game: { real_date: '2026-11-03', real_start_time: '21:30', venue: 'ch1' },
      })
      expect(state(filled, 'setup')).toBe(state(unset, 'setup'))
      expect(state(filled, 'result')).toBe(state(unset, 'result'))
      expect(state(filled, 'pitchers')).toBe(state(unset, 'pitchers'))
    })
  })

  // ───────── 試合ログ（cmd_1783 subtask_1783j 要望 2） ─────────
  describe('試合ログ', () => {
    const textarea = (wrapper: Wrapper) =>
      wrapper.find('[data-testid="game-log-textarea"] textarea')
    const counter = (wrapper: Wrapper) => wrapper.find('[data-testid="game-log-counter"]').text()
    const dialogButton = (label: string) =>
      Array.from(document.body.querySelectorAll('button')).find(
        (b) => b.textContent?.trim() === label,
      )

    // ブラウザのファイル選択を再現する（files を差し込んで change を起こす）
    const chooseFile = async (wrapper: Wrapper, file: File) => {
      const input = wrapper.find('[data-testid="game-log-file-input"]')
      Object.defineProperty(input.element, 'files', { configurable: true, value: [file] })
      await input.trigger('change')
      await flushPromises()
    }
    const sjis = new Uint8Array([142, 142, 141, 135, 138, 74, 142, 110]) // 試合開始
    const jis = new Uint8Array([27, 36, 66, 59, 110, 57, 103, 51, 43, 59, 79, 27, 40, 66]) // 試合開始

    it('結果の段に、等幅フォントの試合ログ欄（10 行・自動で伸びない）と読み込みボタンがある', async () => {
      const wrapper = await mountDay()
      const result = body(wrapper, 'result')
      expect(result.find('[data-testid="game-log"]').exists()).toBe(true)
      expect(result.text()).toContain('試合ログ')
      expect(result.text()).toContain('ファイルから読み込む')
      const area = wrapper.findComponent('[data-testid="game-log-textarea"]')
      expect(Number(area.props('rows'))).toBe(10)
      expect(area.props('autoGrow')).toBe(false)
      expect(area.classes()).toContain('game-log-textarea')
      expect(wrapper.find('[data-testid="game-log-file-input"]').attributes('accept')).toContain(
        '.log',
      )
      expect(wrapper.find('[data-testid="game-log-file-input"]').attributes('accept')).toContain(
        '.txt',
      )
    })

    it('保存済みのログが欄に出る。読み込み直後は未保存でない', async () => {
      const wrapper = await mountDay({ game: { game_log: '[21:30] 開始\n' } })
      expect((textarea(wrapper).element as HTMLTextAreaElement).value).toBe('[21:30] 開始\n')
      expect(wrapper.vm.hasUnsavedChanges).toBe(false)
    })

    it('入力すると未保存（結果の段が編集中）になり、保存で PUT の body に入って解除される', async () => {
      const wrapper = await mountDay()
      await textarea(wrapper).setValue('[21:30] 試合開始\r\n[21:31] プレイボール')
      expect(wrapper.vm.resultDirty).toBe(true)
      expect(wrapper.vm.hasUnsavedChanges).toBe(true)
      expect(state(wrapper, 'result')).toBe('editing')

      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await wrapper.find('[data-testid="save-result"]').trigger('click')
      await flushPromises()

      expect(mockPut.mock.calls[0][1]).toMatchObject({
        game_log: '[21:30] 試合開始\r\n[21:31] プレイボール',
      })
      expect(wrapper.vm.hasUnsavedChanges).toBe(false)
      expect(wrapper.vm.resultDirty).toBe(false)
    })

    it('ログだけの変更は、予告先発・対戦設定の段を未保存にしない', async () => {
      const wrapper = await mountDay()
      await textarea(wrapper).setValue('abc')
      expect(wrapper.vm.setupDirty).toBe(false)
    })

    it('全部消すと null で送る。null と空欄は同じ扱い', async () => {
      const wrapper = await mountDay({ game: { game_log: 'abc' } })
      await textarea(wrapper).setValue('')
      expect(wrapper.vm.hasUnsavedChanges).toBe(true)
      expect(wrapper.vm.gameData.game_log).toBeNull()
      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await wrapper.vm.saveGame()
      expect(mockPut.mock.calls[0][1]).toMatchObject({ game_log: null })
      expect(wrapper.vm.hasUnsavedChanges).toBe(false)

      const empty = await mountDay({ game: { game_log: '' } })
      expect(empty.vm.hasUnsavedChanges).toBe(false)
    })

    it('未入力の黄色（段の状態）の判定に、ログは含めない（任意項目）', async () => {
      const without = await mountDay()
      const withLog = await mountDay({ game: { game_log: 'abc' } })
      expect(state(withLog, 'result')).toBe(state(without, 'result'))
      expect(state(withLog, 'setup')).toBe(state(without, 'setup'))
    })

    // 運営が試合の正しさを検証する原文なので、画面も加工しない（前後の空白・空行・タブ・全角を保つ）
    it('入力した内容を加工せず保存する（前後の空白・空行・タブ・全角・空白だけ）', async () => {
      const raw = '  \n\n[21:30]\t＜芳乃＞　ホームラン！\n\n  '
      const wrapper = await mountDay()
      await textarea(wrapper).setValue(raw)
      expect(wrapper.vm.gameData.game_log).toBe(raw)
      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await wrapper.vm.saveGame()
      expect(mockPut.mock.calls[0][1].game_log).toBe(raw)

      const blank = await mountDay()
      await textarea(blank).setValue('   \n\t ')
      expect(blank.vm.gameData.game_log).toBe('   \n\t ')
      expect(blank.vm.hasUnsavedChanges).toBe(true)
    })

    it('保存済みのログは加工せず欄に出す', async () => {
      const raw = '\n  [21:30]\t＜芳乃＞\r\n\n'
      const wrapper = await mountDay({ game: { game_log: raw } })
      expect(wrapper.vm.gameData.game_log).toBe(raw)
      expect(wrapper.vm.hasUnsavedChanges).toBe(false)
    })

    it('ファイルの内容も加工せず欄に入れる（前後の空白・空行・CRLF のまま）', async () => {
      const raw = '\n\n  [21:30]\t＜芳乃＞ 試合開始\r\n\r\n  '
      const wrapper = await mountDay()
      await chooseFile(wrapper, new File([raw], 'game.log'))
      expect(wrapper.vm.gameData.game_log).toBe(raw)
    })

    describe('文字数・バイト数と上限（1_048_576 バイト）', () => {
      it('文字数とバイト数の目安を出す（日本語は 1 文字 3 バイト）', async () => {
        const wrapper = await mountDay()
        expect(counter(wrapper)).toContain('0 文字 / 0 バイト')
        expect(counter(wrapper)).toContain('1,048,576')
        await textarea(wrapper).setValue('試合a')
        expect(counter(wrapper)).toContain('3 文字 / 7 バイト')
      })

      it('ちょうど 1_048_576 バイトはエラーにならず、保存できる', async () => {
        const wrapper = await mountDay()
        await textarea(wrapper).setValue('a'.repeat(1_048_576))
        expect(wrapper.vm.gameLogTooLarge).toBe(false)
        expect(wrapper.find('[data-testid="game-log-counter"]').classes()).not.toContain(
          'text-error',
        )
        mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
        await wrapper.vm.saveGame()
        expect(mockPut).toHaveBeenCalledTimes(1)
      })

      it('1_048_577 バイトはエラー表示になり、保存前に止める（PUT しない・未保存のまま）', async () => {
        const wrapper = await mountDay()
        await textarea(wrapper).setValue('a'.repeat(1_048_577))
        expect(wrapper.vm.gameLogTooLarge).toBe(true)
        expect(wrapper.find('[data-testid="game-log-counter"]').classes()).toContain('text-error')
        expect(body(wrapper, 'result').text()).toContain('上限（1,048,576 バイト）を超えています')

        await wrapper.find('[data-testid="save-result"]').trigger('click')
        await flushPromises()
        expect(mockPut).not.toHaveBeenCalled()
        expect(wrapper.vm.snackbarColor).toBe('error')
        expect(wrapper.vm.snackbarText).toContain('上限')
        expect(wrapper.vm.hasUnsavedChanges).toBe(true)
        // 設定の段の保存ボタンも同じ（ほかの項目の保存で、ログの超過が黙って通らない）
        await wrapper.find('[data-testid="save-setup"]').trigger('click')
        await flushPromises()
        expect(mockPut).not.toHaveBeenCalled()
      })

      it('文字数ではなくバイト数で数える（349_525 文字 = 1_048_575 バイトは通り、349_526 文字は超過）', async () => {
        const wrapper = await mountDay()
        await textarea(wrapper).setValue('あ'.repeat(349_525))
        expect(wrapper.vm.gameLogTooLarge).toBe(false)
        await textarea(wrapper).setValue('あ'.repeat(349_526))
        expect(wrapper.vm.gameLogTooLarge).toBe(true)
      })

      it('短くすればエラーが消え、保存できる', async () => {
        const wrapper = await mountDay()
        await textarea(wrapper).setValue('a'.repeat(1_048_577))
        await textarea(wrapper).setValue('a'.repeat(10))
        expect(wrapper.vm.gameLogTooLarge).toBe(false)
        mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
        await wrapper.vm.saveGame()
        expect(mockPut).toHaveBeenCalledTimes(1)
      })
    })

    describe('ファイルから読み込む', () => {
      it('ボタンはファイル選択を開く', async () => {
        const wrapper = await mountDay()
        const click = vi
          .spyOn(
            wrapper.find('[data-testid="game-log-file-input"]').element as HTMLInputElement,
            'click',
          )
          .mockImplementation(() => {})
        await wrapper.find('[data-testid="game-log-load"]').trigger('click')
        expect(click).toHaveBeenCalledTimes(1)
      })

      it('UTF-8 のファイルを読み、欄に入れる（未保存になる）。確認は出さない（欄が空のため）', async () => {
        const wrapper = await mountDay()
        await chooseFile(wrapper, new File(['[21:30] 試合開始\n'], 'game.log'))
        expect(wrapper.vm.gameData.game_log).toBe('[21:30] 試合開始\n')
        expect((textarea(wrapper).element as HTMLTextAreaElement).value).toBe('[21:30] 試合開始\n')
        expect(wrapper.vm.hasUnsavedChanges).toBe(true)
        expect(document.body.textContent).not.toContain('試合ログを置き換えますか')
      })

      it('Shift_JIS のファイルを読める', async () => {
        const wrapper = await mountDay()
        await chooseFile(wrapper, new File([sjis], 'game.txt'))
        expect(wrapper.vm.gameData.game_log).toBe('試合開始')
      })

      it('ISO-2022-JP のファイルを読める', async () => {
        const wrapper = await mountDay()
        await chooseFile(wrapper, new File([jis], 'game.txt'))
        expect(wrapper.vm.gameData.game_log).toBe('試合開始')
      })

      it('読み込んだログを保存すると PUT の body に入る', async () => {
        const wrapper = await mountDay()
        await chooseFile(wrapper, new File([sjis], 'game.txt'))
        mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
        await wrapper.vm.saveGame()
        expect(mockPut.mock.calls[0][1]).toMatchObject({ game_log: '試合開始' })
        expect(wrapper.vm.hasUnsavedChanges).toBe(false)
      })

      it('既に内容がある時は確認を出す。キャンセルなら置き換えない', async () => {
        const wrapper = await mountDay({ game: { game_log: '元のログ' } })
        await chooseFile(wrapper, new File(['新しいログ'], 'game.log'))
        expect(document.body.textContent).toContain('試合ログを置き換えますか')
        // 確認の間は、まだ置き換わっていない
        expect(wrapper.vm.gameData.game_log).toBe('元のログ')

        dialogButton('キャンセル')!.click()
        await flushPromises()
        expect(wrapper.vm.gameData.game_log).toBe('元のログ')
        expect(wrapper.vm.hasUnsavedChanges).toBe(false)
      })

      it('確認で OK なら、追記ではなく置き換える', async () => {
        const wrapper = await mountDay({ game: { game_log: '元のログ' } })
        await chooseFile(wrapper, new File(['新しいログ'], 'game.log'))
        dialogButton('OK')!.click()
        await flushPromises()
        expect(wrapper.vm.gameData.game_log).toBe('新しいログ')
        expect(wrapper.vm.hasUnsavedChanges).toBe(true)
      })

      it('文字コードを判別できないファイルはエラー表示にして、欄を変えない', async () => {
        const wrapper = await mountDay({ game: { game_log: '元のログ' } })
        await chooseFile(wrapper, new File([new Uint8Array([0x81, 0x20, 0xff])], 'bad.log'))
        expect(wrapper.vm.snackbarColor).toBe('error')
        expect(wrapper.vm.snackbarText).toContain('文字コード')
        expect(wrapper.vm.gameData.game_log).toBe('元のログ')
        expect(document.body.textContent).not.toContain('試合ログを置き換えますか')
      })

      it('大きすぎるファイル（8MB 超）は読まずにエラー表示にする', async () => {
        const wrapper = await mountDay()
        const big = new File(['a'], 'big.log')
        Object.defineProperty(big, 'size', { value: 8 * 1024 * 1024 + 1 })
        await chooseFile(wrapper, big)
        expect(wrapper.vm.snackbarColor).toBe('error')
        expect(wrapper.vm.snackbarText).toContain('大きすぎる')
        expect(wrapper.vm.gameData.game_log ?? null).toBeNull()
      })

      it('1MB を超えるファイルは欄に入るが、超過のエラー表示になり保存できない', async () => {
        const wrapper = await mountDay()
        await chooseFile(wrapper, new File(['a'.repeat(1_048_577)], 'large.log'))
        expect(wrapper.vm.gameLogTooLarge).toBe(true)
        await wrapper.vm.saveGame()
        expect(mockPut).not.toHaveBeenCalled()
      })

      it('ファイルを選ばずに閉じた（files が空）時は何もしない', async () => {
        const wrapper = await mountDay({ game: { game_log: '元のログ' } })
        const input = wrapper.find('[data-testid="game-log-file-input"]')
        Object.defineProperty(input.element, 'files', { configurable: true, value: [] })
        await input.trigger('change')
        await flushPromises()
        expect(wrapper.vm.gameData.game_log).toBe('元のログ')
        expect(document.body.textContent).not.toContain('試合ログを置き換えますか')
      })

      it('読み込みに失敗したら（読み取りエラー）エラー表示にして、欄を変えない', async () => {
        const wrapper = await mountDay({ game: { game_log: '元のログ' } })
        const broken = new File(['x'], 'broken.log')
        Object.defineProperty(broken, 'arrayBuffer', {
          value: () => Promise.reject(new Error('NotReadableError')),
        })
        await chooseFile(wrapper, broken)
        expect(wrapper.vm.snackbarColor).toBe('error')
        expect(wrapper.vm.snackbarText).toContain('読み込みに失敗')
        expect(wrapper.vm.gameData.game_log).toBe('元のログ')
      })
    })
  })

  describe('離脱ガード', () => {
    const clickDialogButton = async (label: string) => {
      const button = Array.from(document.body.querySelectorAll('button')).find(
        (b) => b.textContent?.trim() === label,
      )
      expect(button).toBeTruthy()
      button!.click()
      await flushPromises()
    }

    it('未保存の入力が無ければ、確認なしで離れられる', async () => {
      await mountDay()
      expect(routeGuards.leave).not.toBeNull()
      expect(await routeGuards.leave!()).toBe(true)
    })

    it('未保存の入力があれば確認を出し、キャンセルなら離れない', async () => {
      const wrapper = await mountDay()
      wrapper.vm.gameData.score = 9
      await flushPromises()
      const result = routeGuards.leave!()
      await flushPromises()
      expect(document.body.textContent).toContain('未保存の変更があります')
      await clickDialogButton('キャンセル')
      expect(await result).toBe(false)
    })

    it('未保存の入力があっても、OK なら離れる', async () => {
      const wrapper = await mountDay()
      wrapper.vm.gameData.score = 9
      await flushPromises()
      const result = routeGuards.leave!()
      await flushPromises()
      await clickDialogButton('OK')
      expect(await result).toBe(true)
    })

    it('前後の試合日へ移る（params だけが変わる）時にも同じガードが効く', async () => {
      const wrapper = await mountDay()
      wrapper.vm.gameData.score = 9
      await flushPromises()
      expect(routeGuards.update).not.toBeNull()
      const result = routeGuards.update!()
      await flushPromises()
      await clickDialogButton('キャンセル')
      expect(await result).toBe(false)
    })

    it('保存した後は確認を出さない', async () => {
      const wrapper = await mountDay()
      wrapper.vm.gameData.score = 9
      await flushPromises()
      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await wrapper.vm.saveGame()
      expect(await routeGuards.leave!()).toBe(true)
    })

    it('タブを閉じる・再読み込みも、未保存の入力がある時だけ止める', async () => {
      // 他のテストが残した画面の listener と混ざらないよう、この画面が登録した listener を直接呼ぶ
      const addSpy = vi.spyOn(window, 'addEventListener')
      const wrapper = await mountDay()
      const call = addSpy.mock.calls.find(([type]) => type === 'beforeunload')
      expect(call).toBeTruthy()
      const handler = call![1] as (e: BeforeUnloadEvent) => void

      const clean = { preventDefault: vi.fn(), returnValue: 'x' } as unknown as BeforeUnloadEvent
      handler(clean)
      expect(clean.preventDefault).not.toHaveBeenCalled()

      wrapper.vm.gameData.score = 9
      await flushPromises()
      const dirty = { preventDefault: vi.fn(), returnValue: 'x' } as unknown as BeforeUnloadEvent
      handler(dirty)
      expect(dirty.preventDefault).toHaveBeenCalled()
      addSpy.mockRestore()
    })

    it('画面を離れる（アンマウント）時に、beforeunload の受け手を外す（他のページでタブを閉じる時に確認が出ないように）', async () => {
      const addSpy = vi.spyOn(window, 'addEventListener')
      const removeSpy = vi.spyOn(window, 'removeEventListener')
      const wrapper = await mountDay()
      const added = addSpy.mock.calls.find(([type]) => type === 'beforeunload')
      expect(added).toBeTruthy()
      // 取り付けた listener と同じ関数が、アンマウントの時に外される
      expect(removeSpy.mock.calls.some(([type]) => type === 'beforeunload')).toBe(false)

      // afterEach で二重に外さないよう、ここで外した分は管理対象から除く
      mounted.splice(mounted.indexOf(wrapper), 1)
      wrapper.unmount()

      const removed = removeSpy.mock.calls.filter(([type]) => type === 'beforeunload')
      expect(removed).toHaveLength(1)
      expect(removed[0][1]).toBe(added![1])
      addSpy.mockRestore()
      removeSpy.mockRestore()
    })
  })

  describe('前後の日程', () => {
    it('試合日と移動日を日付順にたどる（99 ← 100 → 101）', async () => {
      const wrapper = await mountDay({ appearances: appearanceRows(1) })
      expect(wrapper.vm.prevSchedule.id).toBe(99)
      expect(wrapper.vm.nextSchedule.id).toBe(101)
      await wrapper.find('[data-testid="next-game-day"]').trigger('click')
      await flushPromises()
      expect(mockPush).toHaveBeenCalledWith({
        name: 'GameResult',
        params: { teamId: '1', scheduleId: '101' },
      })
    })

    it('最初・最後の日程では、該当側のボタンを表示しない', async () => {
      const wrapper = await mountDay({
        season: {
          current_date: '2026-06-10',
          season_schedules: [{ id: 100, date: '2026-06-10', date_type: 'game_day' }],
        },
      })
      expect(wrapper.find('[data-testid="prev-game-day"]').exists()).toBe(false)
      expect(wrapper.find('[data-testid="next-game-day"]').exists()).toBe(false)
    })

    it('要確認が残ったまま次の試合日へ移る時は、同じ理由を出して確認し、キャンセルなら移らない', async () => {
      const wrapper = await mountDay({ appearances: [] })
      await wrapper.find('[data-testid="next-game-day"]').trigger('click')
      await flushPromises()
      expect(document.body.textContent).toContain('要確認が残っています')
      expect(document.body.textContent).toContain('登板記録がありません')
      const cancel = Array.from(document.body.querySelectorAll('button')).find(
        (b) => b.textContent?.trim() === 'キャンセル',
      )
      cancel!.click()
      await flushPromises()
      expect(mockPush).not.toHaveBeenCalled()
    })

    it('要確認が無ければ、確認なしで移る', async () => {
      const wrapper = await mountDay({ appearances: appearanceRows(1) })
      await wrapper.find('[data-testid="prev-game-day"]').trigger('click')
      await flushPromises()
      expect(mockPush).toHaveBeenCalledWith({
        name: 'GameResult',
        params: { teamId: '1', scheduleId: '99' },
      })
    })
  })

  // Test Basis: cmd_1783 A-E（試合日ページの改修）
  describe('cmd_1783 日程の移動と種類', () => {
    const schedule = (id: number, date: string, date_type: string) => ({ id, date, date_type })
    const scheduleWith = (...rows: ReturnType<typeof schedule>[]) => ({
      game_date_types: GAME_DATE_TYPES,
      current_date: '2026-06-10',
      season_schedules: rows,
    })

    it('A: 種類が混在し取得順が逆でも日付順に隣へ移り、移動先の日付と種類を表示する', async () => {
      const wrapper = await mountDay({
        appearances: appearanceRows(1),
        season: scheduleWith(
          schedule(102, '2026-06-12', 'game_day'),
          schedule(101, '2026-06-11', 'travel_day'),
          schedule(100, '2026-06-10', 'game_day'),
          schedule(99, '2026-06-09', 'reserve_day'),
        ),
      })
      expect(wrapper.vm.prevSchedule.id).toBe(99)
      expect(wrapper.vm.nextSchedule.id).toBe(101)
      expect(wrapper.find('[data-testid="prev-game-day"]').text()).toContain('予備日')
      expect(wrapper.find('[data-testid="next-game-day"]').text()).toContain('移動日')
      expect(wrapper.find('[data-testid="next-game-day"]').text()).toContain('6/11')
      await wrapper.find('[data-testid="next-game-day"]').trigger('click')
      await flushPromises()
      expect(mockPush).toHaveBeenCalledWith({
        name: 'GameResult',
        params: { teamId: '1', scheduleId: '101' },
      })
    })

    it('A: 最初の日は前、最後の日は次のボタンが無い', async () => {
      const first = await mountDay({
        season: scheduleWith(
          schedule(100, '2026-06-10', 'travel_day'),
          schedule(101, '2026-06-11', 'game_day'),
        ),
      })
      expect(first.find('[data-testid="prev-game-day"]').exists()).toBe(false)
      const last = await mountDay({
        season: scheduleWith(
          schedule(99, '2026-06-09', 'game_day'),
          schedule(100, '2026-06-10', 'travel_day'),
        ),
      })
      expect(last.find('[data-testid="next-game-day"]').exists()).toBe(false)
    })

    it('A: 移動日を開いても前後の異なる種類の日へ移れる', async () => {
      const wrapper = await mountDay({
        appearances: appearanceRows(1),
        season: scheduleWith(
          schedule(99, '2026-06-09', 'reserve_day'),
          schedule(100, '2026-06-10', 'travel_day'),
          schedule(101, '2026-06-11', 'game_day'),
        ),
      })
      expect(wrapper.find('[data-testid="prev-game-day"]').text()).toContain('予備日')
      expect(wrapper.find('[data-testid="next-game-day"]').text()).toContain('試合日')
      await wrapper.find('[data-testid="next-game-day"]').trigger('click')
      await flushPromises()
      expect(mockPush).toHaveBeenCalledWith({
        name: 'GameResult',
        params: { teamId: '1', scheduleId: '101' },
      })
    })

    it.each([
      { name: '得点', game: { score: 0, opponent_score: null }, appearances: [] },
      { name: '相手得点', game: { score: null, opponent_score: 0 }, appearances: [] },
      {
        name: 'ノーゲーム',
        game: { score: null, opponent_score: null, no_game: true },
        appearances: [],
      },
      {
        name: '登板記録',
        game: { score: null, opponent_score: null },
        appearances: appearanceRows(1),
      },
    ])(
      'B: 保存済み $name がある試合日から移動日へ変える時は確認し、キャンセルで PATCH しない',
      async ({ game, appearances }) => {
        const wrapper = await mountDay({ game, appearances })
        const pending = wrapper.vm.updateDateType('travel_day')
        await flushPromises()
        expect(document.body.textContent).toContain('データは消えず、隠れるだけ')
        const cancel = Array.from(document.body.querySelectorAll('button')).find(
          (b) => b.textContent?.trim() === 'キャンセル',
        )
        cancel!.click()
        await pending
        await flushPromises()
        expect(mockPatch).not.toHaveBeenCalled()
        expect(wrapper.vm.currentDateType).toBe('game_day')
      },
    )

    // 変更ダイアログ（開閉・選択・PATCH・範囲の再取得・キャンセル・未保存時・失敗時）は GameResultDateType.spec.ts
    // （このファイルは 1 つでヒープを大きく使うため分けた）

    it('C: 移動日は試合の 4 段と要確認を隠し、tab=result でも members を開く', async () => {
      const wrapper = await mountDay({
        season: scheduleWith(schedule(100, '2026-06-10', 'travel_day')),
        query: { tab: 'result' },
      })
      for (const slug of ['setup', 'result', 'pitchers']) {
        expect(wrapper.find(`[data-testid="${kind}-${slug}"]`).exists()).toBe(false)
      }
      expect(wrapper.find('[data-testid="mismatch-banner"]').exists()).toBe(false)
      expect(wrapper.vm.activeStep).toBe('members')
      expect(wrapper.vm.openSections.members).toBe(true)
      expect(wrapper.find('[data-testid="game-day-progress-text"]').exists()).toBe(false)
      // 試合日でない日は「Game N」を出さず、日付だけ
      expect(appBarTitle.value?.subtitle).not.toContain('Game')
      expect(appBarTitle.value?.subtitle).toContain('6月10日')
    })

    it('C: プレーオフ日は試合日扱いで 4 段を出し、種類変更でその場で段が出入りする', async () => {
      const wrapper = await mountDay({
        game: { score: null, opponent_score: null },
        season: scheduleWith(schedule(100, '2026-06-10', 'playoff_day')),
      })
      for (const slug of ['setup', 'result', 'pitchers']) {
        expect(wrapper.find(`[data-testid="${kind}-${slug}"]`).exists()).toBe(true)
      }
      mockPatch.mockResolvedValue({ data: {} })
      // 変更後の種類は、取り直した日程にも反映されている（サーバの状態を映す）
      const serverType = (type: string) => {
        const impl = mockGet.getMockImplementation()!
        mockGet.mockImplementation((url: string) =>
          url === '/teams/1/season'
            ? Promise.resolve({ data: scheduleWith(schedule(100, '2026-06-10', type)) })
            : impl(url),
        )
      }
      serverType('travel_day')
      await wrapper.vm.updateDateType('travel_day')
      await flushPromises()
      expect(wrapper.find(`[data-testid="${kind}-result"]`).exists()).toBe(false)
      // 投手状態は試合日の段。試合の無い日には出さない
      expect(wrapper.find(`[data-testid="${kind}-pitcher-status"]`).exists()).toBe(false)
      expect(wrapper.vm.activeStep).toBe('members')
      serverType('game_day')
      await wrapper.vm.updateDateType('game_day')
      await flushPromises()
      expect(wrapper.find(`[data-testid="${kind}-result"]`).exists()).toBe(true)
      expect(wrapper.find(`[data-testid="${kind}-pitcher-status"]`).exists()).toBe(true)
    })

    it('D: 登録・離脱の 4 段（最後が投手状態）、試合日の 4 段を順に出す', async () => {
      const wrapper = await mountDay()
      const first = wrapper.find('[data-testid="step-group-registration"]')
      const second = wrapper.find('[data-testid="step-group-game"]')
      expect(first.attributes('aria-label')).toBe('登録・離脱')
      expect(second.attributes('aria-label')).toBe('試合日')
      const ids = (node: ReturnType<Wrapper['find']>) =>
        node
          .findAll(kind === 'step' ? '.v-stepper-item' : `[data-testid^="${kind}-"]`)
          .map((e) => e.attributes('data-testid'))
      if (kind === 'step') {
        expect(ids(first)).toEqual([
          'step-members',
          'step-roster',
          'step-absences',
          'step-pitcher-status',
        ])
        expect(ids(second)).toEqual([
          'step-setup',
          'step-field-cost',
          'step-result',
          'step-pitchers',
        ])
      } else {
        // 投手状態は独立した段で、登録・離脱の最後（負傷・出場停止の後）。試合日の段の中には置かない
        expect(ids(first)).toEqual([
          'section-members',
          'section-roster',
          'section-absences',
          'section-pitcher-status',
        ])
        expect(ids(second)).toEqual([
          'section-setup',
          'section-field-cost',
          'section-result',
          'section-pitchers',
        ])
      }
    })

    if (kind === 'step') {
      // Test Basis: subtask_1783p Operator 要望 1・2（2026-10-31）
      it('ページのツールバー保存を除き、AppBar 用のタイトルを登録して離脱時に消す', async () => {
        const wrapper = await mountDay()
        expect(wrapper.find('.v-toolbar').exists()).toBe(false)
        expect(wrapper.find('[data-testid="save-setup"]').exists()).toBe(true)
        expect(wrapper.find('[data-testid="save-result"]').exists()).toBe(true)
        // タイトル=チーム名、サブタイトル=「Game N ・ 日付」、戻り先=シーズン
        expect(appBarTitle.value).toMatchObject({
          title: '豊玉',
          back: { to: { name: 'SeasonPortal', params: { teamId: '1' } }, label: 'シーズン' },
        })
        expect(appBarTitle.value?.subtitle).toMatch(/^Game 5 ・ .*6月10日/)
        mounted.splice(mounted.indexOf(wrapper), 1)
        wrapper.unmount()
        expect(appBarTitle.value).toBeNull()
      })

      it('E: 全段の指定アイコンは done と warn でも変わらず、読み上げから隠す', async () => {
        const wrapper = await mountDay({ appearances: [] })
        const icons = {
          members: 'mdi-account-multiple-plus-outline',
          roster: 'mdi-swap-vertical-bold',
          absences: 'mdi-bandage',
          'pitcher-status': 'mdi-clipboard-pulse-outline',
          setup: 'mdi-clipboard-list-outline',
          result: 'mdi-scoreboard-outline',
          pitchers: 'mdi-baseball',
        }
        for (const [slug, icon] of Object.entries(icons)) {
          const step = wrapper.find(`[data-testid="step-${slug}"]`)
          expect(step.html()).toContain(icon)
          expect(step.find('.v-icon').attributes('aria-hidden')).toBe('true')
        }
        expect(wrapper.find('[data-testid="step-result"]').attributes('data-state')).toBe('done')
        expect(wrapper.find('[data-testid="step-pitchers"]').attributes('data-state')).toBe('warn')
      })
    }
  })

  // ───────── スマホ幅（縦積み）だけの振る舞い ─────────
  // 該当しない幅では describe 自体を登録しない（skip ではなく、そもそも存在しないテスト）
  if (kind === 'section') {
    describe('縦積み', () => {
      it('段が 登録・離脱（選手登録・契約変更 → 昇降格 → 負傷 → 投手状態）→ 試合日（予告先発・対戦設定 → フィールドコスト → 結果 → 登板記録）の順に並ぶ', async () => {
        const wrapper = await mountDay()
        expect(wrapper.find('[data-testid="game-day-stepper"]').exists()).toBe(false)
        const ids = wrapper
          .findAll('[data-testid^="section-"]')
          .map((e) => e.attributes('data-testid'))
        expect(ids).toEqual([
          'section-members',
          'section-roster',
          'section-absences',
          'section-pitcher-status',
          'section-setup',
          'section-field-cost',
          'section-result',
          'section-pitchers',
        ])
        const text = wrapper.find('[data-testid="section-members"]').text()
        expect(text).toContain('選手登録・契約変更')
      })

      // Test Basis: subtask_1783p Operator 要望 2（2026-10-31）
      it('縦積みでも試合（IRC）の区切りを消し、二つの背景色を区別する', async () => {
        const wrapper = await mountDay()
        expect(wrapper.find('.game-day-divider').exists()).toBe(false)
        expect(wrapper.find('[data-testid="step-group-registration"]').classes()).toContain(
          'game-day-stack__group--registration',
        )
        expect(wrapper.find('[data-testid="step-group-game"]').classes()).toContain(
          'game-day-stack__group--game',
        )
        expect(wrapper.find('[data-testid="section-result"]').text()).toContain('試合結果')
      })

      it('スマホ幅から PC 幅に変わると、登板記録の編集は描き直しで失われるので、未保存の印も戻す', async () => {
        const wrapper = await mountDay({
          appearances: appearanceRows(1),
          pitcherStub: dirtyPitcherStub,
        })
        await wrapper
          .find('[data-testid="section-pitchers"] .game-day-section__title')
          .trigger('click')
        await wrapper.find('[data-testid="make-dirty"]').trigger('click')
        expect(wrapper.vm.hasUnsavedChanges).toBe(true)

        await resizeTo(PC_WIDTH)

        expect(wrapper.find('[data-testid="game-day-stepper"]').exists()).toBe(true)
        expect(wrapper.vm.pitcherDirty).toBe(false)
        expect(wrapper.vm.hasUnsavedChanges).toBe(false)
      })

      describe('旧 URL のタブ名', () => {
        it('既定（overview）は予告先発・対戦設定と結果の段を開く', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          expect(wrapper.vm.openSections.setup).toBe(true)
          expect(wrapper.vm.openSections.result).toBe(true)
          expect(wrapper.vm.openSections.pitchers).toBe(false)
        })

        it('pitchers は登板記録の段を開く', async () => {
          const wrapper = await mountDay({
            appearances: appearanceRows(1),
            query: { tab: 'pitchers' },
          })
          expect(wrapper.vm.openSections.pitchers).toBe(true)
          expect(wrapper.vm.openSections.pitcherStatus).toBe(false)
        })

        it('投手状態の段は、既定では閉じている（登録・離脱の最後に独立した段として並ぶ）', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          expect(wrapper.vm.openSections.pitcherStatus).toBe(false)
          expect(wrapper.find('[data-testid="section-pitcher-status"]').exists()).toBe(true)
          expect(wrapper.find('pitcher-status-tab-stub').exists()).toBe(false)
        })

        it('pitcher_status は投手状態の段を開く', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          wrapper.vm.activeTab = 'pitcher_status'
          await flushPromises()
          expect(wrapper.vm.openSections.pitcherStatus).toBe(true)
        })

        it('知らないタブ名は overview と同じ扱い', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          wrapper.vm.activeTab = 'unknown'
          await flushPromises()
          expect(wrapper.vm.openSections.result).toBe(true)
        })
      })
    })
  }

  // ───────── PC 幅（ステッパー + タブ）だけの振る舞い ─────────
  // 該当しない幅では describe 自体を登録しない（skip ではなく、そもそも存在しないテスト）
  if (kind === 'step') {
    describe('ステッパー', () => {
      const visiblePanels = (wrapper: Wrapper) =>
        wrapper
          .findAll('[data-testid^="panel-"]')
          .filter((p) => p.isVisible())
          .map((p) => p.attributes('data-testid')!.replace('panel-', ''))

      it('登録・離脱と試合日の 8 段が見出しと区切りなしで一列に並ぶ', async () => {
        const wrapper = await mountDay()
        expect(wrapper.find('[data-testid="game-day-stack"]').exists()).toBe(false)
        const stepIds = (group: string) =>
          wrapper
            .find(`[data-testid="step-group-${group}"]`)
            .findAll('.v-stepper-item')
            .map((e) => e.attributes('data-testid'))
        expect(stepIds('registration')).toEqual([
          'step-members',
          'step-roster',
          'step-absences',
          'step-pitcher-status',
        ])
        expect(stepIds('game')).toEqual([
          'step-setup',
          'step-field-cost',
          'step-result',
          'step-pitchers',
        ])
        const header = wrapper.find('.game-day-stepper__header')
        expect(header.text()).not.toContain('登録・離脱')
        expect(header.text()).not.toContain('試合日')
        expect(header.text()).not.toContain('試合（IRC）')
        expect(wrapper.find('[data-testid="step-group-registration"]').classes()).toContain(
          'game-day-stepper__group--registration',
        )
        expect(wrapper.find('[data-testid="step-group-game"]').classes()).toContain(
          'game-day-stepper__group--game',
        )
        expect(wrapper.find('[data-testid="step-result"]').text()).toContain('試合結果')
        expect(wrapper.find('[data-testid="step-members"]').text()).toContain('選手登録・契約変更')
      })

      it('各ステップに状態を文字で出す（済・要確認・未入力）。別画面で行うステップは状態を出さない', async () => {
        const wrapper = await mountDay({ appearances: [] })
        expect(wrapper.find('[data-testid="step-result"]').text()).toContain('済')
        expect(wrapper.find('[data-testid="step-pitchers"]').text()).toContain('要確認')
        expect(wrapper.find('[data-testid="step-members"]').find('.gd-state-chip').exists()).toBe(
          false,
        )
        const todo = await mountDay({ game: { score: null, opponent_score: null } })
        expect(todo.find('[data-testid="step-setup"]').text()).toContain('未入力')
      })

      // Test Basis: thbig-dugout-visual-refresh-design.md §6.5, §7 段2 (subtask_1787d)
      it('済・未入力・要確認だけに状態バッジを重ね、段アイコンは保つ', async () => {
        const warning = await mountDay({ appearances: [] })
        expect(
          warning.find('[data-testid="step-result"] [data-testid="step-state-badge"]').html(),
        ).toContain('mdi-check-circle')
        expect(
          warning.find('[data-testid="step-pitchers"] [data-testid="step-state-badge"]').html(),
        ).toContain('mdi-alert')
        expect(
          warning.find('[data-testid="step-members"] [data-testid="step-state-badge"]').exists(),
        ).toBe(false)
        const todo = await mountDay({ game: { score: null, opponent_score: null } })
        expect(
          todo.find('[data-testid="step-result"] [data-testid="step-state-badge"]').html(),
        ).toContain('mdi-circle-outline')
        expect(todo.find('[data-testid="step-result"] .v-stepper-item__avatar').html()).toContain(
          'mdi-scoreboard-outline',
        )
      })

      describe('初期ステップ', () => {
        it('?tab 指定なし: 要確認があればそのステップ（得点あり・登板なし → 登板記録）', async () => {
          const wrapper = await mountDay({ appearances: [] })
          expect(visiblePanels(wrapper)).toEqual(['pitchers'])
        })

        it('?tab 指定なし: 登板あり・得点なし → 結果', async () => {
          const wrapper = await mountDay({
            game: { score: null, opponent_score: null },
            appearances: appearanceRows(1),
          })
          expect(visiblePanels(wrapper)).toEqual(['result'])
        })

        it('?tab 指定なし: 要確認が無ければ、最初の未入力のステップ（予告先発・対戦設定）', async () => {
          const wrapper = await mountDay({ game: { score: null, opponent_score: null } })
          expect(visiblePanels(wrapper)).toEqual(['setup'])
        })

        it('?tab 指定なし: 全部済、または試合日前なら 結果', async () => {
          const done = await mountDay({ appearances: appearanceRows(1) })
          expect(visiblePanels(done)).toEqual(['result'])
          const upcoming = await mountDay({
            game: { score: null, opponent_score: null, game_date: '2026-06-20' },
          })
          expect(visiblePanels(upcoming)).toEqual(['result'])
        })

        it('?tab=pitchers は、要確認が別にあっても登板記録を開く', async () => {
          const wrapper = await mountDay({
            game: { score: null, opponent_score: null },
            appearances: appearanceRows(1),
            query: { tab: 'pitchers' },
          })
          expect(visiblePanels(wrapper)).toEqual(['pitchers'])
        })

        // Test Basis: subtask_1810a（Operator 2026-11-02）投手状態は独立した段にして、登録・離脱の最後に置く
        it('?tab=pitcher_status は、独立した投手状態の段を開く（予告先発・対戦設定は開かない）', async () => {
          const wrapper = await mountDay({
            appearances: appearanceRows(1),
            query: { tab: 'pitcher_status' },
          })
          expect(visiblePanels(wrapper)).toEqual(['pitcher-status'])
          expect(wrapper.vm.activeStep).toBe('pitcherStatus')
          expect(wrapper.vm.openSections.pitcherStatus).toBe(true)
          expect(wrapper.vm.openSections.setup).toBe(false)
          expect(
            wrapper.find('[data-testid="panel-pitcher-status"] pitcher-status-tab-stub').exists(),
          ).toBe(true)
          expect(wrapper.find('[data-testid="panel-setup"] pitcher-status-tab-stub').exists()).toBe(
            false,
          )
        })

        it('投手状態は専用の段の中だけに出る。予告先発・対戦設定にも登板記録の段にも出ない', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          await wrapper.find('[data-testid="step-pitcher-status"]').trigger('click')
          await flushPromises()
          const own = wrapper.find('[data-testid="panel-pitcher-status"]')
          expect(own.find('pitcher-status-tab-stub').exists()).toBe(true)
          for (const slug of ['setup', 'pitchers']) {
            const panel = wrapper.find(`[data-testid="panel-${slug}"]`)
            expect(panel.find('[data-testid="section-pitcher-status"]').exists()).toBe(false)
            expect(panel.find('pitcher-status-tab-stub').exists()).toBe(false)
          }
        })

        it('投手状態の段は入力を求めない（info）。進み具合は 予告先発・対戦設定／結果／登板記録 の 3 つのまま', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          expect(wrapper.find('[data-testid="step-pitcher-status"]').attributes('data-state')).toBe(
            'info',
          )
          expect(wrapper.find('[data-testid="step-pitcher-status"] .gd-state-chip').exists()).toBe(
            false,
          )
          expect(wrapper.vm.progressSteps.map((step: { id: string }) => step.id)).toEqual([
            'setup',
            'result',
            'pitchers',
          ])
          expect(wrapper.find('[data-testid="game-day-progress-text"]').exists()).toBe(false)
        })

        it('?tab=overview は、予告先発・対戦設定と結果のうち手の要る方（未入力があれば予告先発・対戦設定、無ければ結果）', async () => {
          const todo = await mountDay({
            game: { score: null, opponent_score: null },
            query: { tab: 'overview' },
          })
          expect(visiblePanels(todo)).toEqual(['setup'])
          // 登板だけが要確認でも、overview の範囲外なので結果
          const mismatch = await mountDay({ appearances: [], query: { tab: 'overview' } })
          expect(visiblePanels(mismatch)).toEqual(['result'])
        })

        it('知らないタブ名は overview と同じ扱い', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1), query: { tab: 'x' } })
          expect(visiblePanels(wrapper)).toEqual(['result'])
        })

        it('読み込み後にタブ名が変わっても（activeTab の変更）、該当のステップへ移る', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          wrapper.vm.activeTab = 'pitchers'
          await flushPromises()
          expect(visiblePanels(wrapper)).toEqual(['pitchers'])
        })
      })

      describe('ステップの切り替え', () => {
        it('順番に関係なく、どのステップへも直接移れる（URL は変えず、確認も出さない）', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          expect(visiblePanels(wrapper)).toEqual(['result'])
          await wrapper.find('[data-testid="step-absences"]').trigger('click')
          expect(visiblePanels(wrapper)).toEqual(['absences'])
          await wrapper.find('[data-testid="step-members"]').trigger('click')
          expect(visiblePanels(wrapper)).toEqual(['members'])
          await wrapper.find('[data-testid="step-pitchers"]').trigger('click')
          expect(visiblePanels(wrapper)).toEqual(['pitchers'])
          expect(mockPush).not.toHaveBeenCalled()
          expect(document.body.textContent).not.toContain('未保存の変更があります')
        })

        it('未保存の入力があっても、切り替えで確認を出さず、入力も失われない', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          const scoreInput = () => wrapper.find('[data-testid="panel-result"] input[type="number"]')
          await scoreInput().setValue(9)
          wrapper
            .findComponent('[data-testid="panel-setup"] [data-testid="stadium"]')
            .vm.$emit('update:modelValue', 'tokyo_dome')
          await flushPromises()
          expect(wrapper.vm.hasUnsavedChanges).toBe(true)

          await wrapper.find('[data-testid="step-pitchers"]').trigger('click')
          await wrapper.find('[data-testid="step-setup"]').trigger('click')
          await wrapper.find('[data-testid="step-absences"]').trigger('click')
          await wrapper.find('[data-testid="step-result"]').trigger('click')

          expect(document.body.textContent).not.toContain('未保存の変更があります')
          expect((scoreInput().element as HTMLInputElement).value).toBe('9')
          expect(wrapper.vm.gameData.score).toBe(9)
          expect(wrapper.vm.gameData.stadium_code).toBe('tokyo_dome')
          expect(wrapper.vm.hasUnsavedChanges).toBe(true)
          expect(state(wrapper, 'result')).toBe('editing')
          // ページ離脱のガードは、切り替え後もそのまま効く
          const left = routeGuards.leave!()
          await flushPromises()
          expect(document.body.textContent).toContain('未保存の変更があります')
          const cancel = Array.from(document.body.querySelectorAll('button')).find(
            (b) => b.textContent?.trim() === 'キャンセル',
          )
          cancel!.click()
          expect(await left).toBe(false)
        })

        it('登板記録は初めて開くまで描画せず、開いた後は切り替えても作り直さない（入力中の値を保つ）', async () => {
          let mountCount = 0
          let unmountCount = 0
          const pitcherStub = {
            props: ['gameResult'],
            emits: ['dirty-change', 'saved'],
            setup() {
              mountCount += 1
              onBeforeUnmount(() => {
                unmountCount += 1
              })
              return {}
            },
            template: '<div data-testid="tab-stub" />',
          }
          const wrapper = await mountDay({ appearances: appearanceRows(1), pitcherStub })
          expect(mountCount).toBe(0)
          await wrapper.find('[data-testid="step-pitchers"]').trigger('click')
          expect(mountCount).toBe(1)
          await wrapper.find('[data-testid="step-result"]').trigger('click')
          await wrapper.find('[data-testid="step-pitchers"]').trigger('click')
          expect(mountCount).toBe(1)
          expect(unmountCount).toBe(0)
          expect(wrapper.find('[data-testid="tab-stub"]').exists()).toBe(true)
        })

        it('自分で選んだステップは、読み込みの完了で上書きされない（読み込み中に選んだ場合）', async () => {
          let release!: () => void
          const seasonGate = new Promise<void>((resolve) => {
            release = resolve
          })
          const wrapper = await mountDay({
            game: { score: null, opponent_score: null },
            seasonGate,
          })
          // 読み込みの途中（シーズンの取得待ち）。初期ステップのまま
          expect(visiblePanels(wrapper)).toEqual(['result'])
          await wrapper.find('[data-testid="step-absences"]').trigger('click')

          release()
          await flushPromises()

          // 読み込みが終われば、選ばなければ最初の未入力（予告先発・対戦設定）に移るところ
          expect(state(wrapper, 'setup')).toBe('todo')
          expect(visiblePanels(wrapper)).toEqual(['absences'])
        })

        it('読み込み中に何も選ばなければ、読み込みの完了で最初の未入力のステップへ移る', async () => {
          let release!: () => void
          const seasonGate = new Promise<void>((resolve) => {
            release = resolve
          })
          const wrapper = await mountDay({
            game: { score: null, opponent_score: null },
            seasonGate,
          })
          expect(visiblePanels(wrapper)).toEqual(['result'])
          release()
          await flushPromises()
          expect(visiblePanels(wrapper)).toEqual(['setup'])
        })
      })

      describe('幅の変化', () => {
        it('PC 幅からスマホ幅に変わると縦積みに切り替わり、入力済みの値が引き継がれ、PC 幅で選んでいたステップの段が開く', async () => {
          const wrapper = await mountDay({ appearances: appearanceRows(1) })
          await wrapper.find('[data-testid="panel-result"] input[type="number"]').setValue(9)
          await wrapper.find('[data-testid="step-pitchers"]').trigger('click')
          expect(wrapper.find('[data-testid="game-day-stepper"]').exists()).toBe(true)

          await resizeTo(PHONE_WIDTH)

          expect(wrapper.find('[data-testid="game-day-stepper"]').exists()).toBe(false)
          expect(wrapper.find('[data-testid="game-day-stack"]').exists()).toBe(true)
          expect(wrapper.vm.gameData.score).toBe(9)
          expect(
            (
              wrapper.find('[data-testid="section-result"] input[type="number"]')
                .element as HTMLInputElement
            ).value,
          ).toBe('9')
          expect(wrapper.vm.hasUnsavedChanges).toBe(true)
          // PC 幅で選んでいた登板記録の段が、縦積みで開いている（読み込み直後は結果の段だけが開いていた）
          const pitchers = wrapper.find('[data-testid="section-pitchers"]')
          expect(pitchers.classes()).toContain('game-day-section--open')
          expect(pitchers.find('.game-day-section__body').isVisible()).toBe(true)
        })

        it('幅が変わると登板記録の編集は描き直しで失われるので、未保存の印も戻す（ガードが空振りしない）', async () => {
          const wrapper = await mountDay({
            appearances: appearanceRows(1),
            pitcherStub: dirtyPitcherStub,
          })
          await wrapper.find('[data-testid="step-pitchers"]').trigger('click')
          await wrapper.find('[data-testid="make-dirty"]').trigger('click')
          expect(wrapper.vm.pitcherDirty).toBe(true)
          expect(wrapper.vm.hasUnsavedChanges).toBe(true)
          expect(state(wrapper, 'pitchers')).toBe('editing')

          await resizeTo(PHONE_WIDTH)

          expect(wrapper.vm.pitcherDirty).toBe(false)
          expect(wrapper.vm.hasUnsavedChanges).toBe(false)
          // 離脱ガードも確認を出さない
          expect(await routeGuards.leave!()).toBe(true)
          expect(document.body.textContent).not.toContain('未保存の変更があります')
        })

        it('得点など親が持つ未保存の入力は、幅が変わっても残り、ガードの対象のまま', async () => {
          const wrapper = await mountDay({
            appearances: appearanceRows(1),
            pitcherStub: dirtyPitcherStub,
          })
          await wrapper.find('[data-testid="panel-result"] input[type="number"]').setValue(9)
          await resizeTo(PHONE_WIDTH)
          expect(wrapper.vm.pitcherDirty).toBe(false)
          expect(wrapper.vm.hasUnsavedChanges).toBe(true)
        })
      })
    })
  }

  // Test Basis: cmd_1812 / context/thbig-dugout-gameday-head-summary-mock.html（案1＋予告先発）。
  // 値は保存済みのものだけで出す。決まっていないものは出さない。Game 番号・進み具合の補足・段の見出し横の二重表示は出さない
  describe('上の段の 1 行（案1＋予告先発）', () => {
    const headOf = (wrapper: Wrapper) => wrapper.find('[data-testid="game-day-headline"]')
    const text = (wrapper: Wrapper, id: string) =>
      wrapper.find(`[data-testid="${id}"]`).text().replace(/\s+/g, ' ')
    const settled = {
      opponent_team_id: 2,
      opponent_team: '命懸ヶ丘高校',
      opponent_team_short_name: '命懸',
      // 相手のシーズンの同じ日の試合日ページ（無ければ nil）
      opponent_schedule_id: 555,
      announced_starter_id: 5,
      announced_starter_name: '古明地 さとり',
      home_away: 'home',
      designated_hitter_enabled: false,
      score: 3,
      opponent_score: 0,
    }

    it('済（勝ち）: 相手の短縮形・得点・勝の札・ホーム・DH なし・先発が出る。Game 番号は出ない', async () => {
      const wrapper = await mountDay({ game: settled })
      expect(text(wrapper, 'head-opponent')).toBe('vs命懸')
      expect(text(wrapper, 'head-score')).toBe('3 - 0')
      expect(text(wrapper, 'head-result')).toBe('勝')
      expect(wrapper.find('[data-testid="head-result"]').attributes('data-result')).toBe('win')
      expect(text(wrapper, 'head-home-away')).toBe('ホーム')
      expect(text(wrapper, 'head-dh')).toBe('DH なし')
      expect(text(wrapper, 'head-starter')).toBe('先発 古明地 さとり')
      expect(headOf(wrapper).text()).not.toContain('Game')
      expect(wrapper.find('[data-testid="game-day-head"]').text()).not.toContain('Game 5')

      // Test Basis: cmd_1814 相手名は a 要素で、相手の同じ日の試合日ページへ。押すと選択中チーム（正式名）も相手に切り替わる
      const link = wrapper.find('[data-testid="head-opponent"] a.team-name-link')
      expect(link.text()).toBe('命懸')
      expect(link.attributes('href')).toBe('/teams/2/season/games/555')
      expect(headOf(wrapper).findAll('a')).toHaveLength(1)
      await link.trigger('click')
      expect(mockSelectTeam).toHaveBeenCalledWith(2, '命懸ヶ丘高校')
      expect(mockPush).toHaveBeenCalledTimes(1)
      expect(mockPush).toHaveBeenCalledWith('/teams/2/season/games/555')
      expect(mockSelectTeam.mock.invocationCallOrder[0]).toBeLessThan(
        mockPush.mock.invocationCallOrder[0],
      )
    })

    it('相手は正式名でなく短縮形で出す', async () => {
      const wrapper = await mountDay({ game: { ...settled, opponent_team: '命懸ヶ丘高校' } })
      expect(headOf(wrapper).text()).toContain('命懸')
      expect(headOf(wrapper).text()).not.toContain('命懸ヶ丘高校')
    })

    it.each([
      [{ score: 2, opponent_score: 5 }, 'lose', '負', '2 - 5'],
      [{ score: 4, opponent_score: 4 }, 'draw', '分', '4 - 4'],
      [{ score: 0, opponent_score: 0 }, 'draw', '分', '0 - 0'],
      [{ score: 0, opponent_score: 1 }, 'lose', '負', '0 - 1'],
    ])('勝敗の札 %j → %s', async (scores, result, label, score) => {
      const wrapper = await mountDay({ game: { ...settled, ...scores } })
      expect(wrapper.find('[data-testid="head-result"]').attributes('data-result')).toBe(result)
      expect(text(wrapper, 'head-result')).toBe(label)
      expect(text(wrapper, 'head-score')).toBe(score)
    })

    it('ノーゲーム: 札は枠だけの「ノーゲーム」。得点が残っていても出さない', async () => {
      const wrapper = await mountDay({ game: { ...settled, no_game: true } })
      expect(wrapper.find('[data-testid="head-result"]').attributes('data-result')).toBe('no_game')
      expect(text(wrapper, 'head-result')).toBe('ノーゲーム')
      expect(wrapper.find('[data-testid="head-score"]').exists()).toBe(false)
    })

    it('得点だけ入って失点が空: 得点も札も出さない（相手などは出る）', async () => {
      const wrapper = await mountDay({ game: { ...settled, score: 3, opponent_score: null } })
      expect(wrapper.find('[data-testid="head-score"]').exists()).toBe(false)
      expect(wrapper.find('[data-testid="head-result"]').exists()).toBe(false)
      expect(text(wrapper, 'head-opponent')).toBe('vs命懸')
    })

    it('ビジター・DH あり', async () => {
      const wrapper = await mountDay({
        game: { ...settled, home_away: 'visitor', designated_hitter_enabled: true },
      })
      expect(text(wrapper, 'head-home-away')).toBe('ビジター')
      expect(text(wrapper, 'head-dh')).toBe('DH あり')
    })

    it('得点が未入力で相手だけ決まっている日: 相手と印だけ（得点・札・先発は出ない）', async () => {
      const wrapper = await mountDay({
        game: {
          ...settled,
          score: null,
          opponent_score: null,
          announced_starter_id: null,
          announced_starter_name: null,
          home_away: 'visitor',
          designated_hitter_enabled: true,
          // 相手側にその日の日程が無い: 相手のシーズン画面のカレンダーを、この日（2026-06-10）の月で開く
          opponent_schedule_id: null,
        },
      })
      expect(text(wrapper, 'head-opponent')).toBe('vs命懸')
      const calendarLink = wrapper.find('[data-testid="head-opponent"] a')
      expect(calendarLink.attributes('href')).toBe('/teams/2/season?month=2026-06')
      await calendarLink.trigger('click')
      expect(mockSelectTeam).toHaveBeenCalledWith(2, '命懸ヶ丘高校')
      expect(mockPush).toHaveBeenCalledWith('/teams/2/season?month=2026-06')
      expect(text(wrapper, 'head-home-away')).toBe('ビジター')
      for (const id of ['head-score', 'head-result', 'head-starter']) {
        expect(wrapper.find(`[data-testid="${id}"]`).exists()).toBe(false)
      }
    })

    it('相手が未定で予告先発だけある日: 先発だけの行になる（「vs」も「未定」も出ない）', async () => {
      const wrapper = await mountDay({
        game: {
          opponent_team_id: null,
          opponent_team_short_name: null,
          announced_starter_id: 5,
          announced_starter_name: '古明地 さとり',
          score: null,
          opponent_score: null,
        },
      })
      expect(text(wrapper, 'head-starter')).toBe('先発 古明地 さとり')
      expect(headOf(wrapper).text()).not.toContain('vs')
      expect(headOf(wrapper).text()).not.toContain('未定')
      expect(wrapper.find('[data-testid="head-opponent"]').exists()).toBe(false)
      // 相手が未定なら押せるものが無い（行ごと出ない）
      expect(headOf(wrapper).findAll('a')).toHaveLength(0)
    })

    it('何も決まっていない日は行ごと出さない', async () => {
      const wrapper = await mountDay({ game: { score: null, opponent_score: null } })
      expect(headOf(wrapper).exists()).toBe(false)
    })

    it('試合日でない日（移動日）には出さない', async () => {
      const wrapper = await mountDay({
        game: settled,
        season: {
          ...seasonResponse,
          season_schedules: [{ id: 100, date: '2026-06-10', date_type: 'travel_day' }],
        },
      })
      expect(headOf(wrapper).exists()).toBe(false)
    })

    it('保存済みの値で出す: 入力途中の得点・相手・先発・ホーム/ビジター・DH では揺れない', async () => {
      const wrapper = await mountDay({ game: settled })
      wrapper.vm.gameData.score = 9
      wrapper.vm.gameData.opponent_score = 10
      wrapper.vm.gameData.opponent_team_id = 3
      wrapper.vm.gameData.announced_starter_id = 6
      wrapper.vm.gameData.home_away = 'visitor'
      wrapper.vm.gameData.designated_hitter_enabled = true
      await flushPromises()
      expect(text(wrapper, 'head-score')).toBe('3 - 0')
      expect(text(wrapper, 'head-result')).toBe('勝')
      expect(text(wrapper, 'head-opponent')).toBe('vs命懸')
      expect(text(wrapper, 'head-starter')).toBe('先発 古明地 さとり')
      expect(text(wrapper, 'head-home-away')).toBe('ホーム')
      expect(text(wrapper, 'head-dh')).toBe('DH なし')
      // 飛び先も保存済みの相手のまま（入力途中の相手 3 には向かない）
      expect(wrapper.find('[data-testid="head-opponent"] a').attributes('href')).toBe(
        '/teams/2/season/games/555',
      )
    })

    it('保存すると、保存した値（サーバが返した相手の短縮形・先発の名前）に変わる', async () => {
      const wrapper = await mountDay({ game: settled })
      wrapper.vm.gameData.score = 1
      wrapper.vm.gameData.opponent_score = 2
      wrapper.vm.gameData.opponent_team_id = 3
      wrapper.vm.gameData.announced_starter_id = 6
      mockPut.mockResolvedValueOnce({
        data: {
          id: 100,
          warnings: [],
          opponent_team_short_name: '若尊',
          announced_starter_name: '射命丸 文',
          opponent_schedule_id: 777,
        },
      })
      await wrapper.vm.saveGame()
      await flushPromises()
      expect(text(wrapper, 'head-opponent')).toBe('vs若尊')
      // 保存した相手の飛び先（応答の opponent_schedule_id）に変わる。正式名が分からない時は短縮形で選択中チームを切り替える
      const saved = wrapper.find('[data-testid="head-opponent"] a')
      expect(saved.attributes('href')).toBe('/teams/3/season/games/777')
      await saved.trigger('click')
      expect(mockSelectTeam).toHaveBeenCalledWith(3, '若尊')
      expect(mockPush).toHaveBeenCalledWith('/teams/3/season/games/777')

      // 相手を変えて保存し直し、応答に opponent_schedule_id が無い（古いサーバ）: 前の日程 id（777）は使い回さず、相手のカレンダーへ
      wrapper.vm.gameData.opponent_team_id = 4
      mockPut.mockResolvedValueOnce({
        data: { id: 100, warnings: [], opponent_team_short_name: '足立' },
      })
      await wrapper.vm.saveGame()
      await flushPromises()
      expect(wrapper.find('[data-testid="head-opponent"] a').attributes('href')).toBe(
        '/teams/4/season?month=2026-06',
      )
      expect(text(wrapper, 'head-starter')).toBe('先発 射命丸 文')
      expect(text(wrapper, 'head-score')).toBe('1 - 2')
      expect(text(wrapper, 'head-result')).toBe('負')
    })

    it('保存で相手・先発を外すと、その表示も消える（サーバは null を返す）', async () => {
      const wrapper = await mountDay({ game: settled })
      wrapper.vm.gameData.opponent_team_id = null
      wrapper.vm.gameData.announced_starter_id = null
      mockPut.mockResolvedValueOnce({
        data: {
          id: 100,
          warnings: [],
          opponent_team_short_name: null,
          announced_starter_name: null,
        },
      })
      await wrapper.vm.saveGame()
      await flushPromises()
      expect(wrapper.find('[data-testid="head-opponent"]').exists()).toBe(false)
      expect(wrapper.find('[data-testid="head-starter"]').exists()).toBe(false)
    })

    it('古いサーバ（応答に名前が無い）: 先発を選び直していなければ前の名前を残し、選び直したら出さない', async () => {
      const kept = await mountDay({ game: settled })
      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await kept.vm.saveGame()
      await flushPromises()
      expect(text(kept, 'head-starter')).toBe('先発 古明地 さとり')

      const changed = await mountDay({ game: settled })
      changed.vm.gameData.announced_starter_id = 6
      mockPut.mockResolvedValueOnce({ data: { id: 100, warnings: [] } })
      await changed.vm.saveGame()
      await flushPromises()
      expect(changed.find('[data-testid="head-starter"]').exists()).toBe(false)
    })

    it('保存に失敗したら、上の段は変えない', async () => {
      const wrapper = await mountDay({ game: settled })
      wrapper.vm.gameData.score = 0
      wrapper.vm.gameData.opponent_score = 7
      mockPut.mockRejectedValueOnce(new Error('boom'))
      await wrapper.vm.saveGame()
      await flushPromises()
      expect(text(wrapper, 'head-score')).toBe('3 - 0')
    })

    it('別の日へ移ると（再読み込み）、その日の値に置き換わる', async () => {
      const wrapper = await mountDay({ game: settled })
      mockGet.mockImplementation((url: string) => {
        if (url === '/game/100')
          return Promise.resolve({
            data: { ...gameResponse, opponent_team_short_name: null, announced_starter_name: null },
          })
        if (url === '/teams') return Promise.resolve({ data: [] })
        if (url === '/pitcher_appearances' || url === '/player_absences')
          return Promise.resolve({ data: [] })
        if (url === '/teams/1/season') return Promise.resolve({ data: seasonResponse })
        return Promise.reject(new Error(`Unexpected GET ${url}`))
      })
      await wrapper.vm.loadAll()
      await flushPromises()
      expect(text(wrapper, 'head-score')).toBe('6 - 5')
      expect(wrapper.find('[data-testid="head-opponent"]').exists()).toBe(false)
      expect(wrapper.find('[data-testid="head-starter"]').exists()).toBe(false)
    })

    it('対戦設定の段の見出し横と、試合結果の段の見出し横に、同じ要約（vs・得点）を出さない。登板の件数は残す', async () => {
      const wrapper = await mountDay({ game: settled, appearances: appearanceRows(3) })
      // 段の見出し横の文字（GameDaySteps / GameDaySection の summary）は steps から描く
      const summaryOf = (id: string) =>
        wrapper.vm.steps.find((step: { id: string }) => step.id === id)?.summary
      expect(summaryOf('setup')).toBeUndefined()
      expect(summaryOf('result')).toBeUndefined()
      expect(body(wrapper, 'pitchers').text()).toContain('登板 3 人')
    })
  })
})
