/* ブラウザの保存。使えない時は何もしないで続ける。キーは cost-tool: で始める */
export const draftKey = (competitionId) => `cost-tool:draft:${competitionId}`

export function createStore(getStorage) {
  return {
    get(k) {
      try { return getStorage().getItem(k) } catch { return null }
    },
    set(k, v) {
      try { getStorage().setItem(k, v); return true } catch { return false }
    },
    remove(k) {
      try { getStorage().removeItem(k) } catch { /* 使えない */ }
    },
  }
}
