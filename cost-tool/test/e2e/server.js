/* 試験の中だけで起こす配信。本番の nginx の代わりに、置き場のパスと CSP を再現する。合言葉は配る側の試験が受け持つ */
import { createServer } from 'node:http'
import { readFile } from 'node:fs/promises'
import { fileURLToPath } from 'node:url'
import { extname, join, normalize } from 'node:path'

const root = fileURLToPath(new URL('../../', import.meta.url))
export const CSP = "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; connect-src 'self'; form-action 'none'; base-uri 'none'; frame-ancestors 'none'"
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json', '.txt': 'text/plain; charset=utf-8', '.svg': 'image/svg+xml', '.webp': 'image/webp' }

export async function startServer({ base = '/cost/', dataDir = join(root, 'test/fixtures/data') } = {}) {
  /* status: 置き場からの相対パス(末尾が / なら前方一致)ごとの失敗の応答。once は最初の 1 回だけ */
  const state = { requests: [], status: {}, once: {} }
  const handle = async (req, res) => {
    const path = new URL(req.url, 'http://x').pathname
    state.requests.push(path)
    const send = (status, body = '', type = 'text/plain') => {
      res.writeHead(status, {
        'Content-Type': type, 'Content-Security-Policy': CSP, 'Referrer-Policy': 'no-referrer', 'X-Robots-Tag': 'noindex', 'Cache-Control': 'no-store',
      })
      res.end(body)
    }
    if (!path.startsWith(base)) return send(404)
    const rel = normalize(path.slice(base.length) || '.')
    if (state.once[rel]) {
      const status = state.once[rel]
      delete state.once[rel]
      return send(status)
    }
    const failed = Object.entries(state.status).find(([k]) => (k.endsWith('/') ? rel.startsWith(k) : rel === k))
    if (failed) return send(failed[1])
    let file
    if (rel === '.') file = join(root, 'app/index.html')
    else if (rel.startsWith('data/')) file = join(dataDir, rel.slice(5))
    else if (rel.startsWith('img/')) file = join(root, 'test/fixtures/dummy-card.webp')
    else file = join(root, 'app', rel)
    try {
      send(200, await readFile(file), TYPES[extname(file)] ?? 'application/octet-stream')
    } catch {
      send(404)
    }
  }
  const server = createServer((req, res) => handle(req, res).catch((e) => {
    console.error('試験の配信の失敗', req.url, e)
    res.destroy()
  }))
  await new Promise((r) => server.listen(0, '127.0.0.1', r))
  const { port } = server.address()
  return {
    state,
    port,
    url: `http://127.0.0.1:${port}${base}`,
    close: () => new Promise((r) => { server.closeAllConnections(); server.close(r) }),
  }
}
