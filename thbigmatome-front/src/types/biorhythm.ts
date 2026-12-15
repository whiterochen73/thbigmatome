export interface Biorhythm {
  id: number
  name: string
  kind: 'sekki' | 'doyo' // 節気か土用
  calendar_year: number // 暦の年（日程表の日付の年。旧日程表は 2016・新日程表は 2026）
  start_date: string // YYYY-MM-DD
  end_date: string   // YYYY-MM-DD
}
