import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest'
import { mount, flushPromises, enableAutoUnmount } from '@vue/test-utils'
import { ref } from 'vue'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import { createPinia } from 'pinia'
import TeamList from '../TeamList.vue'
import { stackedLayout } from '@/components/shared/__tests__/tableLayout'

const push = vi.hoisted(() => vi.fn())
vi.mock('vue-router', () => ({
  useRouter: () => ({ push }),
}))

vi.mock('@/plugins/axios', () => ({
  default: {
    get: vi.fn(),
    delete: vi.fn(),
    defaults: {
      baseURL: '',
      withCredentials: false,
      headers: { common: {} },
    },
    interceptors: {
      request: { use: vi.fn() },
      response: { use: vi.fn() },
    },
  },
}))

const auth = vi.hoisted(() => ({ commissioner: true, canAddTeam: true }))
vi.mock('@/composables/useAuth', () => ({
  useAuth: () => ({
    isCommissioner: ref(auth.commissioner),
    canAddTeam: ref(auth.canAddTeam),
  }),
}))

vi.mock('@/composables/useSnackbar', () => ({
  useSnackbar: () => ({
    showSnackbar: vi.fn(),
  }),
}))

import axios from '@/plugins/axios'

enableAutoUnmount(afterEach)

const vuetify = createVuetify({ components, directives })
const i18n = createI18n({
  legacy: false,
  locale: 'ja',
  messages: {
    ja: {
      settings: {
        rowActions: { edit: '{name}を編集', delete: '{name}を削除' },
      },
      teamList: {
        title: 'チーム一覧',
        addTeam: 'チーム追加',
        noData: 'データなし',
        fetchFailed: '取得失敗',
        deleteSuccess: '削除成功',
        deleteFailed: '削除失敗',
        deleteConfirmTitle: '削除確認',
        deleteConfirmMessage: '削除しますか？',
        headers: {
          id: 'ID',
          name: '名前',
          shortName: '略称',
          teamType: '種別',
          managerName: '監督',
          isActive: '有効',
          lastGameRealDate: '最終実試合日',
          lastGameDate: '最終試合日',
          actions: '操作',
        },
        teamTypes: {
          hachinai: 'ハチナイ',
          normal: '通常',
        },
      },
      actions: {
        cancel: 'キャンセル',
        save: '保存',
      },
    },
  },
})

