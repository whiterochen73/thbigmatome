import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest'
import { setActivePinia, createPinia } from 'pinia'
import { ref } from 'vue'

vi.mock('axios', () => ({
  default: { get: vi.fn(), put: vi.fn() },
}))

import axios from 'axios'
import { useSquadTextGenerator } from '../useSquadTextGenerator'
import { useSquadTextStore } from '@/stores/squadText'
import type { RosterPlayer } from '@/types/rosterPlayer'
import type { BiorhythmHit, BiorhythmRow } from '@/types/biorhythmDisplay'

// Test Basis: context/thbig-dugout-biorhythm-display-design.md §5.5（21.01）・§6 段 3・§7 問 7 の答え（2）
// 旧日程（2016）は暦の行が 2016 年の日付、新日程（2026）は 2026 年の日付（INV-B03）
const CAL_OLD: BiorhythmRow[] = [
  { name: '清明', kind: 'sekki', start_date: '2016-04-04', end_date: '2016-04-19' },
  { name: '穀雨', kind: 'sekki', start_date: '2016-04-20', end_date: '2016-05-04' },
  { name: '春の土用', kind: 'doyo', start_date: '2016-04-17', end_date: '2016-05-04' },
]
const CAL_NEW: BiorhythmRow[] = [
  { name: '清明', kind: 'sekki', start_date: '2026-04-05', end_date: '2026-04-19' },
  { name: '春の土用', kind: 'doyo', start_date: '2026-04-17', end_date: '2026-05-05' },
]

function hit(id: number, name: string, first: boolean): BiorhythmHit {
  return {
    team_membership_id: id,
    player_id: id,
    player_name: name,
    card_id: id,
    effect: null,
    first,
  }
}

function makePlayer(o: Partial<RosterPlayer>): RosterPlayer {
  return {
    team_membership_id: 1,
    player_id: 1,
    number: 'F01',
    player_name: 'スタメン選手',
    squad: 'first',
    cost: 0,
    selected_cost_type: 'normal',
    position: 'RF',
    handedness: 'right_throw/right_bat',
    player_types: [],
    is_absent: false,
    ...o,
  }
}

async function build(
  date: string | null,
  calendar: BiorhythmRow[],
  hits: Record<string, BiorhythmHit[]>,
) {
  const store = useSquadTextStore()
  store.startingLineup = [{ battingOrder: 1, playerId: 1, position: 'RF' }]
  const g = useSquadTextGenerator(ref(5), {
    gameDate: ref(date),
    biorhythmCalendar: ref(calendar),
    biorhythmHits: ref(hits),
  })
  await g.init([makePlayer({})])
  return g
}

