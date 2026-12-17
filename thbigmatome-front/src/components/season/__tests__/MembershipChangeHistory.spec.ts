import { beforeEach, describe, expect, it, vi } from 'vitest'
import { flushPromises, mount } from '@vue/test-utils'
import { createI18n } from 'vue-i18n'
import MembershipChangeHistory from '../MembershipChangeHistory.vue'
import ViolationList from '../ViolationList.vue'
import realJa from '@/locales/ja.json'
import { useSnackbar } from '@/composables/useSnackbar'

vi.mock('axios', () => ({
  default: {
    get: vi.fn(),
    delete: vi.fn(),
    defaults: { baseURL: '', withCredentials: false, headers: { common: {} } },
    interceptors: { request: { use: vi.fn() }, response: { use: vi.fn() } },
  },
}))

import axios from 'axios'

const i18n = createI18n({
  legacy: false,
  locale: 'ja',
  missingWarn: false,
  fallbackWarn: false,
  messages: {
    ja: {
      asOfBar: realJa.asOfBar,
      violationList: realJa.violationList,
      actions: realJa.actions,
      teamMembers: {
        costTypes: realJa.teamMembers.costTypes,
        contractNames2027: realJa.teamMembers.contractNames2027,
      },
      asyncState: { error: '読み込みに失敗しました。', retry: '再読み込み' },
      membershipChanges: (realJa as Record<string, unknown>).membershipChanges,
    },
  },
})

const confirmOpen = vi.fn()

function mountComponent(props = {}) {
  return mount(MembershipChangeHistory, {
    props: { teamId: 1, seasonStart: '2026-04-01', seasonEnd: '2026-10-31', ...props },
    global: {
      plugins: [i18n],
      stubs: {
        ConfirmDialog: {
          methods: { open: (...args: unknown[]) => confirmOpen(...args) },
          template: '<div />',
        },
        ViolationList,
        RowIconButton: {
          props: { icon: String, label: String, danger: Boolean },
          template: '<button :aria-label="label" :data-icon="icon" />',
        },
        VTable: { template: '<table><slot /></table>' },
        PlayerNameLink: {
          props: ['playerName'],
          template: '<span>{{ playerName }}</span>',
        },
      },
    },
  })
}

