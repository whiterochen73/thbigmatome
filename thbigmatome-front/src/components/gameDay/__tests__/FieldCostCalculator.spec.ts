import { describe, it, expect, vi, beforeEach } from 'vitest'
import { mount, flushPromises } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'

vi.mock('axios', () => ({
  default: { get: vi.fn(), post: vi.fn(), put: vi.fn(), patch: vi.fn(), delete: vi.fn() },
}))

import axios from 'axios'
import ja from '@/locales/ja.json'
import FieldCostCalculator from '../FieldCostCalculator.vue'

// Test Basis: context/thbig-dugout-2027-prep-design.md Y27-E11 / INV14〜INV19 / §7.4、§8.1 FieldCostCalculator の行、§12.1 Y27-P3
const vuetify = createVuetify({ components, directives })
const i18n = createI18n({ legacy: false, locale: 'ja', messages: { ja } })

const row = (id: number, over: Record<string, unknown> = {}) => ({
  team_membership_id: id,
  player_id: id,
  number: String(id),
  player_name: `選手${id}`,
  squad: 'first',
  cost: 10,
  selected_cost_type: 'normal_cost',
  field_cost: id,
  field_role: 'fielder',
  pitcher_fielder_kind: 'fielder_only',
  is_absent: false,
  ...over,
})

const roster = [
  ...[1, 2, 3, 4, 5, 6, 7, 8, 9].map((i) => row(i)),
  row(20, {
    player_name: '先発甲',
    field_cost: null,
    field_role: 'pitcher',
    pitcher_fielder_kind: 'pitcher_only',
  }),
  row(21, { player_name: '二刀流乙', field_cost: 12, pitcher_fielder_kind: 'two_way' }),
  row(30, { player_name: '二軍丙', squad: 'second' }),
  row(31, { player_name: '離脱丁', is_absent: true }),
]

const mountCalc = async (props: Record<string, unknown> = {}) => {
  vi.mocked(axios.get).mockResolvedValue({ data: { roster } })
  const wrapper = mount(FieldCostCalculator, {
    props: { teamId: 7, gameDate: '2027-04-03', limit: 70, ...props },
    global: { plugins: [vuetify, i18n] },
  })
  await flushPromises()
  return wrapper
}

const select = (w: ReturnType<typeof mount>, i: number) =>
  w.find<HTMLSelectElement>(`[data-testid="fc-select-${i}"]`)
const pick = async (w: ReturnType<typeof mount>, i: number, id: number | string) => {
  await select(w, i).setValue(String(id))
}
const optionValues = (w: ReturnType<typeof mount>, i: number) =>
  select(w, i)
    .findAll('option')
    .map((o) => o.element.value)
const fillStart = async (w: ReturnType<typeof mount>) => {
  for (let i = 0; i < 9; i++) await pick(w, i, i + 1)
}

