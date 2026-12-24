import { beforeEach, describe, expect, it, vi } from 'vitest'
import { flushPromises, mount } from '@vue/test-utils'
import { createI18n } from 'vue-i18n'
import { createPinia } from 'pinia'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import TeamDialog from '../TeamDialog.vue'

vi.mock('@/plugins/axios', () => ({
  default: {
    get: vi.fn(),
    post: vi.fn(),
    patch: vi.fn(),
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

const { showSnackbar, refreshUserState, auth } = vi.hoisted(() => ({
  showSnackbar: vi.fn(),
  refreshUserState: vi.fn(),
  auth: { commissioner: true },
}))
vi.mock('@/composables/useSnackbar', () => ({
  useSnackbar: () => ({ showSnackbar }),
}))
vi.mock('@/composables/useAuth', async () => {
  const { ref } = await import('vue')
  return {
    useAuth: () => ({ isCommissioner: ref(auth.commissioner), refreshUserState }),
  }
})

import axios from '@/plugins/axios'

const vuetify = createVuetify({ components, directives })
const i18n = createI18n({
  legacy: false,
  locale: 'ja',
  messages: {
    ja: {
      actions: {
        cancel: 'キャンセル',
        save: '保存',
      },
      validation: {
        required: '必須です',
      },
      teamDialog: {
        title: {
          add: 'チーム追加',
          edit: 'チーム編集',
        },
        form: {
          name: '名前',
          shortName: '略称',
          director: '監督',
          teamType: '種別',
          teamTypeNormal: '通常',
          teamTypeHachinai: 'ハチナイ',
          teamTypeReadonly: '変更できません',
          isActive: '有効',
          directorAtCapacity: '上限到達',
        },
        notifications: {
          fetchManagersFailed: '監督一覧取得失敗',
          addSuccess: '追加成功',
          updateSuccess: '更新成功',
          saveFailed: '保存失敗',
          saveFailedWithErrors: '保存失敗: {errors}',
        },
      },
    },
  },
})

describe('TeamDialog', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    auth.commissioner = true
    vi.mocked(axios.get).mockResolvedValue({
      data: {
        data: [
          {
            id: 1,
            name: '監督1',
            role: 'director',
            teams: [],
            active_director_team_count: 0,
          },
        ],
        meta: {
          total_count: 1,
          per_page: 1,
          current_page: 1,
          total_pages: 1,
        },
      },
    })
  })

  it('opens with all managers requested every time', async () => {
    const wrapper = mount(TeamDialog, {
      props: {
        isVisible: false,
        team: null,
        'onUpdate:isVisible': () => {},
      },
      global: {
        plugins: [vuetify, i18n, createPinia()],
      },
    })

    await wrapper.setProps({ isVisible: true })
    await flushPromises()

    expect(axios.get).toHaveBeenCalledWith('/managers', { params: { unpaginated: true } })

    vi.mocked(axios.get).mockClear()

    await wrapper.setProps({ isVisible: false })
    await wrapper.setProps({ isVisible: true })
    await flushPromises()

    expect(axios.get).toHaveBeenCalledTimes(1)
    expect(axios.get).toHaveBeenCalledWith('/managers', { params: { unpaginated: true } })
  })

  // Test Basis: permission-redesign §6 PERM-UI-03・「追加の後」 / §5.2
  describe('権限の出し分け', () => {
    const open = async (team: unknown = null) => {
      const wrapper = mount(TeamDialog, {
        props: { isVisible: false, team: team as never, 'onUpdate:isVisible': () => {} },
        global: { plugins: [vuetify, i18n, createPinia()] },
      })
      await wrapper.setProps({ isVisible: true })
      await flushPromises()
      return wrapper
    }
    const submit = async (wrapper: Awaited<ReturnType<typeof open>>) => {
      wrapper.findAllComponents(components.VTextField)[0]!.vm.$emit('update:modelValue', '新球団')
      await flushPromises()
      const save = wrapper.findAllComponents(components.VBtn).find((b) => b.text() === '保存')!
      await save.trigger('click')
      await flushPromises()
    }

    it('一般: 監督と稼働中の欄を出さず、監督一覧も読まない', async () => {
      auth.commissioner = false
      const wrapper = await open()
      expect(wrapper.findAllComponents(components.VAutocomplete)).toHaveLength(0)
      expect(wrapper.findAllComponents(components.VCheckbox)).toHaveLength(0)
      expect(axios.get).not.toHaveBeenCalled()
    })

    it('運営: 監督と稼働中の欄を出す', async () => {
      const wrapper = await open()
      expect(wrapper.findAllComponents(components.VAutocomplete)).toHaveLength(1)
      expect(wrapper.findAllComponents(components.VCheckbox)).toHaveLength(1)
    })

    it('一般の追加: 名前・短縮名・種別だけを送り、取り直してから save を出す', async () => {
      auth.commissioner = false
      vi.mocked(axios.post).mockResolvedValue({ data: {} })
      const order: string[] = []
      refreshUserState.mockImplementation(async () => {
        order.push('refresh')
      })
      const wrapper = await open()
      await submit(wrapper)
      order.push(...(wrapper.emitted('save') ?? []).map(() => 'save'))
      expect(axios.post).toHaveBeenCalledWith('/teams', {
        team: { name: '新球団', short_name: '', team_type: 'normal' },
      })
      expect(order).toEqual(['refresh', 'save'])
    })

    it('追加に失敗したら（422 の errors 配列）、文言を出して取り直さない', async () => {
      auth.commissioner = false
      vi.spyOn(console, 'error').mockImplementation(() => {})
      vi.mocked(axios.post).mockRejectedValueOnce({
        response: { data: { errors: ['稼働中のチームは2つまでです'] } },
      })
      const wrapper = await open()
      await submit(wrapper)
      expect(showSnackbar).toHaveBeenCalledWith('保存失敗: 稼働中のチームは2つまでです', 'error')
      expect(refreshUserState).not.toHaveBeenCalled()
      expect(wrapper.emitted('save')).toBeUndefined()
    })

    // Test Basis: docs/api-endpoints.md PATCH /teams/:id の 422（監督の他チームと選手が重なる時も errors 配列）
    it('運営の編集で断られたら、サーバーの理由を出して閉じない', async () => {
      vi.spyOn(console, 'error').mockImplementation(() => {})
      const reason = '監督を変更できません。新しい監督のほかのチームと選手が重複しています'
      vi.mocked(axios.patch).mockRejectedValueOnce({ response: { data: { errors: [reason] } } })
      const wrapper = await open({
        id: 3,
        name: '旧名',
        short_name: '旧',
        is_active: true,
        team_type: 'normal',
        director: { id: 1 },
      })
      await submit(wrapper)
      expect(showSnackbar).toHaveBeenCalledWith(`保存失敗: ${reason}`, 'error')
      expect(wrapper.emitted('save')).toBeUndefined()
    })

    it('運営の編集: 取り直さない（追加の後だけ）', async () => {
      vi.mocked(axios.patch).mockResolvedValue({ data: {} })
      const wrapper = await open({
        id: 3,
        name: '旧名',
        short_name: '旧',
        is_active: true,
        team_type: 'normal',
        director: { id: 1 },
      })
      await submit(wrapper)
      expect(axios.patch).toHaveBeenCalled()
      expect(refreshUserState).not.toHaveBeenCalled()
    })
  })

  // Test Basis: development-procedure.md §4.3 の観点「誤操作・連打」 / permission-redesign §5.2（上限 2・削除は運営だけ）
  describe('二重送信', () => {
    const existing = {
      id: 3,
      name: '旧名',
      short_name: '旧',
      is_active: true,
      team_type: 'normal',
      director: { id: 1 },
    }
    const open = async (team: unknown) => {
      const wrapper = mount(TeamDialog, {
        props: { isVisible: false, team: team as never, 'onUpdate:isVisible': () => {} },
        global: { plugins: [vuetify, i18n, createPinia()] },
      })
      await wrapper.setProps({ isVisible: true })
      await flushPromises()
      if (!team) {
        wrapper.findAllComponents(components.VTextField)[0]!.vm.$emit('update:modelValue', '新球団')
        await flushPromises()
      }
      return wrapper
    }
    const saveButton = (wrapper: Awaited<ReturnType<typeof open>>) =>
      wrapper.findAllComponents(components.VBtn).find((b) => b.text() === '保存')!
    const click = async (wrapper: Awaited<ReturnType<typeof open>>) => {
      await saveButton(wrapper).trigger('click')
      await flushPromises()
    }

    it.each([
      ['追加（POST）', null, 'post' as const],
      ['編集（PATCH）', existing, 'patch' as const],
    ])('%s: 応答を待つ間は押せず、連打しても 1 回', async (_label, team, method) => {
      let resolve!: (value: unknown) => void
      vi.mocked(axios[method]).mockReturnValue(new Promise((r) => (resolve = r)) as never)
      const wrapper = await open(team)
      await click(wrapper)
      await click(wrapper)
      await click(wrapper)
      expect(axios[method]).toHaveBeenCalledTimes(1)
      expect(saveButton(wrapper).props('loading')).toBe(true)
      expect(saveButton(wrapper).props('disabled')).toBe(true)

      // 成功の後、閉じ切るまでの間も送り直さない
      resolve({ data: {} })
      await flushPromises()
      await click(wrapper)
      expect(axios[method]).toHaveBeenCalledTimes(1)

      // 開き直せば押せる
      await wrapper.setProps({ isVisible: false })
      await wrapper.setProps({ isVisible: true })
      await flushPromises()
      expect(saveButton(wrapper).props('loading')).toBe(false)
    })

    it.each([
      ['追加（POST）', null, 'post' as const],
      ['編集（PATCH）', existing, 'patch' as const],
    ])('%s: 失敗したら押せる状態へ戻り、送り直せる', async (_label, team, method) => {
      vi.spyOn(console, 'error').mockImplementation(() => {})
      vi.mocked(axios[method])
        .mockRejectedValueOnce(new Error('network'))
        .mockResolvedValueOnce({ data: {} })
      const wrapper = await open(team)
      await click(wrapper)
      expect(saveButton(wrapper).props('loading')).toBe(false)
      expect(saveButton(wrapper).props('disabled')).toBe(false)
      await click(wrapper)
      expect(axios[method]).toHaveBeenCalledTimes(2)
      expect(wrapper.emitted('save')).toHaveLength(1)
    })
  })
})
