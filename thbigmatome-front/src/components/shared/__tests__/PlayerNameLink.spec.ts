import { describe, it, expect, vi, beforeEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createRouter, createMemoryHistory } from 'vue-router'
import axios, { type AxiosRequestConfig } from 'axios'
import PlayerNameLink from '../PlayerNameLink.vue'

vi.mock('axios')

// Test Basis: cmd_1901。同じ選手に複数のカード（旧セット・エイプリル・チーム名の完走カード）があるので、
// 名前にカーソルを置いた時の画像は、登録されているカードそのもの。分からない時は現行セットの通常カードを選び、先頭の 1 枚を使わない。
const vuetify = createVuetify({ components, directives })
const router = createRouter({
  history: createMemoryHistory(),
  routes: [{ path: '/', component: { template: '<div />' } }],
})

const card = (id: number, over: Record<string, unknown> = {}) => ({
  id,
  image_url: `https://example.test/${id}.png`,
  card_set_current: true,
  official_use_prohibited: false,
  version_label: null,
  ...over,
})

let nextPlayerId = 1000
async function hover(props: Record<string, unknown>) {
  const wrapper = mount(PlayerNameLink, {
    props: { playerId: nextPlayerId++, playerName: '八雲 紫', ...props },
    global: { plugins: [vuetify, router] },
  })
  await wrapper.find('.player-name-link').trigger('mouseenter')
  await flushPromises()
  return wrapper.vm as unknown as { resolvedImageUrl: string | null }
}

describe('PlayerNameLink のホバー画像', () => {
  beforeEach(() => {
    vi.mocked(axios.get).mockReset()
  })

  it('登録されているカードが分かる時は、そのカードの画像（選手の別のカードを引かない）', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: card(7, { variant: '飯能' }) })
    const vm = await hover({ playerCardId: 7 })
    expect(axios.get).toHaveBeenCalledTimes(1)
    expect(axios.get).toHaveBeenCalledWith('/player_cards/7')
    expect(vm.resolvedImageUrl).toBe('https://example.test/7.png')
  })

  it('カードが分からない時は、旧セットの先頭ではなく現行セットの通常カード（印なし）を選ぶ', async () => {
    vi.mocked(axios.get).mockResolvedValue({
      data: {
        player_cards: [
          card(1, { card_set_current: false }),
          card(2, { version_label: 'エイプリル' }),
          card(3),
        ],
      },
    })
    const vm = await hover({})
    expect(vm.resolvedImageUrl).toBe('https://example.test/3.png')
  })

  it('現行セットの通常カードが無ければ、現行セットの別の版（公式戦で使えるもの）', async () => {
    vi.mocked(axios.get).mockResolvedValue({
      data: {
        player_cards: [
          card(1, { card_set_current: false }),
          card(2, { version_label: 'UR', official_use_prohibited: true }),
          card(3, { version_label: '飯能' }),
        ],
      },
    })
    const vm = await hover({})
    expect(vm.resolvedImageUrl).toBe('https://example.test/3.png')
  })

  it('現行のカードが 1 枚も無ければ先頭。画像の無いカードは画像なしのまま（別のカードの画像で埋めない）', async () => {
    vi.mocked(axios.get).mockResolvedValue({
      data: {
        player_cards: [
          card(1, { card_set_current: false, image_url: null }),
          card(2, { card_set_current: false }),
        ],
      },
    })
    const vm = await hover({})
    expect(vm.resolvedImageUrl).toBeNull()
  })
})

