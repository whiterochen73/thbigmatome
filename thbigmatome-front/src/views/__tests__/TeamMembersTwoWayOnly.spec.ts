import { describe, it, expect, vi, beforeEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import { createRouter, createMemoryHistory } from 'vue-router'
import TeamMembers from '../TeamMembers.vue'
import realJa from '@/locales/ja.json'

// Test Basis: cmd_3108 の 3。2027 の時点で二刀流しか選べない選手は、追加した時点で二刀流が選ばれる。通常契約を選べる時点の動きは変えない
// cmd_3109: 2027 の追加した行の呼び名は、保存後の行と同じ 2027 の呼び名（通常契約はなくなった）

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

// team_registration_players の 1 件。カード 11 は二刀流だけになるカード
const candidate = (overrides: Record<string, unknown> = {}) => ({
  id: 1,
  name: 'テスト選手',
  short_name: 'テスト',
  number: '7',
  position: 'pitcher',
  player_type_ids: [],
  cost_players: [
    {
      id: 1,
      cost_id: 100,
      player_id: 1,
      player_card_id: null,
      normal_cost: 3,
      relief_only_cost: null,
      pitcher_only_cost: null,
      fielder_only_cost: null,
      two_way_cost: 3,
    },
  ],
  available_cost_types: ['normal_cost', 'relief_only_cost', 'two_way_cost'],
  two_way_only_card_ids: [11],
  normal_contract_hidden_cost_types: ['two_way_cost'],
  ...overrides,
})

async function addCandidate(normalContract: boolean, player = candidate(), cardId = 11) {
  vi.mocked(axios.get).mockImplementation((url: string) => {
    if (url.endsWith('/team_players')) return Promise.resolve({ data: [] })
    if (url.match(/\/teams\/\d+$/))
      return Promise.resolve({
        data: { id: 1, name: '紅魔館', short_name: 'KMK', is_active: true, has_season: true },
      })
    if (url === '/team_registration_players') return Promise.resolve({ data: [player] })
    if (url === '/player-types') return Promise.resolve({ data: [] })
    if (url.endsWith('/cost_list'))
      return Promise.resolve({
        data: {
          cost_list: { id: 100, name: 'コスト表1', start_date: '2020-01-01', end_date: null },
          normal_contract: normalContract,
        },
      })
    if (url === '/player_cards')
      return Promise.resolve({
        data: {
          player_cards: [
            {
              id: cardId,
              card_type: 'pitcher',
              card_set_id: 1,
              card_set_name: '球詠2',
              card_set_type: 'tamayomi2',
            },
          ],
          meta: { total: 1 },
        },
      })
    return Promise.resolve({ data: {} })
  })
  vi.mocked(axios.post).mockResolvedValue({ data: {} })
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
  const vm = wrapper.vm as unknown as {
    selectedPlayer: unknown
    addPlayer: () => void
    getPlayerCostLabel: (p: unknown) => string
    saveTeamMembers: () => Promise<void>
  }
  vm.selectedPlayer = player
  await flushPromises()
  vm.addPlayer()
  await flushPromises()
  const select = wrapper
    .findAllComponents(components.VSelect)
    .find((c) =>
      (c.props('items') as Array<{ value?: string }>).some(
        (i) => i?.value === 'normal_cost' || i?.value === 'two_way_cost',
      ),
    )!
  const costLabel = vm.getPlayerCostLabel(player)
  await vm.saveTeamMembers()
  const sent = vi.mocked(axios.post).mock.calls[0][1] as {
    players: Array<{ selected_cost_type: string; player_card_id: number }>
  }
  return {
    costLabel,
    selected: select.props('modelValue'),
    titles: (select.props('items') as Array<{ text: string }>).map((i) => i.text),
    sent: sent.players[0],
  }
}

describe('TeamMembers 二刀流だけの選手の追加', () => {
  beforeEach(() => vi.clearAllMocks())

  it('通常契約を選べない時点は、二刀流だけが出て最初から選ばれ、そのまま送る', async () => {
    const result = await addCandidate(false)

    expect(result.titles).toEqual(['二刀流契約 (3)'])
    expect(result.selected).toBe('two_way_cost')
    expect(result.sent).toMatchObject({ selected_cost_type: 'two_way_cost', player_card_id: 11 })
  })

  it('二刀流だけにならないカード（PM のカードなど）は今のまま', async () => {
    const result = await addCandidate(false, candidate(), 12)

    expect(result.selected).toBe('normal_cost')
    expect(result.titles).toEqual(['通常 (3)', '二刀流 (3)'])
  })

  it('通常契約を選べない時点の追加した行は、サーバーの呼び名で野手契約と出る', async () => {
    const fielder = candidate({
      available_cost_types: ['normal_cost', 'relief_only_cost'],
      two_way_only_card_ids: [],
      normal_contract_hidden_cost_types: [],
      normal_contract_kinds: { '11': 'fielder' },
    })
    const result = await addCandidate(false, fielder)

    expect(result.titles).toEqual(['野手契約 (3)'])
    expect(result.sent).toMatchObject({ selected_cost_type: 'normal_cost', player_card_id: 11 })
  })

  it('通常契約を選べる時点の追加した行は、呼び名を渡されても通常のまま', async () => {
    const result = await addCandidate(
      true,
      candidate({ normal_contract_kinds: { '11': 'fielder' } }),
    )

    expect(result.titles).toEqual(['通常 (3)'])
  })

  it('通常契約を選べない時点の選手一覧のコストは、契約の呼び名で出す。2 枚持ちなど通常の値で保存できない選手は出さない', async () => {
    const fielder = candidate({
      two_way_only_card_ids: [],
      normal_contract_kinds: { '11': 'fielder' },
      normal_contract_unselectable_card_ids: [],
    })
    expect((await addCandidate(false, fielder)).costLabel).toBe('コスト: 野手契約: 3 / 二刀流: 3')
    expect((await addCandidate(true, fielder)).costLabel).toBe('コスト: 通常: 3 / 二刀流: 3')
  })

  it('選手一覧の呼び名は、基本の値を使うカード（専用の値が無いカード）だけから作る', async () => {
    const row = (card: number | null, normal: number) => ({
      id: card ?? 1,
      cost_id: 100,
      player_id: 1,
      player_card_id: card,
      normal_cost: normal,
      relief_only_cost: null,
      pitcher_only_cost: null,
      fielder_only_cost: null,
      two_way_cost: null,
    })
    const base = {
      two_way_only_card_ids: [],
      normal_contract_hidden_cost_types: [],
      cost_players: [row(null, 7), row(12, 15)],
    }
    const own = candidate({
      ...base,
      normal_contract_kinds: { '11': 'pitcher', '12': 'fielder' },
      normal_contract_unselectable_card_ids: [],
    })
    expect((await addCandidate(false, own)).costLabel).toBe('コスト: 投手契約: 7')

    // 基本の値を使うカードは通常の値で保存できず、保存できるのは専用の値のカードだけ
    const unsavable = candidate({
      ...base,
      normal_contract_kinds: { '12': 'fielder' },
      normal_contract_unselectable_card_ids: [11],
      cost_players: [{ ...row(null, 7), two_way_cost: 8 }, row(12, 15)],
    })
    expect((await addCandidate(false, unsavable)).costLabel).toBe('コスト: 二刀流: 8')
  })

  it('通常の値で保存できないカードは、通常を出さず二刀流を選んだ状態で追加する', async () => {
    const both = candidate({
      two_way_only_card_ids: [],
      normal_contract_hidden_cost_types: [],
      normal_contract_kinds: {},
      normal_contract_unselectable_card_ids: [11],
    })
    const result = await addCandidate(false, both)

    expect(result.costLabel).toBe('コスト: 二刀流: 3')
    expect(result.titles).toEqual(['二刀流契約 (3)'])
    expect(result.sent).toMatchObject({ selected_cost_type: 'two_way_cost' })
  })

  it('通常契約を選べる時点は、コスト表に二刀流の値があっても出さず、通常が選ばれる', async () => {
    const result = await addCandidate(true)

    expect(result.titles).toEqual(['通常 (3)'])
    expect(result.selected).toBe('normal_cost')
  })
})
