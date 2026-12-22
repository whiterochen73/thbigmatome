import { describe, it, expect, vi, beforeEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import { createRouter, createMemoryHistory } from 'vue-router'
import TeamMembers from '../TeamMembers.vue'
import realJa from '@/locales/ja.json'

// Test Basis: context/thbig-dugout-2027-contract-switch-design.md §6.4（呼び名・「空の列なら通常へ置き換え」を 2027 の時点では行わない）・
// Operator の決定 2026-12-11（ハチナイの二刀流選手の呼び名は今のまま）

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

const costRow = (overrides: Record<string, unknown> = {}) => ({
  id: 1,
  cost_id: 100,
  player_id: 1,
  player_card_id: null,
  normal_cost: 5,
  relief_only_cost: null,
  pitcher_only_cost: null,
  fielder_only_cost: null,
  two_way_cost: null,
  ...overrides,
})

function makePlayer(overrides: Record<string, unknown> = {}) {
  return {
    id: 1,
    name: 'テスト選手',
    short_name: 'テスト',
    number: '10',
    position: 'pitcher',
    throwing_hand: 'right_throw',
    batting_hand: 'right_bat',
    player_type_ids: [],
    cost_players: [costRow()],
    selected_cost_type: 'normal_cost',
    current_cost: 5,
    excluded_from_team_total: false,
    available_cost_types: ['normal_cost'],
    contract_named_2027: true,
    normal_contract_kind: 'pitcher',
    ...overrides,
  }
}

async function mountWith(player: Record<string, unknown>) {
  vi.mocked(axios.get).mockImplementation((url: string) => {
    if (url.endsWith('/team_players')) return Promise.resolve({ data: [player] })
    if (url.match(/\/teams\/\d+$/))
      return Promise.resolve({
        data: { id: 1, name: '紅魔館', short_name: 'KMK', is_active: true, has_season: true },
      })
    if (url === '/team_registration_players') return Promise.resolve({ data: [] })
    if (url === '/player-types') return Promise.resolve({ data: [] })
    if (url.endsWith('/cost_list'))
      return Promise.resolve({
        data: {
          cost_list: { id: 100, name: 'コスト表1', start_date: '2020-01-01', end_date: null },
        },
      })
    return Promise.resolve({ data: {} })
  })
  const router = createRouter({
    history: createMemoryHistory(),
    routes: [
      { path: '/teams/:teamId/members', name: 'TeamMembers', component: { template: '<div />' } },
    ],
  })
  router.push('/teams/1/members')
  await router.isReady()
  const wrapper = mount(TeamMembers, { global: { plugins: [vuetify, i18n, router] } })
  await flushPromises()
  return wrapper
}

// 契約の選択欄（選択肢に契約の値を持つ v-select）
function contractSelect(wrapper: Awaited<ReturnType<typeof mountWith>>) {
  const found = wrapper
    .findAllComponents(components.VSelect)
    .find((c) =>
      (c.props('items') as Array<{ value?: string }>).some(
        (i) => i?.value === 'normal_cost' || i?.value === 'two_way_cost',
      ),
    )
  expect(found, '契約の選択欄').toBeTruthy()
  return found!
}

const titles = (select: ReturnType<typeof contractSelect>) =>
  (select.props('items') as Array<{ text: string }>).map((i) => i.text)

describe('TeamMembers 2027 の契約の呼び名', () => {
  beforeEach(() => vi.clearAllMocks())

  it('通常契約はカードで 投手契約・野手契約 と呼ぶ（値は normal_cost のまま）', async () => {
    const pitcher = contractSelect(await mountWith(makePlayer({ normal_contract_kind: 'pitcher' })))
    const fielder = contractSelect(await mountWith(makePlayer({ normal_contract_kind: 'fielder' })))

    expect(titles(pitcher)).toEqual(['投手契約 (5)'])
    expect(pitcher.props('modelValue')).toBe('normal_cost')
    expect(titles(fielder)).toEqual(['野手契約 (5)'])
  })

  it('中継ぎ契約・二刀流契約と呼ぶ。通常の列しか無い選手の旧呼び名（リリーフ契約など）は出ない', async () => {
    const select = contractSelect(
      await mountWith(
        makePlayer({
          cost_players: [
            costRow({
              relief_only_cost: 3,
              pitcher_only_cost: 4,
              fielder_only_cost: 2,
              two_way_cost: 8,
            }),
          ],
          available_cost_types: [
            'normal_cost',
            'relief_only_cost',
            'pitcher_only_cost',
            'fielder_only_cost',
            'two_way_cost',
          ],
        }),
      ),
    )

    expect(titles(select)).toEqual([
      '投手契約 (5)',
      '中継ぎ契約 (3)',
      '投手契約 (4)',
      '野手契約 (2)',
      '二刀流契約 (8)',
    ])
  })

  it('切り替え前の通常契約（2 枚持ち）は選べない項目として表示だけし、二刀流へ置き換えも通常への置き換えもしない', async () => {
    const select = contractSelect(
      await mountWith(
        makePlayer({
          cost_players: [costRow({ two_way_cost: 8, pitcher_only_cost: 4 })],
          available_cost_types: ['pitcher_only_cost', 'fielder_only_cost', 'two_way_cost'],
          selected_cost_type: 'normal_cost',
        }),
      ),
    )

    const items = select.props('items') as Array<{
      value: string
      text: string
      props?: { disabled: boolean }
    }>
    expect(select.props('modelValue')).toBe('normal_cost')
    expect(items.find((i) => i.value === 'normal_cost')).toMatchObject({
      text: '通常 (5)',
      props: { disabled: true },
    })
    expect(items.find((i) => i.value === 'two_way_cost')).toMatchObject({ text: '二刀流契約 (8)' })
    expect(items.find((i) => i.value === 'two_way_cost')?.props).toBeUndefined()
  })

  it('2027 の時点は、選んだ列が空でも通常へ置き換えない（保存した時に契約が書き換わらない）', async () => {
    const select = contractSelect(
      await mountWith(
        makePlayer({
          selected_cost_type: 'pitcher_only_cost',
          available_cost_types: ['normal_cost', 'pitcher_only_cost'],
          cost_players: [costRow({ pitcher_only_cost: null })],
        }),
      ),
    )

    expect(select.props('modelValue')).toBe('pitcher_only_cost')
  })

  it('対照: 今の呼び名の時点（contract_named_2027 が偽）は、列が空なら通常へ置き換え、旧呼び名で出す', async () => {
    const select = contractSelect(
      await mountWith(
        makePlayer({
          contract_named_2027: false,
          selected_cost_type: 'pitcher_only_cost',
          available_cost_types: ['normal_cost', 'pitcher_only_cost'],
          cost_players: [costRow({ pitcher_only_cost: null })],
        }),
      ),
    )

    expect(select.props('modelValue')).toBe('normal_cost')
    expect(titles(select)).toEqual(['通常 (5)'])
  })

  it('ハチナイの二刀流選手（呼び名は今のまま）は 投手専念・野手専念・二刀流 の旧呼び名で出す', async () => {
    const select = contractSelect(
      await mountWith(
        makePlayer({
          contract_named_2027: false,
          selected_cost_type: 'pitcher_only_cost',
          available_cost_types: ['pitcher_only_cost', 'fielder_only_cost', 'two_way_cost'],
          cost_players: [
            costRow({
              normal_cost: null,
              pitcher_only_cost: 4,
              fielder_only_cost: 2,
              two_way_cost: 8,
            }),
          ],
        }),
      ),
    )

    expect(titles(select)).toEqual(['投手専念 (4)', '野手専念 (2)', '二刀流 (8)'])
    expect(select.props('modelValue')).toBe('pitcher_only_cost')
  })
})
