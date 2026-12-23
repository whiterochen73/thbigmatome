import { describe, it, expect, beforeEach } from 'vitest'
import { createPinia, setActivePinia } from 'pinia'
import { useTeamSelectionStore } from '../teamSelection'

// Test Basis: permission-redesign §6 isOwnTeam・PERM-UI-07
describe('teamSelection', () => {
  beforeEach(() => {
    localStorage.clear()
    setActivePinia(createPinia())
  })

  it('isOwnTeam は myTeams に含まれるかを返す', () => {
    const store = useTeamSelectionStore()
    expect(store.isOwnTeam(1)).toBe(false)
    store.setMyTeams([{ id: 1, name: 'A' }])
    expect(store.isOwnTeam(1)).toBe(true)
    expect(store.isOwnTeam(2)).toBe(false)
  })

  it('自分のチームがある人が他チームを開いても、選択を上書きしない', () => {
    const store = useTeamSelectionStore()
    store.setMyTeams([
      { id: 1, name: 'A' },
      { id: 2, name: 'B' },
    ])
    store.selectTeam(2, 'B')
    store.selectTeam(9, '他')
    expect(store.selectedTeamId).toBe(2)
    expect(JSON.parse(localStorage.getItem('selectedTeam')!)).toEqual({ teamId: 2, teamName: 'B' })
    store.selectTeam(1, 'A')
    expect(store.selectedTeamId).toBe(1)
  })

  it('自分のチームが無い人は、今までどおり選んだチームになる', () => {
    const store = useTeamSelectionStore()
    store.setMyTeams([])
    store.selectTeam(9, '他')
    expect(store.selectedTeamId).toBe(9)
  })
})
