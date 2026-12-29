/* 画面の操作。条件と編成はサーバーへ送らない */
import { CONFIG } from './config.js'
import { deriveEntries } from './derive.js'
import {
  POS, SORTS, blankFilter, chipLabels, clean, cost, createModel, emptyTeam, remain, search, totals, view,
} from './calc.js'
import { encodeShare, readShare } from './share.js'
import { createStore, draftKey } from './store.js'
import { loadData, reloadOnce } from './load.js'
import { createViews, esc } from './views.js'

const $ = (s) => document.querySelector(s)
const $$ = (s) => [...document.querySelectorAll(s)]

const store = createStore(() => window.localStorage)
const session = createStore(() => window.sessionStorage)
const reload = () => location.reload()

function start(data) {
  const competition = data.comp
  const model = createModel(deriveEntries(data.cards, data.costs, competition), competition)
  const views = createViews({ model, config: CONFIG })
  const { ic } = views
  const KEY = draftKey(competition.id)

  let F = blankFilter()
  let showAll = CONFIG.initialList === 'all'
  let sort = 'no'
  let team = emptyTeam(model)
  let cmp = []

  const save = () => {
    team = clean(model, team)
    store.set(KEY, JSON.stringify(team))
  }

  /* 描き直すとフォーカスが消えるので、同じ部品へ戻す */
  function keepFocus(fn) {
    const a = document.activeElement
    const box = a?.closest('#list, #members, #chips, #tray, #board, #count')
    const id = a?.closest('[data-id]')?.dataset.id
    const attr = a && ['data-act', 'data-con', 'data-clear', 'data-tray', 'data-board', 'data-fpos'].find((n) => a.hasAttribute(n))
    fn()
    if (!box || !attr || a.isConnected) return
    const value = a.getAttribute(attr)
    const sel = value ? `[${attr}="${CSS.escape(value)}"]` : `[${attr}]`
    const next = (id && box.querySelector(`[data-id="${CSS.escape(id)}"] ${sel}`)) ||
      (!id && box.querySelector(sel)) ||
      box.querySelector('button, select')
    ;(next || [$('#sort'), $('#tabs [aria-pressed=true]')].find((el) => el.getClientRects().length))?.focus({ preventScroll: true })
  }

  function syncControls() {
    $$('[data-k=role] button').forEach((b) => b.setAttribute('aria-pressed', b.dataset.v === F.role))
    $$('#pos button').forEach((b) => b.setAttribute('aria-pressed', b.dataset.p === F.pos))
    for (const k of ['min', 'max', 'q']) if ($('#' + k).value !== F[k]) $('#' + k).value = F[k]
    $$('[data-f]').forEach((s) => { s.value = F[s.dataset.f] })
    $$('#pools button').forEach((b) => b.setAttribute('aria-pressed', F.pool.includes(b.dataset.pool)))
    $$('.ttype').forEach((s) => { s.value = team.type })
  }

  function renderList() {
    syncControls()
    const chips = chipLabels(model, F)
    const idle = !showAll && !chips.length
    document.body.classList.toggle('idle', idle)
    const hit = idle ? [] : search(model, F, sort, team)
    $('#chips').innerHTML = chips.map(([k, l]) => `<button data-clear="${k}" aria-label="${esc(l)} を外す">${esc(l)} ×</button>`).join('') +
      (chips.length > 1 ? '<button data-clear="*">すべて外す</button>' : '')
    const noCost = F.min !== '' || F.max !== '' ? model.entries.filter((e) => cost(e) === null).length : 0
    const all = model.entries.length
    $('#count').innerHTML = idle
      ? `<button id="showall">全員を表示 <span class="n">${all}人</span></button>`
      : `<span>選手 <b class="n">${hit.length}</b> / <span class="n">${all}</span></span>` + (noCost ? `<span class="sub">コスト「-」${noCost}人は対象外</span>` : '')
    $('#list').innerHTML = views.list(hit, { team, filter: F, sort, cmp })
  }

  function renderSum() {
    const t = totals(model, team)
    $('#sum').innerHTML = views.sum(t)
    if (t.n) keepSum = true
    document.body.classList.toggle('empty', !t.n && !keepSum)
    $('#tabs [data-tab=t]').textContent = views.tabLabel(t)
  }

  function renderTeam() {
    $('#warn').innerHTML = views.warn(totals(model, team))
    $('#board').innerHTML = views.board(team)
    if (competition.fieldCapReference !== null) {
      $('#fhead').innerHTML = views.fieldHead(team)
      $('#fboard').innerHTML = views.fieldBoard(team)
    }
    $('#members').innerHTML = views.members(team)
  }

  function renderTray() {
    $('#tray').hidden = !cmp.length
    $('#tray').innerHTML = views.tray(cmp)
  }

  const render = () => keepFocus(() => { renderSum(); renderList(); renderTeam(); renderTray() })
  const refreshList = () => keepFocus(renderList)

  /* スマホは 1 人目を入れると集計の帯が出て一覧が下がる。押したボタンが同じ場所に残るように送る */
  let keepSum = false
  function keepInPlace(id, fn) {
    const find = () => $(`#list [data-id="${CSS.escape(id)}"] [data-act=add]`)
    const before = find()?.getBoundingClientRect().top
    fn()
    const el = find()
    if (before === undefined || !el?.getClientRects().length) return
    const scroller = getComputedStyle($('#scroll')).overflowY === 'auto' ? $('#scroll') : window
    const gap = () => el.getBoundingClientRect().top - before
    scroller.scrollBy(0, gap())
    /* 行が少なくて送れない時だけ、下に余白を足す */
    if (gap() > 1) {
      document.body.classList.add('pad')
      scroller.scrollBy(0, gap())
    }
  }

  function toggle(id) {
    const i = team.m.findIndex((m) => m[0] === id)
    if (i >= 0) team.m.splice(i, 1)
    else team.m.push([id, view(model.byId.get(id), F).k, totals(model, team).n1 < competition.firstSquad.max ? 1 : 2])
    save()
    keepInPlace(id, render)
  }

  function openDetail(id) {
    const d = $('#detail')
    d.dataset.id = id
    d.innerHTML = views.detail(model.byId.get(id), team)
    if (!d.open) d.showModal()
    d.scrollTop = 0
  }

  function openCompare() {
    const d = $('#compare')
    d.innerHTML = views.compare(cmp, team)
    d.showModal()
    d.scrollTop = 0
  }

  function showTab(t) {
    keepSum = false
    document.body.classList.remove('pad')
    document.body.classList.toggle('t', t === 't')
    $$('#tabs button').forEach((b) => b.setAttribute('aria-pressed', b.dataset.tab === t))
  }

  function sharedBar(html) {
    const el = $('#shared')
    el.hidden = false
    el.innerHTML = html
  }

  function readHash() {
    const shared = readShare(model, location.hash)
    if (!shared) return
    history.replaceState(null, '', location.pathname + location.search)
    const { team: s, missing } = shared
    const lost = missing ? `<span>今のデータに無い選手 <b class="n">${missing}人</b></span>` : ''
    const apply = () => {
      team = s
      save()
      $('#shared').hidden = true
      if (lost) {
        sharedBar(`${lost}<button id="drop">閉じる</button>`)
        $('#drop').onclick = () => { $('#shared').hidden = true }
      }
      render()
      showTab('t')
    }
    if (!team.m.length || JSON.stringify(team) === JSON.stringify(s)) return apply()
    sharedBar(`<span>共有された案 <b class="n">${s.m.length}人</b></span>${lost}<button id="take">今の案と置き換える</button><button id="drop">閉じる</button>`)
    $('#take').onclick = apply
    $('#drop').onclick = () => { $('#shared').hidden = true }
  }

  function init() {
    document.body.classList.toggle('noicons', CONFIG.icons === 'none')
    $('#compname').textContent = `${competition.name}・${data.costs.costName}`
    $$('.foot').forEach((f) => {
      f.innerHTML = `<span>コスト表 ${esc(data.costs.costName)}</span><span>書き出し <span class="n">${esc(String(data.meta.exportedAt).slice(0, 10))}</span></span><a href="./licenses/index.html">ライセンス</a>`
    })
    if (!competition.outside) $$('[data-rule=outside]').forEach((el) => { el.hidden = true })
    if (!competition.uniqueCharacter) $$('[data-rule=same]').forEach((el) => { el.hidden = true })
    $('#field').hidden = competition.fieldCapReference === null

    $('#pos').innerHTML = POS.map((p) => `<button data-p="${p}">${p}</button>`).join('')
    $('#pools').innerHTML = competition.pools.map(([k, l]) => `<button data-pool="${esc(k)}">${esc(l)}</button>`).join('')
    $('#sort').innerHTML = SORTS.map((s) => `<option value="${s.value}">${s.label}</option>`).join('')
    $('[data-k=role] [data-v=p]').innerHTML = ic('ball') + '投手'
    $('[data-k=role] [data-v=f]').innerHTML = ic('bat') + '野手'
    const shareLabel = ic('copy') + '共有URL'
    const clearLabel = ic('del') + '全て外す'
    $('#share').innerHTML = shareLabel
    $('#clear').innerHTML = clearLabel
    if (matchMedia('(min-width:1000px)').matches) $('#more').open = true
    $$('.ttype').forEach((s) => { s.innerHTML = competition.teamTypes.map((t) => `<option value="${esc(t.id)}">${esc(t.name)}チーム</option>`).join('') })

    try { team = clean(model, JSON.parse(store.get(KEY))) } catch { /* 壊れた保存は使わない */ }

    $('#count').onclick = (ev) => {
      if (!ev.target.closest('#showall')) return
      showAll = true
      renderList()
      $('#list button')?.focus({ preventScroll: true })
    }
    $('#pools').onclick = (ev) => {
      const k = ev.target.dataset.pool
      if (!k) return
      F.pool = F.pool.includes(k) ? F.pool.filter((x) => x !== k) : [...F.pool, k]
      renderList()
    }
    $$('[data-k=role] button').forEach((b) => { b.onclick = () => { F.role = b.dataset.v; renderList() } })
    $('#pos').onclick = (ev) => {
      const p = ev.target.dataset.p
      if (!p) return
      F.pos = F.pos === p ? '' : p
      renderList()
    }
    for (const k of ['min', 'max']) $('#' + k).oninput = (ev) => { F[k] = ev.target.value.normalize('NFKC').replace(/\D/g, ''); renderList() }
    $('#q').oninput = (ev) => { F.q = ev.target.value.trim() ? ev.target.value : ''; renderList() }
    $('#sort').onchange = (ev) => { sort = ev.target.value; renderList() }
    $$('[data-f]').forEach((s) => { s.onchange = () => { F[s.dataset.f] = s.value; renderList() } })
    $$('.ttype').forEach((s) => { s.onchange = () => { team.type = s.value; save(); render() } })
    $('#chips').onclick = (ev) => {
      const k = ev.target.dataset.clear
      if (!k) return
      if (k === '*') F = blankFilter()
      else F[k] = blankFilter()[k]
      refreshList()
    }

    const rowClick = (ev) => {
      const b = ev.target.closest('[data-act]')
      if (!b) return
      const id = b.closest('[data-id]').dataset.id
      const a = b.dataset.act
      if (a === 'add') toggle(id)
      else if (a === 'open') openDetail(id)
      else if (a === 'squad') {
        const m = team.m.find((x) => x[0] === id)
        m[2] = m[2] === 1 ? 2 : 1
        save()
        render()
      } else if (a === 'cmp') {
        if (cmp.includes(id)) cmp = cmp.filter((x) => x !== id)
        else if (cmp.length < 3) cmp.push(id)
        b.setAttribute('aria-pressed', cmp.includes(id))
        renderTray()
      }
    }
    $('#list').onclick = rowClick
    $('#members').onclick = rowClick
    $('#members').onchange = (ev) => {
      if (!ev.target.matches('[data-con]')) return
      const id = ev.target.closest('[data-id]').dataset.id
      team.m.find((m) => m[0] === id)[1] = ev.target.value
      save()
      render()
    }
    $('#fboard').onchange = (ev) => {
      const pos = ev.target.dataset.fpos
      if (!pos) return
      if (ev.target.value) team.f[pos] = ev.target.value
      else delete team.f[pos]
      save()
      render()
      $(`[data-fpos="${pos}"]`).focus({ preventScroll: true })
    }
    $('#board').onclick = (ev) => {
      const b = ev.target.closest('[data-board]')
      if (!b) return
      F = blankFilter()
      F.pos = b.dataset.board
      const left = remain(model, totals(model, team))
      F.max = Number.isFinite(left) ? String(Math.max(0, left)) : ''
      showTab('f')
      renderSum()
      renderList()
      $('#scroll').scrollTop = 0
      scrollTo(0, 0)
      /* スマホでは押したボタンが隠れるので、付いた条件へ移す */
      if (!b.offsetParent) $('#chips button')?.focus({ preventScroll: true })
    }
    $('#tray').onclick = (ev) => {
      const a = ev.target.dataset.tray
      if (a === 'open') openCompare()
      if (a === 'clear') {
        cmp = []
        renderTray()
        renderList()
        /* キーボードで操作した時だけ移す。入力欄はスマホのキーボードが開くので避ける */
        if (!ev.detail) $('#sort').focus({ preventScroll: true })
      }
    }
    $$('#tabs button').forEach((b) => { b.onclick = () => { showTab(b.dataset.tab); renderSum(); scrollTo(0, 0) } })
    $('#share').onclick = () => {
      const u = location.href.split('#')[0] + encodeShare(competition.id, team)
      $('#urlbox').hidden = false
      $('#url').value = u
      $('#url').select()
      navigator.clipboard?.writeText(u).then(() => { $('#share').textContent = 'コピー済み' }).catch(() => {})
      setTimeout(() => { $('#share').innerHTML = shareLabel }, 2000)
    }
    let armed = 0
    $('#clear').onclick = (ev) => {
      const b = ev.currentTarget
      if (!armed) {
        b.innerHTML = ic('del') + `${team.m.length}人を外す`
        armed = setTimeout(() => { b.innerHTML = clearLabel; armed = 0 }, 3000)
        return
      }
      clearTimeout(armed)
      armed = 0
      b.innerHTML = clearLabel
      team.m = []
      team.f = {}
      $('#urlbox').hidden = true
      save()
      render()
    }
    $('#detail').onclick = (ev) => {
      const a = ev.target.dataset.d
      if (a === 'close' || ev.target === $('#detail')) $('#detail').close()
      if (a === 'add') {
        const id = $('#detail').dataset.id
        toggle(id)
        openDetail(id)
        $('#detail [data-d=add]').focus()
      }
    }
    $('#compare').onclick = (ev) => {
      if (ev.target.dataset.d === 'close' || ev.target === $('#compare')) $('#compare').close()
      if (ev.target.matches('[data-zoom]')) {
        const i = ev.target.querySelector('img')
        $('#zoom').innerHTML = `<img src="${esc(i.getAttribute('src'))}" alt="${esc(i.alt)}">`
        $('#zoom').showModal()
      }
    }
    $('#zoom').onclick = () => $('#zoom').close()
    addEventListener('hashchange', readHash)
    /* 開いている間に Cookie が切れると画像が取れなくなる。データも 403 なら 1 回だけ読み直す */
    let probing = false
    document.addEventListener('error', (ev) => {
      if (ev.target.tagName !== 'IMG' || probing) return
      probing = true
      fetch('./data/meta.json', { cache: 'no-store' })
        .then((r) => { if (r.status === 403) reloadOnce(session, reload) })
        .catch(() => {})
        .finally(() => { probing = false })
    }, true)

    renderSum(); renderList(); renderTeam(); renderTray()
    readHash()
    /* 描き終えてから出す。途中の例外では作りかけの画面を出さない */
    $('#app').hidden = false
  }
  init()
}

/* 失敗は boot.js が画面に出す。reason は失敗の種類 */
const failure = (reason, cause) => Object.assign(new Error(reason, { cause }), { reason })
const data = await loadData({ competition: CONFIG.competition, fetch: window.fetch.bind(window), reload, session })
if (data.status === 'error') throw failure('data')
if (data.status === 'ok') {
  try {
    start(data)
  } catch (e) {
    throw failure('exception', e)
  }
}
