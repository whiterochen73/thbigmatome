import { describe, it, expect } from 'vitest'
import {
  biorhythmDayOf,
  biorhythmStartMarks,
  formatBiorhythmPeriod,
  biorhythmHitsOn,
} from '../biorhythm'
import type { BiorhythmRow, BiorhythmPlayer } from '@/types/biorhythmDisplay'

// Test Basis: context/thbig-dugout-biorhythm-display-design.md §5.4（UI-1 節気名・土用と重なる日は「清明・春の土用」/ UI-2 節気と土用の初日だけに印 /
//   UI-3 節気と期間「清明 4/4〜4/20」/ §7 冒頭（2026-12-15 Operator）該当はカードの全員・並びは API の順のまま）・INV-B05（表の範囲外は節気なし。近い行で埋めない）
const rows: BiorhythmRow[] = [
  { name: '清明', kind: 'sekki', start_date: '2016-04-04', end_date: '2016-04-20' },
  { name: '穀雨', kind: 'sekki', start_date: '2016-04-21', end_date: '2016-05-04' },
  { name: '春の土用', kind: 'doyo', start_date: '2016-04-17', end_date: '2016-05-04' },
]

describe('biorhythmDayOf', () => {
  it('節気の初日は当たり、前日は表の範囲外で null（近い行で埋めない）', () => {
    expect(biorhythmDayOf(rows, '2016-04-04')?.sekki?.name).toBe('清明')
    expect(biorhythmDayOf(rows, '2016-04-03')).toBeNull()
  })

  it('終わりの日までは当たり、次の日は次の節気', () => {
    expect(biorhythmDayOf(rows, '2016-04-20')?.sekki?.name).toBe('清明')
    expect(biorhythmDayOf(rows, '2016-04-21')?.sekki?.name).toBe('穀雨')
  })

  it('土用と重なる日は節気と土用を並べた名前になる（清明・春の土用）', () => {
    const day = biorhythmDayOf(rows, '2016-04-18')!
    expect(day.names).toEqual(['清明', '春の土用'])
    expect(day.label).toBe('清明・春の土用')
    expect(day.doyo?.name).toBe('春の土用')
  })

  it('節気の無い日（土用だけの行しか当たらない場合も含め）は、当たった行だけを返す', () => {
    const doyoOnly: BiorhythmRow[] = [rows[2]]
    const day = biorhythmDayOf(doyoOnly, '2016-04-20')!
    expect(day.sekki).toBeNull()
    expect(day.label).toBe('春の土用')
  })

  it('行が空・日付が空なら null', () => {
    expect(biorhythmDayOf([], '2016-04-04')).toBeNull()
    expect(biorhythmDayOf(undefined, '2016-04-04')).toBeNull()
    expect(biorhythmDayOf(rows, '')).toBeNull()
  })
})

describe('biorhythmStartMarks（カレンダーの印: 初日のマスだけ）', () => {
  it('節気の初日は節気名、土用の初日は土用名', () => {
    expect(biorhythmStartMarks(rows, '2016-04-04')).toEqual(['清明'])
    expect(biorhythmStartMarks(rows, '2016-04-17')).toEqual(['春の土用'])
  })

  it('初日の前日・2 日目・終わりの日には印が無い', () => {
    for (const d of ['2016-04-03', '2016-04-05', '2016-04-18', '2016-04-20', '2016-05-04']) {
      expect(biorhythmStartMarks(rows, d)).toEqual([])
    }
  })

  it('節気と土用が同じ日に始まれば 2 つ（節気が先）', () => {
    const same: BiorhythmRow[] = [
      { name: '春の土用', kind: 'doyo', start_date: '2016-04-21', end_date: '2016-05-04' },
      rows[1],
    ]
    expect(biorhythmStartMarks(same, '2016-04-21')).toEqual(['穀雨', '春の土用'])
  })

  it('行が無ければ空', () => {
    expect(biorhythmStartMarks(undefined, '2016-04-04')).toEqual([])
  })
})

describe('formatBiorhythmPeriod', () => {
  it('月日だけの「4/4〜4/20」にする（0 埋めしない・年をまたいでも月日）', () => {
    expect(formatBiorhythmPeriod(rows[0])).toBe('4/4〜4/20')
    expect(formatBiorhythmPeriod(rows[2])).toBe('4/17〜5/4')
  })
})

describe('biorhythmHitsOn（その日に当たる選手を、節気名の一致で引く）', () => {
  const player = (id: number, terms: string[], effect: string | null = null): BiorhythmPlayer => ({
    player_id: id,
    player_name: `選手${id}`,
    terms,
    effect,
  })
  const players = [
    player(1, ['春分', '清明']),
    player(2, ['春の土用', '夏の土用', '秋の土用'], 'ホームラン'),
    player(3, ['穀雨', '立夏']),
  ]
  const day = (date: string) => biorhythmDayOf(rows, date)

  it('節気の名前が一致する選手だけ。API の並びを保つ', () => {
    expect(biorhythmHitsOn(players, day('2016-04-10')).map((p) => p.player_id)).toEqual([1])
    expect(biorhythmHitsOn(players, day('2016-04-22')).map((p) => p.player_id)).toEqual([2, 3])
  })

  it('土用と重なる日は、節気の選手と土用の選手の両方', () => {
    expect(biorhythmHitsOn(players, day('2016-04-18')).map((p) => p.player_id)).toEqual([1, 2])
  })

  it('節気の初日は当たり、前日（表の範囲外）は誰も当たらない', () => {
    expect(biorhythmHitsOn(players, day('2016-04-04')).map((p) => p.player_id)).toEqual([1])
    expect(biorhythmHitsOn(players, day('2016-04-03'))).toEqual([])
  })

  it('日が無い（表の範囲外）・選手が空・未指定は空配列。元の配列は変えない', () => {
    expect(biorhythmHitsOn(players, null)).toEqual([])
    expect(biorhythmHitsOn([], day('2016-04-10'))).toEqual([])
    expect(biorhythmHitsOn(undefined, day('2016-04-10'))).toEqual([])
    expect(players).toHaveLength(3)
  })

  it('同じ選手が版で食い違う時は版ごとの行が別々に残る', () => {
    const two = [player(1, ['清明'], 'ホームラン'), player(1, ['清明'], '2H9a')]
    expect(biorhythmHitsOn(two, day('2016-04-10')).map((p) => p.effect)).toEqual([
      'ホームラン',
      '2H9a',
    ])
  })
})
