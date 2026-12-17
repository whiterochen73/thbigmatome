import { beforeEach, describe, expect, it, vi } from 'vitest'
import { flushPromises, mount } from '@vue/test-utils'
import { createI18n } from 'vue-i18n'
import PromotionHistoryTab from '../PromotionHistoryTab.vue'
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

import ViolationList from '../ViolationList.vue'
const realViolationList = ViolationList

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
      asyncState: { error: '読み込みに失敗しました。', retry: '再読み込み' },
      promotionHistory: {
        ...realJa.promotionHistory,
        noHistory: '履歴なし',
        fetchFailed: '履歴の取得に失敗',
        promote: '昇格',
        demote: '降格',
        headers: { date: '日付', player: '選手', type: '区分' },
      },
    },
  },
})

const confirmOpen = vi.fn()

function mountComponent(props = {}) {
  return mount(PromotionHistoryTab, {
    props: {
      teamId: 1,
      seasonId: 2,
      seasonStart: '2026-04-01',
      seasonEnd: '2026-10-31',
      ...props,
    },
    global: {
      plugins: [i18n],
      stubs: {
        ConfirmDialog: {
          methods: { open: (...args: unknown[]) => confirmOpen(...args) },
          template: '<div />',
        },
        ViolationList: realViolationList,
        RowIconButton: {
          props: { icon: String, label: String, danger: Boolean },
          template:
            '<button :aria-label="label" :data-icon="icon" :data-danger="String(!!danger)" />',
        },
        VProgressCircular: true,
        VTable: { template: '<table><slot /></table>' },
        VChip: {
          name: 'VChip',
          props: ['color', 'variant', 'prependIcon'],
          template: '<span><slot /></span>',
        },
        PlayerNameLink: {
          props: ['playerName'],
          template: '<span>{{ playerName }}</span>',
        },
      },
    },
  })
}