describe('FieldCostCalculator', () => {
  beforeEach(() => vi.clearAllMocks())

  it('開いた時に 1 軍の表を 1 回だけ引く（日付と試合中の時点）', async () => {
    await mountCalc()
    expect(axios.get).toHaveBeenCalledTimes(1)
    expect(axios.get).toHaveBeenCalledWith('/teams/7/roster', {
      params: { target_date: '2027-04-03', phase: 'in_game' },
    })
  })

  it('選べる選手は 1 軍で離脱中でない選手だけ（2 軍・離脱中は無い）', async () => {
    const w = await mountCalc()
    const values = optionValues(w, 0)
    expect(values).toContain('1')
    expect(values).toContain('20')
    expect(values).not.toContain('30')
    expect(values).not.toContain('31')
  })

  it('同じ選手を 2 つの枠に入れられない（他の枠で選んだ選手は選択肢から消える）', async () => {
    const w = await mountCalc()
    await pick(w, 0, 1)
    expect(optionValues(w, 1)).not.toContain('1')
    expect(optionValues(w, 0)).toContain('1')
  })

  it('9 人を選ぶと合計と「残り」を記号つきの文言で出す', async () => {
    const w = await mountCalc()
    await fillStart(w)
    expect(w.find('[data-testid="fc-total"]').text()).toContain('45')
    const diff = w.find('[data-testid="fc-diff"]')
    expect(diff.text()).toContain('残り 25')
    expect(diff.find('.mdi-check-circle').exists()).toBe(true)
  })

  it('上限を超えても操作は止めず「超過 +n」と記号を出す', async () => {
    const w = await mountCalc({ limit: 40 })
    await fillStart(w)
    const diff = w.find('[data-testid="fc-diff"]')
    expect(diff.text()).toContain('超過 +5')
    expect(diff.find('.mdi-close-circle').exists()).toBe(true)
    expect(select(w, 0).attributes('disabled')).toBeUndefined()
  })

  it('limit が無い時は差を出さない', async () => {
    const w = await mountCalc({ limit: null })
    await fillStart(w)
    expect(w.find('[data-testid="fc-diff"]').exists()).toBe(false)
    expect(w.find('[data-testid="fc-total"]').text()).toContain('45')
  })

  it('上限の数字は props から出し、画面に 70 を持たない', async () => {
    const w = await mountCalc({ limit: 65 })
    expect(w.text()).toContain('65')
    expect(w.text()).not.toContain('70')
  })

  it('マウンドの印: 付けた枠は 0・1 枠まで・移る・もう一度押すと外れる', async () => {
    const w = await mountCalc()
    await pick(w, 0, 20) // 投手
    await pick(w, 1, 2)
    const btn = (i: number) => w.find(`[data-testid="fc-mound-${i}"]`)
    expect(w.find('[data-testid="fc-total"]').text()).toContain('3') // 1 + 2
    await btn(0).trigger('click')
    expect(btn(0).attributes('aria-pressed')).toBe('true')
    expect(w.find('[data-testid="fc-total"]').text()).toContain('2')
    await btn(1).trigger('click')
    expect(btn(0).attributes('aria-pressed')).toBe('false')
    expect(btn(1).attributes('aria-pressed')).toBe('true')
    await btn(1).trigger('click')
    expect(btn(1).attributes('aria-pressed')).toBe('false')
  })

  it('投手は「投手」、二刀流は「二刀流」のチップを出し、二刀流は野手コストで数える', async () => {
    const w = await mountCalc()
    await pick(w, 0, 20)
    await pick(w, 1, 21)
    expect(w.find('[data-testid="fc-chip-0"]').text()).toBe('投手')
    expect(w.find('[data-testid="fc-chip-1"]').text()).toBe('二刀流')
    expect(w.find('[data-testid="fc-total"]').text()).toContain('13') // 1 + 12
  })

  it('field_cost が null の野手は表示が「—」で 0 として数える', async () => {
    vi.mocked(axios.get).mockResolvedValue({
      data: { roster: [row(1, { field_cost: null })] },
    })
    const w = mount(FieldCostCalculator, {
      props: { teamId: 7, gameDate: '2027-04-03', limit: 70 },
      global: { plugins: [vuetify, i18n] },
    })
    await flushPromises()
    await pick(w, 0, 1)
    expect(w.find('[data-testid="fc-cost-0"]').text()).toBe('—')
    expect(w.find('[data-testid="fc-total"]').text()).toContain('0')
  })

  it('試合中に替えると枠だけ変わり、交代の印・入れ替え前の選手名・人数を出す', async () => {
    const w = await mountCalc()
    await fillStart(w)
    await w.find('[data-testid="fc-mode-game"]').trigger('click')
    await pick(w, 8, 21) // 9 → 二刀流乙（12）
    const swapped = w.find('[data-testid="fc-swapped-8"]')
    expect(swapped.text()).toContain('交代')
    expect(swapped.text()).toContain('選手9')
    expect(w.find('[data-testid="fc-swap-count"]').text()).toContain('1 人')
    expect(w.find('[data-testid="fc-total"]').text()).toContain('48') // 45 - 9 + 12
    expect(w.find('[data-testid="fc-start-total"]').text()).toContain('45')
  })

  it('スタメンで替えると交代にならない', async () => {
    const w = await mountCalc()
    await fillStart(w)
    await pick(w, 8, 21)
    expect(w.find('[data-testid="fc-swapped-8"]').exists()).toBe(false)
    expect(w.find('[data-testid="fc-swap-count"]').text()).toContain('0 人')
  })

  it('裁定: 投手の枠の代打は 0。守備に就いたら印を外して野手コスト、二刀流でない投手は 1', async () => {
    const w = await mountCalc()
    await pick(w, 0, 20)
    await w.find('[data-testid="fc-mound-0"]').trigger('click')
    await w.find('[data-testid="fc-mode-game"]').trigger('click')
    await pick(w, 0, 5) // 代打（野手コスト 5）
    expect(w.find('[data-testid="fc-total"]').text()).toContain('0')
    expect(w.find('[data-testid="fc-mound-0"]').attributes('aria-pressed')).toBe('true')
    await w.find('[data-testid="fc-mound-0"]').trigger('click') // 守備に就いた
    expect(w.find('[data-testid="fc-total"]').text()).toContain('5')
    await pick(w, 0, 20) // 投手のまま守備に就いた（印なし）
    expect(w.find('[data-testid="fc-total"]').text()).toContain('1')
  })

  it('クリアで枠・印・交代がすべて消える', async () => {
    const w = await mountCalc()
    await fillStart(w)
    await w.find('[data-testid="fc-mound-0"]').trigger('click')
    await w.find('[data-testid="fc-clear"]').trigger('click')
    expect(select(w, 0).element.value).toBe('')
    expect(w.find('[data-testid="fc-mound-0"]').attributes('aria-pressed')).toBe('false')
    expect(w.find('[data-testid="fc-total"]').text()).toContain('0')
  })

  it('発表用の 1 行は 1軍コストとスタメンの合計', async () => {
    const w = await mountCalc()
    await fillStart(w)
    // 1 軍の cost の和 = 1 軍 12 人（離脱中を含む）× 10。2 軍は含めない
    expect(w.find('[data-testid="fc-announce"]').text()).toContain(
      '1軍コスト 120 / フィールドコスト 45',
    )
  })

  it('何も保存しない（post・put・patch・delete を呼ばず localStorage にも書かない）', async () => {
    const setItem = vi.spyOn(Storage.prototype, 'setItem')
    const w = await mountCalc()
    await fillStart(w)
    await w.find('[data-testid="fc-mound-0"]').trigger('click')
    await w.find('[data-testid="fc-mode-game"]').trigger('click')
    await pick(w, 0, 21)
    await w.find('[data-testid="fc-clear"]').trigger('click')
    expect(axios.post).not.toHaveBeenCalled()
    expect(axios.put).not.toHaveBeenCalled()
    expect(axios.patch).not.toHaveBeenCalled()
    expect(axios.delete).not.toHaveBeenCalled()
    expect(setItem).not.toHaveBeenCalled()
    setItem.mockRestore()
  })

  it('説明文と title 属性を持たない', async () => {
    const w = await mountCalc()
    expect(w.html()).not.toMatch(/title="/)
  })
})
