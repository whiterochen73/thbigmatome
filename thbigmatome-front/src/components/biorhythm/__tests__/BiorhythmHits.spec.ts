import { describe, it, expect } from 'vitest'
import { mount } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import ja from '@/locales/ja.json'
import BiorhythmHits from '../BiorhythmHits.vue'
import BiorhythmTerm from '../BiorhythmTerm.vue'
import type { BiorhythmPlayer } from '@/types/biorhythmDisplay'

// Test Basis: context/thbig-dugout-biorhythm-display-design.md §5.4（該当選手がいない日は選手の欄そのものを出さない）・§5.3（効果の文言のまま。有利・不利の印や説明は出さない）・
//   裁定 AMB-39（リリーホワイトとリリーブラックは別々に出す）・§7 冒頭（2026-12-15 Operator: 該当はカードの全員・1 軍 2 軍の印は無い・既定の効果は出さない）
const i18n = createI18n({ legacy: false, locale: 'ja', messages: { ja } })
const plugins = [createVuetify({ components, directives }), i18n]

const hit = (id: number, name: string, effect: string | null): BiorhythmPlayer => ({
  player_id: id,
  player_name: name,
  terms: ['清明'],
  effect,
})

describe('BiorhythmHits', () => {
  it('該当 0 人（空・未指定）は欄そのものを出さない', () => {
    expect(
      mount(BiorhythmHits, { props: { hits: [] }, global: { plugins } })
        .find('[data-testid="bio-hits"]')
        .exists(),
    ).toBe(false)
    expect(
      mount(BiorhythmHits, { props: {}, global: { plugins } })
        .find('[data-testid="bio-hits"]')
        .exists(),
    ).toBe(false)
  })

  it('選手名と効果を 1 人 1 項目で出す。リリーホワイトとリリーブラックは別々', () => {
    const w = mount(BiorhythmHits, {
      props: {
        hits: [hit(1, 'リリーホワイト', null), hit(2, 'リリーブラック', null)],
      },
      global: { plugins },
    })
    const items = w.findAll('[data-testid="bio-hit"]')
    expect(items).toHaveLength(2)
    expect(items[0].text()).toContain('リリーホワイト')
    expect(items[1].text()).toContain('リリーブラック')
  })

  it('隠岐奈の効果は「ホームラン」の文言のまま出し、有利・不利の語や説明を足さない', () => {
    const w = mount(BiorhythmHits, {
      props: { hits: [hit(3, '摩多羅 隠岐奈', 'ホームラン')] },
      global: { plugins },
    })
    expect(w.find('[data-testid="bio-effect"]').text()).toBe('ホームラン')
    expect(w.text()).not.toMatch(/有利|不利|被弾|21\.0/)
  })

  it('効果が無い選手は名前だけ。「1の球」「5の球」は出さない', () => {
    const w = mount(BiorhythmHits, {
      props: { hits: [hit(1, 'リリーホワイト', null), hit(2, 'チルノ', 'ホームラン(HR9)')] },
      global: { plugins },
    })
    const items = w.findAll('[data-testid="bio-hit"]')
    expect(items[0].find('[data-testid="bio-effect"]').exists()).toBe(false)
    expect(items[1].find('[data-testid="bio-effect"]').text()).toBe('ホームラン(HR9)')
    expect(w.text()).not.toMatch(/1の球|5の球/)
  })

  it('並びは渡された順のまま。1 軍・2 軍の印は出さない。同じ選手の版違いの行も別々に出る', () => {
    const w = mount(BiorhythmHits, {
      props: {
        hits: [hit(2, 'ラルバ', 'ホームラン'), hit(1, 'チルノ', null), hit(2, 'ラルバ', '2H9a')],
      },
      global: { plugins },
    })
    const items = w.findAll('[data-testid="bio-hit"]')
    expect(items.map((e) => e.find('[data-testid="bio-name"]').text())).toEqual([
      'ラルバ',
      'チルノ',
      'ラルバ',
    ])
    expect(w.find('[data-testid="bio-squad"]').exists()).toBe(false)
  })
})

describe('BiorhythmTerm', () => {
  it('名前を「・」でつないで出す。空なら出さない', () => {
    const w = mount(BiorhythmTerm, { props: { names: ['清明', '春の土用'] }, global: { plugins } })
    expect(w.find('[data-testid="bio-term"]').text()).toBe('清明・春の土用')
    expect(
      mount(BiorhythmTerm, { props: { names: [] }, global: { plugins } })
        .find('[data-testid="bio-term"]')
        .exists(),
    ).toBe(false)
  })
})
