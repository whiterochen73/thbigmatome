import { describe, it, expect } from 'vitest'
import { mount } from '@vue/test-utils'
import { createVuetify } from 'vuetify'
import * as components from 'vuetify/components'
import * as directives from 'vuetify/directives'
import { createI18n } from 'vue-i18n'
import ja from '@/locales/ja.json'
import BiorhythmHits from '../BiorhythmHits.vue'
import BiorhythmTerm from '../BiorhythmTerm.vue'
import type { BiorhythmHit } from '@/types/biorhythmDisplay'

// Test Basis: context/thbig-dugout-biorhythm-display-design.md §5.4（該当選手がいない日は選手の欄そのものを出さない）・§5.3（効果の文言のまま。有利・不利の印や説明は出さない）・
//   裁定 AMB-39（リリーホワイトとリリーブラックは別々に出す）・§5.4 UI-3（1 軍かどうかの印）
const i18n = createI18n({ legacy: false, locale: 'ja', messages: { ja } })
const plugins = [createVuetify({ components, directives }), i18n]

const hit = (id: number, name: string, effect: string, first = true): BiorhythmHit => ({
  team_membership_id: id,
  player_id: id,
  player_name: name,
  card_id: id,
  effect,
  first,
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
        hits: [hit(1, 'リリーホワイト', '1の球'), hit(2, 'リリーブラック', '1の球')],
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

  it('並びは 1 軍が先。showSquad の時は 1 軍・2 軍の印を付け、無ければ印を出さない', () => {
    const hits = [hit(1, '二軍の人', '1の球', false), hit(2, '一軍の人', '5の球', true)]
    const withSquad = mount(BiorhythmHits, {
      props: { hits, showSquad: true },
      global: { plugins },
    })
    const names = withSquad
      .findAll('[data-testid="bio-hit"]')
      .map((e) => e.find('[data-testid="bio-name"]').text())
    expect(names).toEqual(['一軍の人', '二軍の人'])
    expect(withSquad.findAll('[data-testid="bio-squad"]').map((e) => e.text())).toEqual([
      '1軍',
      '2軍',
    ])

    const plain = mount(BiorhythmHits, { props: { hits }, global: { plugins } })
    expect(plain.find('[data-testid="bio-squad"]').exists()).toBe(false)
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