describe('スタメンテキスト先頭のバイオリズム（21.01）', () => {
  beforeEach(() => {
    setActivePinia(createPinia())
    vi.clearAllMocks()
    vi.mocked(axios.get).mockRejectedValue(new Error('Not found'))
    vi.useFakeTimers()
    // 実際の今日はシーズンの現在日と別の日にする
    vi.setSystemTime(new Date('2030-01-02T12:00:00'))
  })
  afterEach(() => {
    vi.useRealTimers()
  })

  it('先頭は実際の今日ではなくシーズンの現在日。節気と土用が重なる日は「清明・春の土用」、1 軍の該当選手の行が付く', async () => {
    const { generatedText, headerText } = await build('2016-04-18', CAL_OLD, {
      '2016-04-18': [hit(10, 'リリーブラック', true), hit(11, '摩多羅 隠岐奈', true)],
    })
    expect(headerText.value).toBe(
      '2016/04/18 清明・春の土用\n【バイオリズム】リリーブラック 摩多羅 隠岐奈',
    )
    expect(
      generatedText.value.startsWith(
        '2016/04/18 清明・春の土用\n【バイオリズム】リリーブラック 摩多羅 隠岐奈\n\n【スタメン】',
      ),
    ).toBe(true)
    expect(generatedText.value).not.toContain('2030')
  })

  it('節気の初日は節気名が出て、前日は前の節気名（日をまたいで混ざらない）', async () => {
    const first = await build('2016-04-20', CAL_OLD, {})
    expect(first.headerText.value).toBe('2016/04/20 穀雨・春の土用')
    const prev = await build('2016-04-19', CAL_OLD, {})
    expect(prev.headerText.value).toBe('2016/04/19 清明・春の土用')
    const beforeDoyo = await build('2016-04-16', CAL_OLD, {})
    expect(beforeDoyo.headerText.value).toBe('2016/04/16 清明')
  })

  it('表の範囲外の日は日付だけで、節気名も行も出さない', async () => {
    const { headerText } = await build('2016-03-01', CAL_OLD, {})
    expect(headerText.value).toBe('2016/03/01')
  })

  it('該当 0 人の日はバイオリズムの行を出さない（節気名は出る）', async () => {
    const { headerText, generatedText } = await build('2016-04-18', CAL_OLD, {
      '2016-04-19': [hit(10, 'リリーブラック', true)],
    })
    expect(headerText.value).toBe('2016/04/18 清明・春の土用')
    expect(generatedText.value).not.toContain('バイオリズム')
  })

  it('1 軍と 2 軍が混ざる日は 1 軍だけが出る。2 軍だけの日は行が出ない', async () => {
    const mixed = await build('2016-04-18', CAL_OLD, {
      '2016-04-18': [hit(10, '二軍の人', false), hit(11, '一軍の人', true)],
    })
    expect(mixed.headerText.value).toContain('【バイオリズム】一軍の人')
    expect(mixed.headerText.value).not.toContain('二軍の人')
    const onlySecond = await build('2016-04-18', CAL_OLD, {
      '2016-04-18': [hit(10, '二軍の人', false)],
    })
    expect(onlySecond.generatedText.value).not.toContain('バイオリズム')
  })

  it('リリーホワイトとリリーブラックが両方 1 軍の日は別々に並ぶ（AMB-39）', async () => {
    const { headerText } = await build('2026-04-12', CAL_NEW, {
      '2026-04-12': [hit(1, 'リリーホワイト', true), hit(2, 'リリーブラック', true)],
    })
    expect(headerText.value).toBe('2026/04/12 清明\n【バイオリズム】リリーホワイト リリーブラック')
  })

  it('新日程（2026）のチームは 2026 年の日付の行で引く。土用だけの日は土用の名前だけ', async () => {
    const { headerText } = await build('2026-05-05', CAL_NEW, {})
    expect(headerText.value).toBe('2026/05/05 春の土用')
  })

  it('効果の文言（「1の球」等）は出さない', async () => {
    const { generatedText } = await build('2016-04-18', CAL_OLD, {
      '2016-04-18': [{ ...hit(10, 'リリーブラック', true), effect: '1の球' }],
    })
    expect(generatedText.value).not.toContain('1の球')
  })

  it('section_header_format が none なら括弧を付けない', async () => {
    vi.mocked(axios.get).mockImplementation((url: string) =>
      url.includes('squad_text_settings')
        ? Promise.resolve({
            data: {
              position_format: 'english',
              handedness_format: 'alphabet',
              section_header_format: 'none',
              show_number_prefix: true,
              batting_stats_config: {},
              pitching_stats_config: {},
            },
          })
        : Promise.reject(new Error('Not found')),
    )
    const { headerText } = await build('2016-04-18', CAL_OLD, {
      '2016-04-18': [hit(10, 'リリーブラック', true)],
    })
    expect(headerText.value).toBe('2016/04/18 清明・春の土用\nバイオリズム：リリーブラック')
  })

  it('現在日が無い時（シーズン未取得）は従来どおり実際の今日の日付を出す', async () => {
    const { headerText } = await build(null, [], {})
    expect(headerText.value).toBe('2030/01/02')
  })

  it('options を渡さない呼び出しは従来どおり（今日の日付だけ）', async () => {
    const g = useSquadTextGenerator(ref(5))
    await g.init([])
    expect(g.headerText.value).toBe('2030/01/02')
  })

  it('現在日が日付時刻の文字列でも日付部分だけで引く（時差で 1 日ずれない）', async () => {
    const { headerText } = await build('2016-04-18T00:00:00.000+09:00', CAL_OLD, {})
    expect(headerText.value).toBe('2016/04/18 清明・春の土用')
  })

  it('既存の残りの部分（スタメン等）は変わらない', async () => {
    const { generatedText } = await build('2016-04-18', CAL_OLD, {
      '2016-04-18': [hit(10, 'リリーブラック', true)],
    })
    expect(generatedText.value.split('\n\n').slice(1)).toEqual([
      '【スタメン】\n1 RF F01 スタメン選手 RR - - -',
    ])
  })
})
