import type { BiorhythmPlayer, BiorhythmRow } from '@/types/biorhythmDisplay'

// 二十四節気・土用の表示の計算（設計書 context/thbig-dugout-biorhythm-display-design.md §5.4）。
// 日付は "YYYY-MM-DD" の文字列のまま比べる（日付の型に直すと時差で 1 日ずれる）。表の範囲外の日は null を返し、近い行で埋めない（INV-B05）。

export interface BiorhythmDay {
  date: string
  sekki: BiorhythmRow | null
  doyo: BiorhythmRow | null
  // 節気 → 土用の順
  names: string[]
  // 「清明・春の土用」
  label: string
}

const covers = (row: BiorhythmRow, date: string) => row.start_date <= date && date <= row.end_date

export function biorhythmDayOf(
  rows: BiorhythmRow[] | null | undefined,
  date: string | null | undefined,
): BiorhythmDay | null {
  if (!rows?.length || !date) return null
  const hit = rows.filter((r) => covers(r, date))
  const sekki = hit.find((r) => r.kind === 'sekki') ?? null
  const doyo = hit.find((r) => r.kind === 'doyo') ?? null
  if (!sekki && !doyo) return null
  const names = [sekki?.name, doyo?.name].filter((n): n is string => !!n)
  return { date, sekki, doyo, names, label: names.join('・') }
}

// カレンダーのマスに出す印: その日が初日の行の名前（節気が先）。毎日のマスには出さない
export function biorhythmStartMarks(
  rows: BiorhythmRow[] | null | undefined,
  date: string | null | undefined,
): string[] {
  if (!rows?.length || !date) return []
  const starting = rows.filter((r) => r.start_date === date)
  return [
    ...starting.filter((r) => r.kind === 'sekki'),
    ...starting.filter((r) => r.kind === 'doyo'),
  ].map((r) => r.name)
}

const monthDay = (iso: string) => `${Number(iso.slice(5, 7))}/${Number(iso.slice(8, 10))}`

// 「4/4〜4/20」
export function formatBiorhythmPeriod(row: { start_date: string; end_date: string }): string {
  return `${monthDay(row.start_date)}〜${monthDay(row.end_date)}`
}

// その日に当たる選手: カードの節気名が日の名前（節気・土用）のどれかと一致する行。API の並びのまま返す。
// 表の範囲外の日（day が null）は誰も当たらない。同じ選手でも版で食い違う行は別々に残る
export function biorhythmHitsOn(
  players: BiorhythmPlayer[] | null | undefined,
  day: BiorhythmDay | null | undefined,
): BiorhythmPlayer[] {
  if (!players?.length || !day) return []
  return players.filter((p) => p.terms.some((t) => day.names.includes(t)))
}