// Test Basis: cmd_2041。二刀流契約（two_way_cost）は show-both を渡されなくても投手・野手の 2 枚を出す。
// 1 枚目は在籍のカード、反対側は同じカードセットのものを先に選ぶ
describe('PlayerNameLink の二刀流契約（2 枚表示）', () => {
  const setCard = (id: number, setId: number, type: 'pitcher' | 'batter', over = {}) =>
    card(id, { card_set_id: setId, card_type: type, ...over })

  function mockApi(opts: { pitchers: unknown[]; batters: unknown[]; anchor?: unknown }) {
    vi.mocked(axios.get).mockImplementation(async (url: string, config?: AxiosRequestConfig) => {
      if (url.startsWith('/player_cards/')) return { data: opts.anchor }
      return {
        data: {
          player_cards: config?.params?.card_type === 'pitcher' ? opts.pitchers : opts.batters,
        },
      }
    })
  }

  async function hoverBoth(props: Record<string, unknown>) {
    const wrapper = mount(PlayerNameLink, {
      props: { playerId: nextPlayerId++, playerName: '初瀬 麻里安', ...props },
      global: { plugins: [vuetify, router] },
    })
    await wrapper.find('.player-name-link').trigger('mouseenter')
    await flushPromises()
    return (wrapper.vm as unknown as { bothCardsData: { label: string; cardId: number }[] })
      .bothCardsData
  }

  beforeEach(() => {
    vi.mocked(axios.get).mockReset()
  })

  it('two_way_cost なら show-both が無くても 2 枚（投手・野手）', async () => {
    mockApi({
      pitchers: [setCard(1, 10, 'pitcher')],
      batters: [setCard(2, 10, 'batter')],
    })
    const r = await hoverBoth({ costType: 'two_way_cost' })
    expect(r.map((c) => [c.label, c.cardId])).toEqual([
      ['投手', 1],
      ['野手', 2],
    ])
  })

  it('二刀流以外の契約は 1 枚（従来どおり）', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: { player_cards: [card(5)] } })
    const wrapper = mount(PlayerNameLink, {
      props: { playerId: nextPlayerId++, playerName: '八雲 紫', costType: 'normal_cost' },
      global: { plugins: [vuetify, router] },
    })
    await wrapper.find('.player-name-link').trigger('mouseenter')
    await flushPromises()
    const vm = wrapper.vm as unknown as {
      resolvedImageUrl: string | null
      bothCardsData: unknown[]
    }
    expect(vm.resolvedImageUrl).toBe('https://example.test/5.png')
    expect(vm.bothCardsData).toHaveLength(0)
  })

  it('在籍のカードを自分の側に使い、反対側は同じセットのカードを選ぶ（別の版・別セットを出さない）', async () => {
    mockApi({
      pitchers: [setCard(1, 10, 'pitcher'), setCard(3, 20, 'pitcher')],
      batters: [
        setCard(4, 20, 'batter'),
        setCard(2, 10, 'batter', { version_label: 'エイプリル' }),
      ],
      anchor: setCard(3, 20, 'pitcher', { card_set: { id: 20 } }),
    })
    const r = await hoverBoth({ costType: 'two_way_cost', playerCardId: 3 })
    expect(r.map((c) => [c.label, c.cardId])).toEqual([
      ['投手', 3],
      ['野手', 4],
    ])
  })

  it('在籍のカードが野手側でも、投手側は同じセットから選ぶ', async () => {
    mockApi({
      pitchers: [setCard(1, 10, 'pitcher'), setCard(3, 20, 'pitcher')],
      batters: [setCard(4, 20, 'batter')],
      anchor: setCard(4, 20, 'batter'),
    })
    const r = await hoverBoth({ costType: 'two_way_cost', playerCardId: 4 })
    expect(r.map((c) => [c.label, c.cardId])).toEqual([
      ['投手', 3],
      ['野手', 4],
    ])
  })

  it('同じセットに反対側が無ければ、今の選び方（現行セットの通常カード）に落とす', async () => {
    mockApi({
      pitchers: [setCard(1, 30, 'pitcher')],
      batters: [setCard(8, 5, 'batter', { card_set_current: false }), setCard(9, 40, 'batter')],
      anchor: setCard(1, 30, 'pitcher'),
    })
    const r = await hoverBoth({ costType: 'two_way_cost', playerCardId: 1 })
    expect(r.map((c) => [c.label, c.cardId])).toEqual([
      ['投手', 1],
      ['野手', 9],
    ])
  })

  it('反対側がどこにも無ければ 1 枚', async () => {
    mockApi({
      pitchers: [setCard(1, 30, 'pitcher')],
      batters: [],
      anchor: setCard(1, 30, 'pitcher'),
    })
    const r = await hoverBoth({ costType: 'two_way_cost', playerCardId: 1 })
    expect(r.map((c) => [c.label, c.cardId])).toEqual([['投手', 1]])
  })

  it('明示の show-both でも動く（大会ロスター）', async () => {
    mockApi({ pitchers: [setCard(1, 10, 'pitcher')], batters: [setCard(2, 10, 'batter')] })
    const r = await hoverBoth({ showBoth: true })
    expect(r).toHaveLength(2)
  })
})
