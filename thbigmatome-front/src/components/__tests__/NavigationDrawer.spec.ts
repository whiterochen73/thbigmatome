import { describe, it, expect, vi } from 'vitest'
import { mount } from '@vue/test-utils'
import { h } from 'vue'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import NavigationDrawer from '../NavigationDrawer.vue'

const auth = vi.hoisted(() => ({ commissioner: false }))
vi.mock('@/composables/useAuth', async () => {
  const { ref } = await import('vue')
  return { useAuth: () => ({ isCommissioner: ref(auth.commissioner) }) }
})

const vuetify = createVuetify({ components, directives })

const mountDrawer = (commissioner: boolean) => {
  auth.commissioner = commissioner
  return mount(
    {
      render: () =>
        h(components.VLayout, () => [h(NavigationDrawer, { modelValue: true, rail: false })]),
    },
    { global: { plugins: [vuetify], stubs: { RouterLink: true } } },
  )
}
const titles = (wrapper: ReturnType<typeof mountDrawer>) =>
  wrapper.findAllComponents(components.VListItem).map((i) => i.props('title'))
const headings = (wrapper: ReturnType<typeof mountDrawer>) =>
  wrapper.findAllComponents(components.VListSubheader).map((s) => s.text())

// Test Basis: permission-redesign §6 PERM-UI-01
describe('NavigationDrawer のチーム一覧', () => {
  it('一般: ホームの直下に出し、見出しは足さない', () => {
    const wrapper = mountDrawer(false)
    const found = titles(wrapper)
    expect(found.indexOf('チーム一覧')).toBe(found.indexOf('ホーム') + 1)
    expect(found.filter((t) => t === 'チーム一覧')).toHaveLength(1)
    expect(headings(wrapper)).toEqual(['選手', '外部リンク'])
  })

  it('運営: 「管理」の中に 1 つだけ', () => {
    const wrapper = mountDrawer(true)
    const found = titles(wrapper)
    expect(found.filter((t) => t === 'チーム一覧')).toHaveLength(1)
    expect(found.indexOf('チーム一覧')).toBeGreaterThan(found.indexOf('ダッシュボード'))
    expect(headings(wrapper)).toEqual(['選手', '管理', '外部リンク'])
  })
})
