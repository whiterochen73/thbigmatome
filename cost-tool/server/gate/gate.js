'use strict'

// 表記の統一は bin/set-word.sh にも同じものがある（NFKC → 空白を全部除く → 小文字）
function normalizeWord(word) {
  return word.normalize('NFKC').replace(/\s/gu, '').toLowerCase()
}

async function sha256Hex(text) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(text))
  return Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('')
}

function setUpGate() {
  const form = document.getElementById('gate')
  const input = document.getElementById('word')
  const button = document.getElementById('enter')
  const message = document.getElementById('message')

  form.addEventListener('submit', async (event) => {
    event.preventDefault()
    const word = normalizeWord(input.value)
    // 空は送らない（回数の制限を使うだけになる）。送っている間は重ねて送らない
    if (!word || button.disabled) return
    button.disabled = true
    message.textContent = ''
    let text = 'つながりません'
    try {
      // http で開いた時は crypto.subtle が無く、ここで失敗して「つながりません」になる（本番は https だけ）
      const res = await fetch('./enter', { headers: { 'X-Word': await sha256Hex(word) }, cache: 'no-store' })
      if (res.status === 200) {
        // 同じ URL を読み直すので、# より後ろ（共有の内容）は残る
        location.reload()
        return
      }
      if (res.status === 401) text = '合言葉が違います'
      if (res.status === 429) text = 'しばらく待ってから入れてください'
    } catch {
      // 通信の失敗
    }
    message.textContent = text
    button.disabled = false
    // 打ち直せるように、入力を全部選ぶ
    input.focus()
    input.select()
  })
}

if (typeof document !== 'undefined') setUpGate()
if (typeof module !== 'undefined') module.exports = { normalizeWord }
