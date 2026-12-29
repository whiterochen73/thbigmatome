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
  await vm.saveTeamMembers()
  const sent = vi.mocked(axios.post).mock.calls[0][1] as {
    players: Array<{ selected_cost_type: string; player_card_id: number }>
  }
  return {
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

  it('通常契約を選べる時点は、コスト表に二刀流の値があっても出さず、通常が選ばれる', async () => {
    const result = await addCandidate(true)

    expect(result.titles).toEqual(['通常 (3)'])
    expect(result.selected).toBe('normal_cost')
  })
})