describe('PromotionHistoryTab', () => {
  beforeEach(() => {
    vi.clearAllMocks()
  })

  it('seasonId=nullではfetchせず履歴なしを表示する', async () => {
    const wrapper = mountComponent({ seasonId: null })
    await flushPromises()

    expect(axios.get).not.toHaveBeenCalled()
    expect(wrapper.text()).toContain('履歴なし')
  })

  it('昇格/降格履歴を日付降順で表示する', async () => {
    vi.mocked(axios.get).mockResolvedValueOnce({
      data: {
        changes: [
          { type: 'promote', player_id: 1, player_name: '霊夢', number: '1', date: '2026-04-01' },
          { type: 'demote', player_id: 2, player_name: '魔理沙', number: '2', date: '2026-04-03' },
        ],
      },
    })
    const wrapper = mountComponent()
    await flushPromises()

    expect(axios.get).toHaveBeenCalledWith('/teams/1/roster_changes', { params: { season_id: 2 } })
    const text = wrapper.text()
    expect(text.indexOf('魔理沙')).toBeLessThan(text.indexOf('霊夢'))
    expect(text).toContain('昇格')
    expect(text).toContain('降格')
  })

  // Test Basis: thbig-dugout-visual-stage5-mapping.md §7 b1-26
  it('昇格と降格の履歴チップは区分色と矢印を使う', async () => {
    vi.mocked(axios.get).mockResolvedValueOnce({
      data: {
        changes: [
          { type: 'promote', player_id: 1, player_name: '霊夢', number: '1', date: '2026-04-01' },
          { type: 'demote', player_id: 2, player_name: '魔理沙', number: '2', date: '2026-04-02' },
        ],
      },
    })
    const wrapper = mountComponent()
    await flushPromises()
    const chips = wrapper.findAllComponents({ name: 'VChip' })
    expect(chips.map((chip) => chip.props('color'))).toEqual(['state-neutral', 'zone-game'])
    expect(chips.map((chip) => chip.props('variant'))).toEqual(['flat', 'flat'])
    expect(chips.map((chip) => chip.props('prependIcon'))).toEqual([
      'mdi-arrow-down',
      'mdi-arrow-up',
    ])
  })

  it('日付をmonth/day形式で表示する', async () => {
    vi.mocked(axios.get).mockResolvedValueOnce({
      data: {
        changes: [
          { type: 'promote', player_id: 1, player_name: '霊夢', number: '1', date: '2026-04-09' },
        ],
      },
    })
    const wrapper = mountComponent()
    await flushPromises()

    expect(wrapper.text()).toContain('4月9日')
  })

  it('seasonId変更で再fetchする', async () => {
    vi.mocked(axios.get).mockResolvedValue({ data: { changes: [] } })
    const wrapper = mountComponent({ seasonId: 2 })
    await flushPromises()

    await wrapper.setProps({ seasonId: 3 })
    await flushPromises()

    expect(axios.get).toHaveBeenCalledTimes(2)
    expect(axios.get).toHaveBeenLastCalledWith('/teams/1/roster_changes', {
      params: { season_id: 3 },
    })
  })

  // Test Basis: thbig-dugout-ui-unification-design.md §2.7（失敗はページ内のアラート＋「再読み込み」。空を出さない）
  it('APIエラー時はクラッシュせず、取得失敗のアラートと再読み込みを出す（履歴なしの空状態は出さない）', async () => {
    vi.mocked(axios.get).mockRejectedValueOnce(new Error('network'))
    const wrapper = mountComponent()
    await flushPromises()

    expect(wrapper.find('[data-testid="state-error"]').text()).toContain('履歴の取得に失敗')
    expect(wrapper.find('[data-testid="state-empty"]').exists()).toBe(false)
    expect(wrapper.text()).not.toContain('履歴なし')
  })

  it('再読み込みを押すと取り直し、取れたら履歴を出す', async () => {
    vi.mocked(axios.get).mockRejectedValueOnce(new Error('network'))
    const wrapper = mountComponent()
    await flushPromises()
    vi.mocked(axios.get).mockResolvedValueOnce({
      data: {
        changes: [
          { type: 'promote', player_id: 1, player_name: '霊夢', number: '1', date: '2026-04-09' },
        ],
      },
    })
    await wrapper.find('[data-testid="state-retry"]').trigger('click')
    await flushPromises()

    expect(axios.get).toHaveBeenCalledTimes(2)
    expect(wrapper.find('[data-testid="state-error"]').exists()).toBe(false)
    expect(wrapper.text()).toContain('霊夢')
  })

  it('読み込み中は空状態を出さずスケルトンを出す', async () => {
    vi.mocked(axios.get).mockReturnValueOnce(new Promise(() => {}))
    const wrapper = mountComponent()
    await flushPromises()

    expect(wrapper.find('[data-testid="state-loading"]').exists()).toBe(true)
    expect(wrapper.find('[data-testid="state-empty"]').exists()).toBe(false)
  })

  // --- RC-S-3 / RC-UI-01 ---
  describe('RC-UI-01 履歴の訂正', () => {
    const row = (over: Record<string, unknown> = {}) => ({
      id: 10,
      team_membership_id: 5,
      type: 'demote',
      player_id: 1,
      player_name: '霊夢',
      number: '1',
      date: '2026-04-09',
      phase: 'pre_game',
      release_change_id: null,
      ...over,
    })
    const buttons = (wrapper: ReturnType<typeof mountComponent>) =>
      wrapper.findAll('button[aria-label]')
    const byLabel = (wrapper: ReturnType<typeof mountComponent>, part: string) =>
      buttons(wrapper).filter((b) => b.attributes('aria-label')!.includes(part))

    beforeEach(() => {
      vi.mocked(axios.delete).mockReset()
      confirmOpen.mockReset()
    })

    it('各行に区分（試合前・試合中・試合後）が出る', async () => {
      vi.mocked(axios.get).mockResolvedValueOnce({
        data: {
          changes: [
            row({ id: 1, phase: 'pre_game' }),
            row({ id: 2, phase: 'in_game', player_name: '魔理沙' }),
            row({ id: 3, phase: 'post_game', player_name: '咲夜' }),
          ],
        },
      })
      const wrapper = mountComponent()
      await flushPromises()
      const text = wrapper.text()
      expect(text).toContain('試合前')
      expect(text).toContain('試合中')
      expect(text).toContain('試合後')
    })

    it('同じ日付の行は区分の降順（試合後が上）で並ぶ。日付が先', async () => {
      vi.mocked(axios.get).mockResolvedValueOnce({
        data: {
          changes: [
            row({ id: 1, phase: 'pre_game', player_name: '前の人' }),
            row({ id: 3, phase: 'post_game', player_name: '後の人' }),
            row({ id: 2, phase: 'in_game', player_name: '中の人' }),
            row({ id: 4, date: '2026-04-10', phase: 'pre_game', player_name: '翌日の人' }),
          ],
        },
      })
      const wrapper = mountComponent()
      await flushPromises()
      const names = wrapper.findAll('tbody tr').map((tr) => tr.text())
      const order = ['翌日の人', '後の人', '中の人', '前の人']
      const idx = order.map((n) => names.findIndex((t) => t.includes(n)))
      expect(idx).toEqual([0, 1, 2, 3])
    })

    it('同じ日付・同じ区分では API の順の降順（後に作った行が上）', async () => {
      vi.mocked(axios.get).mockResolvedValueOnce({
        data: {
          changes: [row({ id: 1, player_name: '先の人' }), row({ id: 2, player_name: '後の人' })],
        },
      })
      const wrapper = mountComponent()
      await flushPromises()
      const rows = wrapper.findAll('tbody tr')
      expect(rows[0].text()).toContain('後の人')
      expect(rows[1].text()).toContain('先の人')
    })

    it('消すを押して確認で OK → DELETE を呼び、取り直し、changed を出す。確認は題だけ・destructive', async () => {
      vi.mocked(axios.get).mockResolvedValue({ data: { changes: [row()] } })
      confirmOpen.mockResolvedValueOnce(true)
      vi.mocked(axios.delete).mockResolvedValueOnce({ data: { message: 'ok', warnings: [] } })
      const wrapper = mountComponent()
      await flushPromises()
      await byLabel(wrapper, '消す')[0].trigger('click')
      await flushPromises()

      expect(confirmOpen).toHaveBeenCalledWith('霊夢 4月9日（試合前）の降格を消す', undefined, {
        destructive: true,
      })
      expect(axios.delete).toHaveBeenCalledWith('/teams/1/roster_entries/10')
      expect(axios.get).toHaveBeenCalledTimes(2)
      expect(wrapper.emitted('changed')).toHaveLength(1)
      expect(useSnackbar().message.value).toBe('消しました')
    })

    it('確認でキャンセル → DELETE を呼ばない・changed も出さない', async () => {
      vi.mocked(axios.get).mockResolvedValue({ data: { changes: [row()] } })
      confirmOpen.mockResolvedValueOnce(false)
      const wrapper = mountComponent()
      await flushPromises()
      await byLabel(wrapper, '消す')[0].trigger('click')
      await flushPromises()

      expect(axios.delete).not.toHaveBeenCalled()
      expect(axios.get).toHaveBeenCalledTimes(1)
      expect(wrapper.emitted('changed')).toBeUndefined()
    })

    it('200 の warnings（ハッシュ）は「警告: {message}」、文字列はそのまま出す', async () => {
      vi.mocked(axios.get).mockResolvedValue({ data: { changes: [row()] } })
      confirmOpen.mockResolvedValue(true)
      const { message } = useSnackbar()

      vi.mocked(axios.delete).mockResolvedValueOnce({
        data: { warnings: [{ type: 'x', message: '5/12 に 1軍が 24 人です' }] },
      })
      const wrapper = mountComponent()
      await flushPromises()
      await byLabel(wrapper, '消す')[0].trigger('click')
      await flushPromises()
      expect(message.value).toBe('警告: 5/12 に 1軍が 24 人です')

      vi.mocked(axios.delete).mockResolvedValueOnce({ data: { warnings: ['文字列の警告'] } })
      await byLabel(wrapper, '消す')[0].trigger('click')
      await flushPromises()
      expect(message.value).toBe('警告: 文字列の警告')
    })

    it('422 で violations があれば、題が「消せませんでした…」の一覧を出し、error をスナックバーに出す。changed は出さない', async () => {
      vi.mocked(axios.get).mockResolvedValue({ data: { changes: [row()] } })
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
    })

    it('422 で violations が空なら一覧は出さず、スナックバーだけ', async () => {
      vi.mocked(axios.get).mockResolvedValue({ data: { changes: [row()] } })
      confirmOpen.mockResolvedValueOnce(true)
      vi.spyOn(console, 'error').mockImplementation(() => {})
      vi.mocked(axios.delete).mockRejectedValueOnce({
        response: { status: 422, data: { error: '放出と同時の記録です', violations: [] } },
      })
      const wrapper = mountComponent()
      await flushPromises()
      await byLabel(wrapper, '消す')[0].trigger('click')
      await flushPromises()

      expect(wrapper.find('[data-testid="violation-list"]').exists()).toBe(false)
      expect(useSnackbar().message.value).toContain('放出と同時の記録です')
    })

    it('次の消す操作の前に、前の違反の一覧は消える', async () => {
      vi.mocked(axios.get).mockResolvedValue({ data: { changes: [row()] } })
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

    it('release_change_id のある行: 消すが無く、種別は「放出」、開くは「チーム編成で開く」で members', async () => {
      vi.mocked(axios.get).mockResolvedValueOnce({
        data: { changes: [row({ release_change_id: 77, phase: 'post_game' })] },
      })
      const wrapper = mountComponent()
      await flushPromises()

      expect(byLabel(wrapper, '消す')).toHaveLength(0)
      expect(wrapper.text()).toContain('放出')
      expect(wrapper.text()).not.toContain('降格')
      const open = buttons(wrapper).filter((b) =>
        b.attributes('aria-label')!.includes('チーム編成で開く'),
      )
      expect(open).toHaveLength(1)
      await open[0].trigger('click')
      expect(wrapper.emitted('open-at')![0]).toEqual([
        { tab: 'members', date: '2026-04-09', phase: 'post_game' },
      ])
    })

    it('通常の行: 消すがあり（danger）、この日で開くは roster で出る', async () => {
      vi.mocked(axios.get).mockResolvedValueOnce({
        data: { changes: [row({ phase: 'in_game' })] },
      })
      const wrapper = mountComponent()
      await flushPromises()

      const del = byLabel(wrapper, '消す')
      expect(del).toHaveLength(1)
      expect(del[0].attributes('data-danger')).toBe('true')
      expect(del[0].attributes('data-icon')).toBe('mdi-delete-outline')
      expect(del[0].attributes('aria-label')).toBe('霊夢の4月9日の降格を消す')
      const open = byLabel(wrapper, 'ロスターで開く')
      expect(open[0].attributes('aria-label')).toBe('霊夢の4月9日をロスターで開く')
      expect(open[0].attributes('data-icon')).toBe('mdi-calendar-arrow-right')
      await open[0].trigger('click')
      expect(wrapper.emitted('open-at')![0]).toEqual([
        { tab: 'roster', date: '2026-04-09', phase: 'in_game' },
      ])
    })

    it('日程の範囲外の行には、この日で開くが出ない（境界の日は出る）。消すは出る', async () => {
      vi.mocked(axios.get).mockResolvedValueOnce({
        data: {
          changes: [
            row({ id: 1, date: '2026-03-31', player_name: '前' }),
            row({ id: 2, date: '2026-04-01', player_name: '始' }),
            row({ id: 3, date: '2026-10-31', player_name: '終' }),
            row({ id: 4, date: '2026-11-01', player_name: '後' }),
          ],
        },
      })
      const wrapper = mountComponent()
      await flushPromises()

      const opened = buttons(wrapper)
        .filter((b) => b.attributes('aria-label')!.includes('で開く'))
        .map((b) => b.attributes('aria-label'))
      expect(opened.join()).toContain('始')
      expect(opened.join()).toContain('終')
      expect(opened.join()).not.toContain('前の')
      expect(opened.join()).not.toContain('後の')
      expect(byLabel(wrapper, '消す')).toHaveLength(4)
    })
  })
})
