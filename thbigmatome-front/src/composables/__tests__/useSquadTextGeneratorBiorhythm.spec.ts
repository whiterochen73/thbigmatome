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
import type { BiorhythmPlayer, BiorhythmRow } from '@/types/biorhythmDisplay'

// Test Basis: context/thbig-dugout-biorhythm-display-design.md §5.5（21.01）・§6 段 3・§7 冒頭（2026-12-15 Operator: 【バイオリズム】の行もカードの全員・効果は出さない）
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

function player(id: number, name: string, terms: string[]): BiorhythmPlayer {
  return { player_id: id, player_name: name, terms, effect: null }
}
// 旧日程 4/18 は清明と春の土用が重なる日
const LILY_B = player(10, 'リリーブラック', ['春分', '清明'])
const OKINA = player(11, '摩多羅 隠岐奈', ['春の土用', '夏の土用', '秋の土用'])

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

async function build(date: string | null, calendar: BiorhythmRow[], players: BiorhythmPlayer[]) {
  const store = useSquadTextStore()
  store.startingLineup = [{ battingOrder: 1, playerId: 1, position: 'RF' }]
  const g = useSquadTextGenerator(ref(5), {
    gameDate: ref(date),
    biorhythmCalendar: ref(calendar),
    biorhythmPlayers: ref(players),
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

  it('先頭は実際の今日ではなくシーズンの現在日。節気と土用が重なる日は「清明・春の土用」、その日に当たる選手の行が付く', async () => {
    const { generatedText, headerText } = await build('2016-04-18', CAL_OLD, [
      LILY_B,
      OKINA,
      player(12, '穀雨の人', ['穀雨']),
    ])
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

  it('節気の初日は節気名が出て、前日は前の節気名（日をまたいで混ざらない）。選手も日の節気で入れ替わる', async () => {
    const people = [LILY_B, player(12, '穀雨の人', ['穀雨'])]
    const first = await build('2016-04-20', CAL_OLD, people)
    expect(first.headerText.value).toBe('2016/04/20 穀雨・春の土用\n【バイオリズム】穀雨の人')
    const prev = await build('2016-04-19', CAL_OLD, people)
    expect(prev.headerText.value).toBe('2016/04/19 清明・春の土用\n【バイオリズム】リリーブラック')
    const beforeDoyo = await build('2016-04-16', CAL_OLD, [])
    expect(beforeDoyo.headerText.value).toBe('2016/04/16 清明')
  })

  it('表の範囲外の日は日付だけで、節気名も行も出さない（選手がいても出ない）', async () => {
    const { headerText } = await build('2016-03-01', CAL_OLD, [LILY_B])
    expect(headerText.value).toBe('2016/03/01')
  })

  it('該当 0 人の日はバイオリズムの行を出さない（節気名は出る）', async () => {
    const { headerText, generatedText } = await build('2016-04-18', CAL_OLD, [
      player(12, '穀雨の人', ['穀雨']),
    ])
    expect(headerText.value).toBe('2016/04/18 清明・春の土用')
    expect(generatedText.value).not.toContain('バイオリズム')
  })

  it('チームの所属・1 軍 2 軍の区別なく、カードの全員が出る。同じ名前の版違いの行は 1 回だけ並ぶ', async () => {
    const { headerText } = await build('2016-04-18', CAL_OLD, [
      player(10, 'チルノ', ['清明']),
      { ...player(10, 'チルノ', ['清明']), effect: '2H9a' },
      player(11, 'ラルバ', ['春の土用']),
    ])
    expect(headerText.value).toBe('2016/04/18 清明・春の土用\n【バイオリズム】チルノ ラルバ')
  })

  it('リリーホワイトとリリーブラックは別々に並ぶ（AMB-39）', async () => {
    const { headerText } = await build('2026-04-12', CAL_NEW, [
      player(1, 'リリーホワイト', ['春分', '清明']),
      player(2, 'リリーブラック', ['春分', '清明']),
    ])
    expect(headerText.value).toBe('2026/04/12 清明\n【バイオリズム】リリーホワイト リリーブラック')
  })

  it('新日程（2026）のチームは 2026 年の日付の行で引く。土用だけの日は土用の名前だけ', async () => {
    const { headerText } = await build('2026-05-05', CAL_NEW, [])
    expect(headerText.value).toBe('2026/05/05 春の土用')
  })

  it('効果の文言（「ホームラン」「1の球」等）は出さない', async () => {
    const { generatedText } = await build('2016-04-18', CAL_OLD, [
      { ...LILY_B, effect: 'ホームラン' },
      { ...player(12, 'x', ['清明']), effect: '1の球' },
    ])
    expect(generatedText.value).not.toContain('ホームラン')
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
    const { headerText } = await build('2016-04-18', CAL_OLD, [LILY_B])
    expect(headerText.value).toBe('2016/04/18 清明・春の土用\nバイオリズム：リリーブラック')
  })

  it('現在日が無い時（シーズン未取得）は従来どおり実際の今日の日付を出す', async () => {
    const { headerText } = await build(null, [], [])
    expect(headerText.value).toBe('2030/01/02')
  })

  it('options を渡さない呼び出しは従来どおり（今日の日付だけ）', async () => {
    const g = useSquadTextGenerator(ref(5))
    await g.init([])
    expect(g.headerText.value).toBe('2030/01/02')
  })

  it('現在日が日付時刻の文字列でも日付部分だけで引く（時差で 1 日ずれない）', async () => {
    const { headerText } = await build('2016-04-18T00:00:00.000+09:00', CAL_OLD, [])
    expect(headerText.value).toBe('2016/04/18 清明・春の土用')
  })

  it('既存の残りの部分（スタメン等）は変わらない', async () => {
    const { generatedText } = await build('2016-04-18', CAL_OLD, [LILY_B])
    expect(generatedText.value.split('\n\n').slice(1)).toEqual([
      '【スタメン】\n1 RF F01 スタメン選手 RR - - -',
    ])
  })
})
