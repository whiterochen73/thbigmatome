/* 画面の起動。main.js と依存先の取得失敗・例外・返らない取得を、文と再読み込みにする。CSP のため外部ファイル */
(() => {
  const box = document.getElementById('status')
  const app = () => document.getElementById('app')
  const fail = (reason) => {
    if (!app().hidden) return
    box.dataset.state = 'error'
    box.dataset.reason = reason
    document.getElementById('statusmsg').textContent = 'データを読み込めません'
  }
  box.dataset.state = 'loading'
  /* href のままだと共有URLの # が落ちる */
  document.getElementById('retry').onclick = (ev) => {
    ev.preventDefault()
    location.reload()
  }
  /* 時間切れの後に届いたら、そのまま画面を出す */
  const timer = setTimeout(() => fail('timeout'), 20000)
  import('./main.js').then(
    () => { if (!app().hidden) box.hidden = true },
    (e) => {
      clearTimeout(timer)
      console.error(e)
      fail(e?.reason ?? 'script')
    },
  )
})()