describe('TeamList', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    vi.mocked(axios.get).mockResolvedValue({ data: [] })
    auth.commissioner = true
    auth.canAddTeam = true
  })

  // Test Basis: permission-redesign §6 PERM-UI-02（チーム一覧がほかのチームへの入口。2026-12-24 に名前のリンクを追加）
  it('チーム名を押すと、そのチームのシーズンを開く', async () => {
    auth.commissioner = false
    vi.mocked(axios.get).mockResolvedValue({
      data: [
        { id: 1, name: '自チーム', short_name: '自', team_type: 'normal', is_active: true },
        { id: 2, name: '他チーム', short_name: '他', team_type: 'normal', is_active: true },
      ],
    })
    const wrapper = mount(TeamList, { global: { plugins: [vuetify, i18n, createPinia()] } })
    await flushPromises()

    const link = wrapper.findAll('tbody a').find((a) => a.text() === '他チーム')
    expect(link?.attributes('href')).toBe('/teams/2/season')
    await link!.trigger('click')
    expect(push).toHaveBeenCalledExactlyOnceWith('/teams/2/season')
  })

  // Test Basis: permission-redesign §6 PERM-UI-02 / §9.1「画面」
  describe('権限の出し分け', () => {
    const rows = [
      { id: 1, name: '自チーム', short_name: '自', team_type: 'normal', is_active: true },
      { id: 2, name: '他チーム', short_name: '他', team_type: 'normal', is_active: true },
    ]
    const mountList = async (data: unknown[]) => {
      vi.mocked(axios.get).mockResolvedValue({ data })
      const wrapper = mount(TeamList, {
        global: {
          plugins: [vuetify, i18n, createPinia()],
          stubs: { ConfirmDialog: true, TeamDialog: true },
        },
      })
      await flushPromises()
      return wrapper
    }
    const labels = (wrapper: Awaited<ReturnType<typeof mountList>>) =>
      wrapper.findAll('button').map((b) => b.attributes('aria-label') ?? b.text())

    it.each([true, false])(
      '一般: 編集と削除は出さず、シーズンとメンバーは全チームに出す（can_add_team=%s）',
      async (canAdd) => {
        auth.commissioner = false
        auth.canAddTeam = canAdd
        const found = labels(await mountList(rows))
        for (const name of ['自チーム', '他チーム']) {
          expect(found).toContain(`${name}のシーズンポータル`)
          expect(found).toContain(`${name}のメンバー編集`)
          expect(found).not.toContain(`${name}を編集`)
          expect(found).not.toContain(`${name}を削除`)
        }
        expect(found.some((l) => l.includes('チーム追加'))).toBe(canAdd)
      },
    )

    // Test Basis: PERM-UI-01（一般はここから他チームへ移る）。ほかの一覧と同じ縦積み（tableCells.ts）
    it('スマホ幅は縦積みにして、行の操作を横スクロールなしで出す', async () => {
      expect(stackedLayout(await mountList(rows))).toEqual({
        mobileBreakpoint: 'sm',
        rows: true,
        roles: {
          id: 'lead',
          name: 'title',
          manager_name: 'sub1',
          team_type: 'sub2',
          actions: 'act',
        },
      })
    })

    it('運営: 追加・編集・削除を出す', async () => {
      const found = labels(await mountList(rows))
      expect(found).toContain('他チームを編集')
      expect(found).toContain('他チームを削除')
      expect(found.some((l) => l.includes('チーム追加'))).toBe(true)
    })

    it.each([true, false])(
      '空の案内文は追加できる人にだけ出す（can_add_team=%s）',
      async (canAdd) => {
        auth.commissioner = false
        auth.canAddTeam = canAdd
        const wrapper = await mountList([])
        expect(wrapper.text()).toContain('チームが登録されていません')
        expect(wrapper.text().includes('「チーム追加」からチームを作成し')).toBe(canAdd)
      },
    )
  })

  it('チーム追加ボタン押下で TeamDialog に isVisible=true が渡る', async () => {
    const wrapper = mount(TeamList, {
      global: {
        plugins: [vuetify, i18n, createPinia()],
        stubs: {
          ConfirmDialog: true,
          TeamDialog: {
            name: 'TeamDialog',
            props: ['isVisible', 'team'],
            emits: ['update:isVisible', 'save'],
            template: '<div class="team-dialog-stub" />',
          },
        },
      },
    })

    await flushPromises()

    const dialog = wrapper.findComponent({ name: 'TeamDialog' })
    expect(dialog.props('isVisible')).toBe(false)

    const addButton = wrapper.findAllComponents({ name: 'VBtn' }).find((candidate) => {
      return candidate.text().includes('チーム追加')
    })

    expect(addButton).toBeDefined()
    await addButton!.trigger('click')
    await flushPromises()

    expect(dialog.props('isVisible')).toBe(true)
  })

  it('TeamDialog の update:isVisible を受けて閉じる', async () => {
    const wrapper = mount(TeamList, {
      global: {
        plugins: [vuetify, i18n, createPinia()],
        stubs: {
          ConfirmDialog: true,
          TeamDialog: {
            name: 'TeamDialog',
            props: ['isVisible', 'team'],
            emits: ['update:isVisible', 'save'],
            template: '<div class="team-dialog-stub" />',
          },
        },
      },
    })

    await flushPromises()

    const addButton = wrapper.findAllComponents({ name: 'VBtn' }).find((candidate) => {
      return candidate.text().includes('チーム追加')
    })

    expect(addButton).toBeDefined()
    await addButton!.trigger('click')
    await flushPromises()

    const dialog = wrapper.findComponent({ name: 'TeamDialog' })
    expect(dialog.props('isVisible')).toBe(true)

    await dialog.vm.$emit('update:isVisible', false)
    await flushPromises()

    expect(dialog.props('isVisible')).toBe(false)
  })

  // 破壊的な操作（削除）は danger-ink、ほかの行操作は link（塗らない）。R 規則の見た目
  it('行の削除ボタンは danger-ink、編集は link で、どちらも塗らない', async () => {
    vi.mocked(axios.get).mockResolvedValue({
      data: [
        {
          id: 1,
          name: '豊玉シャークス',
          short_name: '豊玉',
          team_type: 'normal',
          is_active: true,
          director: { name: '依田監督' },
        },
      ],
    })
    const wrapper = mount(TeamList, {
      global: {
        plugins: [vuetify, i18n, createPinia()],
        stubs: { ConfirmDialog: true, TeamDialog: true },
      },
    })
    await flushPromises()

    const button = (label: string) =>
      wrapper.findAllComponents({ name: 'VBtn' }).find((b) => b.attributes('aria-label') === label)
    const del = button('豊玉シャークスを削除')
    expect(del).toBeDefined()
    expect(del!.props('color')).toBe('danger-ink')
    expect(del!.props('variant')).toBe('text')
    const edit = button('豊玉シャークスを編集')
    expect(edit).toBeDefined()
    expect(edit!.props('color')).toBe('link')
    expect(edit!.props('variant')).toBe('text')
  })
})
