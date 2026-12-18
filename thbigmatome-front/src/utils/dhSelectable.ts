// DH を選べるかの判定（dh-registration-design DH-R03 / DH-R06）。
// 境目の日付はサーバー（SeasonSchedule::DH_FIXED_FROM）が show で返す。画面に境目の値は持たない。
// real_date（YYYY-MM-DD）があれば境目と比べる。無ければサーバーが返した「real_date が無い時の判定」を使う
export const isDhSelectable = (
  realDate: string | null | undefined,
  selectableWithoutRealDate: boolean | undefined,
  fixedFrom: string | undefined,
): boolean => {
  if (realDate && fixedFrom) return realDate < fixedFrom
  return selectableWithoutRealDate ?? true
}
