import { describe, it, expect, afterEach } from 'vitest'
import { mount, type VueWrapper } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import TeamSelect from '../TeamSelect.vue'
import type { Team } from '@/types/team'

const vuetify = createVuetify({ components, directives })

const base = { is_active: true, has_season: true, team_type: 'normal' as const }
const teams: Team[] = [
  { ...base, id: 1, name: '豊玉シャークス', short_name: '豊玉', director: { id: 10, name: '甲山一郎', role: 'director' } },
  { ...base, id: 2, name: '若尊バレーナ', short_name: '若尊', director: { id: 11, name: '乙川次郎', role: 'director' } },
  { ...base, id: 3, name: '無監督ズ', short_name: '無監' },
  { ...base, id: 4, name: '紅魔館レッズ', short_name: 'スカ', director: { id: 12, name: '丙野三郎', role: 'director' } },
]

const mounted: VueWrapper[] = []

afterEach(() => {
  mounted.splice(0).forEach((w) => w.unmount())
  document.body.innerHTML = ''
})

function mountSelect(props: Record<string, unknown> = {}) {
  const wrapper = mount(TeamSelect, {
    props: { teams, modelValue: null, ...props },
    global: { plugins: [vuetify] },
    attachTo: document.body,
  })
  mounted.push(wrapper)
  return wrapper
}

describe('TeamSelect', () => {
  it('既定は v-select で略称/正式名のみ表示（監督名は出さない）', () => {
    const w = mountSelect({ modelValue: 1 })
    expect(w.findComponent({ name: 'VSelect' }).exists()).toBe(true)
    expect(w.findComponent({ name: 'VAutocomplete' }).exists()).toBe(false)
    expect(w.text()).toContain('豊玉シャークス')
    expect(w.text()).not.toContain('甲山一郎')
  })

  it('既定 + short_name は略称のまま', () => {
    const w = mountSelect({ modelValue: 1, displayNameType: 'short_name' })
    expect(w.text()).toContain('豊玉')
    expect(w.text()).not.toContain('豊玉シャークス')
  })

  it('showDirector で選択後の表示が「正式名（監督名）」になる', () => {
    const w = mountSelect({ modelValue: 1, showDirector: true })
    expect(w.findComponent({ name: 'VAutocomplete' }).exists()).toBe(true)
    expect(w.text()).toContain('豊玉シャークス（甲山一郎）')
  })

  it('監督がいないチームは正式名だけ', () => {
    const w = mountSelect({ modelValue: 3, showDirector: true })
    expect(w.text()).toContain('無監督ズ')
    expect(w.text()).not.toContain('無監督ズ（')
  })

  async function visibleTitles(w: ReturnType<typeof mountSelect>, query: string) {
    const input = w.find('input')
    await input.trigger('focus')
    await w.find('.v-field').trigger('mousedown')
    await input.setValue(query)
    await new Promise((r) => setTimeout(r, 100))
    return Array.from(document.body.querySelectorAll('.v-overlay__content .v-list-item-title')).map((e) => e.textContent)
  }

  it('選択肢が「正式名（監督名）」で、監督名で絞り込める', async () => {
    const w = mountSelect({ showDirector: true })
    const titles = await visibleTitles(w, '乙川')
    expect(titles).toEqual(['若尊バレーナ（乙川次郎）'])
  })

  it('略称で絞り込める', async () => {
    const w = mountSelect({ showDirector: true })
    // 'スカ' は正式名・監督名のどちらにも含まれない（略称だけが一致する）
    const titles = await visibleTitles(w, 'スカ')
    expect(titles).toEqual(['紅魔館レッズ（丙野三郎）'])
  })

  it('正式名で絞り込め、監督なしチームは正式名だけ表示', async () => {
    const w = mountSelect({ showDirector: true })
    // '督ズ' は略称（無監）にも監督名にも含まれない（正式名だけが一致する）
    const titles = await visibleTitles(w, '督ズ')
    expect(titles).toEqual(['無監督ズ'])
  })
})
