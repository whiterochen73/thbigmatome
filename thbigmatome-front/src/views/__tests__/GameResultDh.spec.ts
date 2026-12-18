import { describe, it, expect } from 'vitest'
import { isDhSelectable } from '@/utils/dhSelectable'

// Test Basis: dh-registration-design DH-R03 / DH-R06（境目の日付はサーバーが返す値を使う）
const FROM = '2026-12-20'
describe('isDhSelectable', () => {
  // Test Basis: dh-registration-design DH-R03
  it('real_date 2026-12-19 は選べる', () =>
    expect(isDhSelectable('2026-12-19', false, FROM)).toBe(true))
  // Test Basis: dh-registration-design DH-R03
  it('real_date 2026-12-20 は選べない', () =>
    expect(isDhSelectable('2026-12-20', true, FROM)).toBe(false))
  // Test Basis: dh-registration-design DH-R03
  it('real_date 2027 以降は選べない', () =>
    expect(isDhSelectable('2027-03-01', true, FROM)).toBe(false))
  // Test Basis: dh-registration-design DH-R03
  it('real_date が無ければサーバーの判定を使う', () => {
    expect(isDhSelectable(null, false, FROM)).toBe(false)
    expect(isDhSelectable('', true, FROM)).toBe(true)
  })
  // Test Basis: dh-registration-design DH-R03
  it('サーバーの値が無い応答は選べる扱い', () =>
    expect(isDhSelectable(null, undefined, undefined)).toBe(true))
})