// Test Basis: thbig-dugout-roster-correction-design.md §8.4 RC-S-4 / §6.6 RC-UI-06 / RC-API-04
describe('MembershipChangeHistory', () => {
  const row = (over: Record<string, unknown> = {}) => ({
    id: 10,
    team_membership_id: 5,
    player_id: 1,
    player_name: '霊夢',
    number: '1',
    kind: 'join',
    effective_on: '2026-04-09',
    phase: 'pre_game',
    selected_cost_type: 'normal_cost',
    player_card_id: 3,
    card_set_name: '2026年版',
    ...over,
  })
  const byLabel = (wrapper: ReturnType<typeof mountComponent>, part: string) =>
    wrapper.findAll('button[aria-label]').filter((b) => b.attributes('aria-label')!.includes(part))

  beforeEach(() => {
    vi.clearAllMocks()
    vi.mocked(axios.delete).mockReset()
    confirmOpen.mockReset()
  })

  it('契約の列は、2027 の呼び名の記録は表と同じ契約名、そうでない記録は旧名で出す', async () => {
    vi.mocked(axios.get).mockResolvedValueOnce({
      data: [
        row({ id: 1, selected_cost_type: 'normal_cost', contract_named_2027: false, contract_kind: 'normal' }),
        row({ id: 2, selected_cost_type: 'normal_cost', contract_named_2027: true, contract_kind: 'pitcher' }),
        row({ id: 3, selected_cost_type: 'normal_cost', contract_named_2027: true, contract_kind: 'fielder' }),
        row({ id: 4, selected_cost_type: 'relief_only_cost', contract_named_2027: true, contract_kind: 'relief' }),
        row({ id: 5, selected_cost_type: 'two_way_cost', contract_named_2027: true, contract_kind: 'two_way' }),
        row({ id: 6, selected_cost_type: 'two_way_cost', contract_named_2027: false, contract_kind: 'two_way' }),
        row({ id: 7, kind: 'release', selected_cost_type: null, contract_named_2027: false, contract_kind: 'normal' }),
      ],
    })
    const wrapper = mountComponent()
    await flushPromises()

    const cells = wrapper
      .findAll('tbody tr')
      .map((tr) => tr.findAll('td')[4].text())
    // 並びは日付・区分・API の順の降順（同じ日付なので API の逆順）
    expect(cells).toEqual(['', '二刀流', '二刀流契約', '中継ぎ契約', '野手契約', '投手契約', '通常'])
  })

  it('古いレスポンス（呼び名の値が無い）は旧名のまま', async () => {
    vi.mocked(axios.get).mockResolvedValueOnce({ data: [row({ selected_cost_type: 'normal_cost' })] })
    const wrapper = mountComponent()
    await flushPromises()
    expect(wrapper.findAll('tbody tr')[0].findAll('td')[4].text()).toBe('通常')
  })

  it('全件を取り、種別を登録・契約・放出で出し、契約とカードの版名の列がある。見出しは（N件）', async () => {
    vi.mocked(axios.get).mockResolvedValueOnce({
      data: [
        row({ id: 1, kind: 'join' }),
        row({ id: 2, kind: 'contract', selected_cost_type: 'two_way_cost', card_set_name: '旧版' }),
        row({ id: 3, kind: 'release', card_set_name: null }),
      ],
    })
    const wrapper = mountComponent()
    await flushPromises()

    expect(axios.get).toHaveBeenCalledWith('/teams/1/team_membership_changes')
    const text = wrapper.text()
    expect(text).toContain('変更記録（3件）')
    expect(text).toContain('登録')
    expect(text).toContain('契約')
    expect(text).toContain('放出')
    expect(text).toContain('二刀流')
    expect(text).toContain('2026年版')
    expect(text).toContain('旧版')
    const heads = wrapper.findAll('th').map((th) => th.text())
    expect(heads).toContain('カード')
    expect(heads).toContain('契約')
  })

  it('記録が 0 件なら（0件）と空の文言', async () => {
    vi.mocked(axios.get).mockResolvedValueOnce({ data: [] })
    const wrapper = mountComponent()
    await flushPromises()
    expect(wrapper.text()).toContain('変更記録（0件）')
    expect(wrapper.text()).toContain('変更記録はありません')
  })

  it('日付・区分・作成順の降順で並ぶ', async () => {
    vi.mocked(axios.get).mockResolvedValueOnce({
      data: [
        row({ id: 1, player_name: '前の人', phase: 'pre_game' }),
        row({ id: 2, player_name: '後の人', phase: 'post_game' }),
        row({ id: 3, player_name: '翌日の人', effective_on: '2026-04-10' }),
        row({ id: 4, player_name: '同区分で後作成', phase: 'pre_game' }),
      ],
    })
    const wrapper = mountComponent()
    await flushPromises()
    const rows = wrapper.findAll('tbody tr').map((tr) => tr.text())
    const order = ['翌日の人', '後の人', '同区分で後作成', '前の人']
    expect(order.map((n) => rows.findIndex((r) => r.includes(n)))).toEqual([0, 1, 2, 3])
  })

  it('取得に失敗したら取得失敗のアラートを出す', async () => {
    vi.spyOn(console, 'error').mockImplementation(() => {})
    vi.mocked(axios.get).mockRejectedValueOnce(new Error('network'))
    const wrapper = mountComponent()
    await flushPromises()
    expect(wrapper.find('[data-testid="state-error"]').exists()).toBe(true)
  })

  it('消す → 確認（題だけ・destructive）→ DELETE → 取り直し → changed', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: [row()] })
    confirmOpen.mockResolvedValueOnce(true)
    vi.mocked(axios.delete).mockResolvedValueOnce({ data: { message: 'ok', warnings: [] } })
    const wrapper = mountComponent()
    await flushPromises()
    await byLabel(wrapper, '消す')[0].trigger('click')
    await flushPromises()

    expect(confirmOpen).toHaveBeenCalledWith('霊夢 4月9日（試合前）の登録を消す', undefined, {
      destructive: true,
    })
    expect(axios.delete).toHaveBeenCalledWith('/teams/1/team_membership_changes/10')
    expect(axios.get).toHaveBeenCalledTimes(2)
    expect(wrapper.emitted('changed')).toHaveLength(1)
    expect(useSnackbar().message.value).toBe('消しました')
  })

  it('確認でキャンセルなら DELETE も changed も無い', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: [row()] })
    confirmOpen.mockResolvedValueOnce(false)
    const wrapper = mountComponent()
    await flushPromises()
    await byLabel(wrapper, '消す')[0].trigger('click')
    await flushPromises()
    expect(axios.delete).not.toHaveBeenCalled()
    expect(axios.get).toHaveBeenCalledTimes(1)
    expect(wrapper.emitted('changed')).toBeUndefined()
  })

  it('200 で warnings（文字列）を「警告: {文字列}」で出す', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: [row()] })
    confirmOpen.mockResolvedValue(true)
    vi.mocked(axios.delete).mockResolvedValueOnce({ data: { warnings: ['文字列の警告'] } })
    const wrapper = mountComponent()
    await flushPromises()
    await byLabel(wrapper, '消す')[0].trigger('click')
    await flushPromises()
    expect(useSnackbar().message.value).toBe('警告: 文字列の警告')
  })

  it('422 で violations があれば、消した結果の一覧と error を出す。changed は出さない', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: [row()] })
    confirmOpen.mockResolvedValueOnce(true)
    vi.spyOn(console, 'error').mockImplementation(() => {})
    vi.mocked(axios.delete).mockRejectedValueOnce({
      response: {
        status: 422,
        data: {
          error: '消すと規定を外れます',
          violations: [
            {
              date: '2026-05-03',
              phase: 'pre_game',
              kind: 'first_squad_min',
              message: '1軍が 24 人です',
              severity: 'error',
              player_id: null,
            },
          ],
        },
      },
    })
    const wrapper = mountComponent()
    await flushPromises()
    await byLabel(wrapper, '消す')[0].trigger('click')
    await flushPromises()

    const list = wrapper.find('[data-testid="violation-list"]')
    expect(list.exists()).toBe(true)
    expect(list.text()).toContain('消せませんでした。消すと規定を外れる日があります')
    expect(list.text()).toContain('1軍が 24 人です')
    expect(useSnackbar().message.value).toContain('消すと規定を外れます')
    expect(wrapper.emitted('changed')).toBeUndefined()
    expect(axios.get).toHaveBeenCalledTimes(1)
  })

  it('422 で violations が空（後に記録が残る登録）なら、error だけを出し一覧は出さない', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: [row()] })
    confirmOpen.mockResolvedValueOnce(true)
    vi.spyOn(console, 'error').mockImplementation(() => {})
    vi.mocked(axios.delete).mockRejectedValueOnce({
      response: { status: 422, data: { error: '後に記録が残る登録は消せません', violations: [] } },
    })
    const wrapper = mountComponent()
    await flushPromises()
    await byLabel(wrapper, '消す')[0].trigger('click')
    await flushPromises()

    expect(wrapper.find('[data-testid="violation-list"]').exists()).toBe(false)
    expect(useSnackbar().message.value).toBe('後に記録が残る登録は消せません')
    expect(wrapper.emitted('changed')).toBeUndefined()
  })

  it('エラー本文が無い失敗は既定の文言', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: [row()] })
    confirmOpen.mockResolvedValueOnce(true)
    vi.spyOn(console, 'error').mockImplementation(() => {})
    vi.mocked(axios.delete).mockRejectedValueOnce({ response: { status: 500, data: {} } })
    const wrapper = mountComponent()
    await flushPromises()
    await byLabel(wrapper, '消す')[0].trigger('click')
    await flushPromises()
    expect(useSnackbar().message.value).toBe('消せませんでした')
  })

  it('次の消す操作の前に、前の違反の一覧は消える', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: [row()] })
    confirmOpen.mockResolvedValue(true)
    vi.spyOn(console, 'error').mockImplementation(() => {})
    vi.mocked(axios.delete).mockRejectedValueOnce({
      response: {
        status: 422,
        data: {
          error: 'x',
          violations: [
            { date: '2026-05-03', phase: 'pre_game', kind: 'k', message: 'M', severity: 'error' },
          ],
        },
      },
    })
    const wrapper = mountComponent()
    await flushPromises()
    await byLabel(wrapper, '消す')[0].trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="violation-list"]').exists()).toBe(true)
    vi.mocked(axios.delete).mockResolvedValueOnce({ data: { warnings: [] } })
    await byLabel(wrapper, '消す')[0].trigger('click')
    await flushPromises()
    expect(wrapper.find('[data-testid="violation-list"]').exists()).toBe(false)
  })

  it('この日で開くは members・日付・区分で open-at を出す。日程の範囲外の行には出さない', async () => {
    vi.mocked(axios.get).mockResolvedValueOnce({
      data: [
        row({ id: 1, effective_on: '2026-05-03', phase: 'post_game' }),
        row({ id: 2, effective_on: '2026-03-31', player_name: '範囲前' }),
        row({ id: 3, effective_on: '2026-11-01', player_name: '範囲後' }),
      ],
    })
    const wrapper = mountComponent()
    await flushPromises()
    const open = byLabel(wrapper, 'チーム編成で開く')
    expect(open).toHaveLength(1)
    await open[0].trigger('click')
    expect(wrapper.emitted('open-at')![0]).toEqual([
      { tab: 'members', date: '2026-05-03', phase: 'post_game' },
    ])
    // 範囲の端は含む
    expect(byLabel(wrapper, '消す')).toHaveLength(3)
  })
})
