/* HTML を組み立てる。値は esc を通す */
import { ICONS } from './icons.js'
import {
  CONTRACT_LABEL as CON, FIELD, POS, byNo, canPlay, cost, defList, defText, fieldCost, fieldTotals, filled,
  fullName, isOutside, mainNo, poolName, problems, stam, totals, view,
} from './calc.js'

export const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]))

export function createViews({ model, config }) {
  const { comp } = model
  const icons = config.icons !== 'none'
  const ic = (n) => (icons ? `<svg class="i" viewBox="0 0 24 24" aria-hidden="true"><path d="${ICONS[n]}"/></svg>` : '')
  /* アイコンだけのボタンは、アイコンを出さない設定では記号にする */
  const only = (n, glyph) => (icons ? ic(n) : `<span class="glyph" aria-hidden="true">${glyph}</span>`)
  const role = (k) => (k === 'two' ? 'two' : k === 'fld' ? 'fld' : 'pit')
  const roleIcons = (k) => (icons ? `<span class="ri">${role(k) === 'two' ? ic('ball') + ic('bat') : ic(k === 'fld' ? 'bat' : 'ball')}</span>` : '')
  const owTag = () => `<span class="ow">${ic('earth')}外</span>`
  const outside = (e, team) => !!comp.outside && isOutside(model, e, team.type)
  const get = (id) => model.byId.get(id)
  const no = (e) => `<span class="no n">${esc(mainNo(e))}</span>${esc(e.name)}${e.variant ? `<em>${esc(e.variant)}</em>` : ''}`

  /* プールの区切り。並びがプール順の時だけ出す */
  const poolHead = (e, prev, n, tag = 'li') => (prev && prev.pool === e.pool ? '' : `<${tag} class="pool">${esc(poolName(model, e))} <span class="n">${n}人</span></${tag}>`)

  function list(hit, { team, filter, sort, cmp }) {
    const inTeam = new Set(team.m.map((m) => m[0]))
    const chars = new Set(comp.uniqueCharacter ? team.m.map((m) => get(m[0]).char) : [])
    const perPool = new Map()
    for (const e of hit) perPool.set(e.pool, (perPool.get(e.pool) ?? 0) + 1)
    return hit.map((e, i) => {
      const head = sort === 'no' ? poolHead(e, hit[i - 1], perPool.get(e.pool)) : ''
      const on = inTeam.has(e.id)
      const w = view(e, filter)
      const others = Object.keys(e.con).filter((k) => k !== w.k).map((k) => CON[k] + ' ' + e.con[k])
      return head + `<li data-id="${esc(e.id)}">
<div class="c n">${w.v ?? '-'}<small class="role ${role(w.k)}">${roleIcons(w.k)}${CON[w.k]}</small></div>
<button class="who" data-act="open"><div class="nm">${no(e)}${on ? '<span class="tag">編成中</span>' : chars.has(e.char) ? '<span class="tag">同キャラ</span>' : ''}</div>
<div class="meta n">${defText(e, filter.pos).map((t) => `<span>${esc(t)}</span>`).join('') || '<span>守備 -</span>'}</div>
<div class="meta n"><span>${e.throws || '-'}投${e.bats || '-'}打</span><span>走${e.speed ?? '-'}</span>${stam(e) ? `<span>${esc(stam(e))}</span>` : ''}<span>${esc(poolName(model, e))}</span>${outside(e, team) ? owTag() : ''}${others.length ? `<span>${others.join(' ')}</span>` : ''}</div></button>
<button class="ic" data-act="cmp" aria-pressed="${cmp.includes(e.id)}" aria-label="${esc(e.name)} を見比べに入れる">${ic('cmp')}<small>見比べ</small></button>
<button class="ic" data-act="add" aria-pressed="${on}" aria-label="${esc(e.name)} を${on ? '外す' : '編成に入れる'}">${on ? only('del', '−') : only('add', '＋')}</button></li>`
    }).join('')
  }

  function sum(t) {
    const cell = (label, val, bad, cls = '') => `<div class="${cls}${bad ? ' bad' : ''}">${label} <b class="n">${val}</b></div>`
    const capped = comp.totalCap !== null
    const over = capped && t.total > comp.totalCap
    return cell('合計', capped ? `${t.total}/${comp.totalCap}` : t.total, over, 'main') +
      (capped ? cell('残り', comp.totalCap - t.total, over, 'main') : '') +
      '<i></i>' +
      cell('1軍コスト', `${t.first}/${t.cap}`, t.first > t.cap) +
      cell('1軍', `${t.n1}/${comp.firstSquad.max}`, t.n1 > comp.firstSquad.max) +
      cell('人数', `${t.n}/${comp.roster.max}`, t.n > comp.roster.max) +
      (comp.outside ? cell('外の世界', `${t.out.length}/${comp.outside.max}`, t.out.length > comp.outside.max || t.outBal) : '') +
      (comp.uniqueCharacter ? cell('同キャラ', `${t.dup.length}件`, t.dup.length > 0) : '')
  }

  const tabLabel = (t) => `組む ${t.total}${comp.totalCap === null ? '' : '/' + comp.totalCap}` + (problems(model, t).length ? ' !' : '')

  function warn(t) {
    return problems(model, t).map((s) => `<div>${esc(s)}</div>`).join('') +
      `<p class="sub warnline">${comp.outside ? `<span>外の世界 投${t.op} 野${t.of}</span>` : ''}<span>最低 ${comp.roster.min}人</span><span>1軍最低 ${comp.firstSquad.min}人</span>${t.unknown ? `<span>コスト「-」${t.unknown}人</span>` : ''}</p>`
  }

  const board = (team) => POS.map((pos) => {
    const n = filled(model, team, pos)
    return `<button data-board="${pos}" class="${n ? '' : 'empty'}"><span>${pos}</span><span class="n">${n ? n + '人' : '空き'}</span></button>`
  }).join('')

  function fieldHead(team) {
    const f = fieldTotals(model, team)
    return `<b class="n${f.total > comp.fieldCapReference ? ' bad' : ''}">${f.total}/${comp.fieldCapReference}</b><span class="sub n">${f.n}/${FIELD.length}人${f.unknown ? `・コスト「-」${f.unknown}人` : ''}</span>`
  }

  function fieldBoard(team) {
    const used = Object.values(team.f)
    const order = byNo(model)
    return FIELD.map((pos) => {
      const cur = team.f[pos] || ''
      const opts = team.m.filter((m) => canPlay(model, m, pos) && (m[0] === cur || !used.includes(m[0]))).sort((a, b) => order(get(a[0]), get(b[0])))
      const m = cur && team.m.find((x) => x[0] === cur)
      const v = m ? fieldCost(get(cur), m[1]) : null
      return `<div class="fp"><b>${pos}</b><select data-fpos="${pos}" aria-label="${pos} に出す人"><option value="">-</option>${opts.map(([id, k]) => {
        const e = get(id)
        return `<option value="${esc(id)}"${id === cur ? ' selected' : ''}>${esc(mainNo(e))} ${esc(fullName(e))}　${fieldCost(e, k) ?? '-'}</option>`
      }).join('')}</select><span class="c n">${m ? v ?? '-' : ''}</span></div>`
    }).join('')
  }

  function members(team) {
    const t = totals(model, team)
    const order = byNo(model)
    return [1, 2].map((sq) => {
      const ms = team.m.filter((m) => m[2] === sq).sort((a, b) => order(get(a[0]), get(b[0])))
      if (!ms.length) return `<h2>${sq}軍 <span class="n">0人</span></h2>`
      const total = ms.reduce((s, [id, k]) => s + (cost(get(id), k) ?? 0), 0)
      return `<h2>${sq}軍 <span class="n">${ms.length}人・${total}</span></h2>` + ms.map(([id, k], i) => {
        const e = get(id)
        const ks = Object.keys(e.con)
        const dup = t.dup.some((a) => a.includes(e))
        return poolHead(e, i ? get(ms[i - 1][0]) : null, ms.filter((m) => get(m[0]).pool === e.pool).length, 'div') + `<div class="mem" data-id="${esc(id)}">
<button class="who" data-act="open"><div class="nm">${no(e)}</div><div class="meta n">${defText(e).map((x) => `<span>${esc(x)}</span>`).join('')}${outside(e, team) ? owTag() : ''}${dup ? `<span class="bad">${ic('dup')}同キャラ</span>` : ''}</div></button>
<div class="con ${role(k)}">${roleIcons(k)}${ks.length > 1 ? `<select data-con aria-label="${esc(e.name)} の契約">${ks.map((x) => `<option value="${x}"${x === k ? ' selected' : ''}>${CON[x]}</option>`).join('')}</select>` : `<span>${CON[k] || ''}</span>`}</div>
<div class="c n">${cost(e, k) ?? '-'}</div>
<button class="ic" data-act="squad" aria-label="${esc(e.name)} を${sq === 1 ? 2 : 1}軍へ">${ic(sq === 1 ? 'down' : 'up')}<small>${sq === 1 ? 2 : 1}軍</small></button>
<button class="ic" data-act="add" aria-label="${esc(e.name)} を外す">${only('del', '−')}</button></div>`
      }).join('')
    }).join('')
  }

  const tray = (cmp) => (cmp.length ? `<span>見比べ ${cmp.length}/3　${cmp.map((id) => esc(get(id).name)).join('・')}</span><button data-tray="open"${cmp.length < 2 ? ' disabled' : ''}>${ic('cmp')}開く</button><button data-tray="clear">${ic('close')}解除</button>` : '')

  const img = (c, e) => `<img src="./img/${encodeURIComponent(c.image)}" alt="${esc(e.name)} ${c.kind}カード" width="400" height="541">`

  /* 項目の並び。狭い列でも項目の間で折り返す */
  const items = (a) => (a.length ? `<span class="items">${a.map((x) => `<span>${x}</span>`).join('')}</span>` : '-')

  function facts(e, team) {
    const j = (a) => (a.length ? a.join('、') : '-')
    const per = (f) => e.cards.map((c) => (e.cards.length > 1 ? c.kind + ': ' : '') + f(c)).join('<br>')
    return [
      ['コスト', items(Object.keys(e.con).map((k) => `${CON[k]} <b class="n">${e.con[k]}</b>`))],
      ['背番号', esc([...new Set(e.cards.map((c) => c.no))].join(' / '))],
      ['守備', items(defText(e).map(esc))],
      ['肩', items(defList(e).filter((p) => e.defense[p][2]).map((p) => p + ' ' + esc(e.defense[p][2])))],
      ['条件守備', esc(j(e.cond))],
      ['投打', `${e.throws || '-'}投${e.bats || '-'}打`],
      ['疲労P', esc(stam(e)) || '-'],
      ['走力', per((c) => esc(c.speed || '-'))], ['バント', per((c) => esc(c.bunt || '-'))], ['盗塁', per((c) => esc(c.steal || '-'))], ['けが', per((c) => esc(c.injury || '-'))],
      ['特徴', per((c) => esc(j(c.traits)))], ['特殊', per((c) => esc(j(c.abil)))],
      ['プール', esc(poolName(model, e))], ['セット', esc(e.setName) + (outside(e, team) ? ` ${ic('earth')}外の世界` : '')]]
  }

  function detail(e, team) {
    const on = team.m.some((m) => m[0] === e.id)
    return `<div class="dh"><b>${esc(mainNo(e))} ${esc(e.name)} ${esc(e.variant)}</b><span class="row nowrap"><button data-d="add">${on ? ic('del') + '編成から外す' : ic('add') + '編成に入れる'}</button><button data-d="close">${ic('close')}閉じる</button></span></div>
<div class="imgs">${e.cards.map((c) => img(c, e)).join('')}</div>
<table>${facts(e, team).map(([k, v]) => `<tr><th>${k}</th><td>${v}</td></tr>`).join('')}</table>`
  }

  function compare(ids, team) {
    const es = ids.map(get)
    const cols = `c${es.length}`
    const rows = es.map((e) => facts(e, team))
    return `<div class="dh"><b>見比べ</b><button data-d="close">${ic('close')}閉じる</button></div>
<div class="cmp ${cols}">${es.map((e) => `<div><div class="h">${esc(e.name)} ${esc(e.variant)}</div>${e.cards.map((c) => `<button class="zb" data-zoom aria-label="${esc(e.name)} ${c.kind}カードを拡大">${img(c, e)}</button>`).join('')}</div>`).join('')}</div>
${rows[0].map(([k], i) => `<div class="crow"><div class="sub ck">${k}</div><div class="cv ${cols}">${rows.map((r) => `<div>${r[i][1]}</div>`).join('')}</div></div>`).join('')}`
  }

  return { ic, list, sum, tabLabel, warn, board, fieldHead, fieldBoard, members, tray, detail, compare }
}
