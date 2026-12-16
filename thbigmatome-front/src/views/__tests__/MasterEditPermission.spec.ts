import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { flushPromises, mount, type VueWrapper } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import { createMemoryHistory, createRouter } from 'vue-router'
import { createPinia } from 'pinia'
import { ref } from 'vue'
import Settings from '../Settings.vue'
import Players from '../Players.vue'
import PlayerDetailView from '../PlayerDetailView.vue'
import PlayerCardDetailView from '../PlayerCardDetailView.vue'
import ja from '@/locales/ja.json'
import appRouter from '@/router'

// Test Basis: cmd_2025 / context/dugout-security-audit-20261216.md §1.2・§7.1
// マスタ 7 つ（players・costs・cost_assignments・schedules・schedule_details・biorhythms・player_cards）の
// 書き込みはコミッショナー限定になる。コミッショナーでない人には編集の部品を出さない（見るだけの部分は出す）

const { mockGet } = vi.hoisted(() => ({ mockGet: vi.fn() }))
const isCommissionerRef = ref(false)
vi.mock('@/composables/useAuth', () => ({
  useAuth: () => ({
    isCommissioner: isCommissionerRef,
    isAuthenticated: ref(true),
    user: ref(null),
    checkAuth: vi.fn(),
  }),
}))
vi.mock('@/plugins/axios', () => ({
  default: {
    get: mockGet,
    post: vi.fn(),
    patch: vi.fn(),
    put: vi.fn(),
    delete: vi.fn(),
    defaults: { baseURL: '', withCredentials: false, headers: { common: {} } },
    interceptors: { request: { use: vi.fn() }, response: { use: vi.fn() } },
  },
}))

const vuetify = createVuetify({ components, directives })
const i18n = createI18n({ legacy: false, locale: 'ja', messages: { ja } })

const wrappers: VueWrapper[] = []

const player = {
  id: 1,
  name: '博麗霊夢',
  number: '1',
  short_name: '霊夢',
  series: 'touhou',
  player_cards: [],
}
const card = {
  id: 1,
  card_type: 'pitcher',
  handedness: '右',
  speed: 3,
  bunt: 5,
  steal_start: 10,
  steal_end: 10,
  injury_rate: 3,
  is_pitcher: true,
  is_relief_only: false,
  is_closer: true,
  is_switch_hitter: false,
  is_dual_wielder: false,
  starter_stamina: 6,
  relief_stamina: 2,
  biorhythm_period: null,
  unique_traits: null,
  injury_traits: null,
  image_url: null,
  player: { id: 1, name: '博麗霊夢', number: '1' },
  card_set: { id: 1, name: 'ハチナイ2024' },
  defenses: [{ id: 10, position: 'p', range_value: 5, error_rank: 'A', throwing: null }],
  trait_list: [],
  ability_list: [],
  batting_table: [['K']],
  pitching_table: ['1'],
}

beforeEach(() => {
  mockGet.mockImplementation((url: string) => {
    const data: Record<string, unknown> = {
      '/players': [player],
      '/players/1': { ...player, player_cards: [] },
      '/player_cards/1': card,
      '/costs': [{ id: 1, name: 'コスト表1', start_date: '2026-01-01', end_date: null }],
      '/schedules': [
        { id: 1, name: '日程表1', start_date: '2026-01-01', end_date: null, effective_date: null },
      ],
      '/biorhythms': [
        { id: 1, name: 'A', kind: 'sun', start_date: '2026-01-01', end_date: '2026-02-01' },
      ],
    }
    return Promise.resolve({ data: data[url] ?? [] })
  })
})
afterEach(() => {
  wrappers.splice(0).forEach((w) => w.unmount())
  isCommissionerRef.value = false
})

async function mountAt<T>(component: T, path: string, route: string) {
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: route, component: { template: '<div />' } },
      { path: '/players', component: { template: '<div />' } },
      { path: '/player-cards', component: { template: '<div />' } },
    ],
  })
  await router.push(path)
  await router.isReady()
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const wrapper = mount(component as any, {
    global: { plugins: [vuetify, i18n, router, createPinia()] },
  })
  await flushPromises()
  wrappers.push(wrapper as VueWrapper)
  return wrapper as VueWrapper
}

const labels = (w: VueWrapper) =>
  w.findAll('button').map((b) => b.attributes('aria-label') ?? b.text())

describe.each([
  ['コミッショナー', true],
  ['コミッショナーでない人', false],
])('%s', (_name, commissioner) => {
  beforeEach(() => {
    isCommissionerRef.value = commissioner
  })

  it('設定: コスト・日程の追加・編集・複製・削除・日程の編集が出る/出ない。一覧は出る', async () => {
    const w = await mountAt(Settings, '/settings?tab=squad', '/settings')
    expect(w.text()).toContain('コスト表1')
    expect(w.text()).toContain('日程表1')
    const l = labels(w).join('|')
    for (const re of [
      /コスト一覧表を追加/,
      /日程表を追加/,
      /コスト表1を編集/,
      /コスト表1を複製/,
      /コスト表1を削除/,
      /日程表1を編集/,
      /日程表1の日程を編集/,
      /日程表1を削除/,
    ]) {
      expect(re.test(l), String(re)).toBe(commissioner)
    }
    // スマホ幅用の操作メニューも同様
    expect(w.find('[aria-label="コスト表1の操作"]').exists()).toBe(commissioner)
    expect(w.find('[aria-label="日程表1の操作"]').exists()).toBe(commissioner)
  })

  it('設定: バイオリズムの追加・編集・削除が出る/出ない。一覧は出る。説明の文は出さない', async () => {
    const w = await mountAt(Settings, '/settings', '/settings')
    expect(w.text()).toContain('A')
    const l = labels(w).join('|')
    expect(/バイオリズムを追加/.test(l)).toBe(commissioner)
    expect(/Aを編集/.test(l)).toBe(commissioner)
    expect(/Aを削除/.test(l)).toBe(commissioner)
    // 非コミッショナー向けの説明文を足さない
    expect(w.text()).not.toContain('コミッショナー')
  })

  it('選手一覧: 選手追加・編集・削除が出る/出ない。一覧は出る', async () => {
    const w = await mountAt(Players, '/players', '/players')
    expect(w.text()).toContain('博麗霊夢')
    const l = labels(w).join('|')
    expect(/選手追加/.test(l)).toBe(commissioner)
    expect(/博麗霊夢を編集/.test(l)).toBe(commissioner)
    expect(/博麗霊夢を削除/.test(l)).toBe(commissioner)
    expect(w.text()).not.toContain('コミッショナー')
  })

  it('選手詳細: 基本情報の編集ボタンが出る/出ない。詳細は出る', async () => {
    const w = await mountAt(PlayerDetailView, '/players/1', '/players/:id')
    expect(w.text()).toContain('博麗霊夢')
    expect(w.text().includes('編集')).toBe(commissioner)
  })

  it('選手カード詳細: 基本情報・守備値・特徴能力の編集ボタンが出る/出ない。詳細は出る', async () => {
    const w = await mountAt(PlayerCardDetailView, '/player-cards/1', '/player-cards/:id')
    expect(w.text()).toContain('守備値')
    const editButtons = w.findAll('button').filter((b) => b.text() === '編集')
    expect(editButtons.length).toBe(commissioner ? 3 : 0)
  })
})

describe('ルート', () => {
  it('コスト登録（/cost_assignment）はコミッショナー限定', () => {
    const route = appRouter.getRoutes().find((r) => r.path === '/cost_assignment')
    expect(route?.meta.requiresCommissioner).toBe(true)
  })
})
