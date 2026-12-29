import assert from 'node:assert/strict'
import { parseJson, pickAuthenticatedEntryUrl, resolveAuthenticatedLocalUrl } from '../lib/index.js'

const base = 'http://127.0.0.1:7979'

assert.equal(
  pickAuthenticatedEntryUrl([
    { label: 'other', url: 'https://example.test/?token=foreign' },
    { label: 'wrong path', url: 'http://127.0.0.1:7979/other?token=wrong' },
    { label: 'two tokens', url: 'http://127.0.0.1:7979/?token=a&token=b' },
    { label: 'empty token', url: 'http://127.0.0.1:7979/?token=' },
    { label: 'broken', url: 'not a url' },
    { label: 'dsh web', url: 'http://127.0.0.1:7979/?token=expected' },
  ], base),
  'http://127.0.0.1:7979/?token=expected',
  'selects only a single non-empty token on the requested origin and path',
)
assert.equal(pickAuthenticatedEntryUrl([], base), undefined, 'reports no entry when no provider ran')
console.log('ok - entry URL selection ignores foreign, malformed and multi-token entries')

const calls = []
const ctx04 = {
  webServer: { protocol: 'http:', port: 7979 },
  emit(target, name, baseUrl, entries) {
    calls.push({ target, name, baseUrl, entries })
    entries.push({ label: 'dsh web', url: `${baseUrl}/?token=from-entry-event` })
  },
}
const resolved04 = resolveAuthenticatedLocalUrl({
  ctx: ctx04,
  webServer: ctx04.webServer,
  connection: { /* DSH 0.4 no longer has authenticatedUrl */ },
  baseUrl: base,
})
assert.equal(resolved04, 'http://127.0.0.1:7979/?token=from-entry-event')
assert.equal(calls.length, 1)
assert.equal(calls[0].target, ctx04.webServer, 'event is scoped to the webServer service')
assert.equal(calls[0].name, 'webserver/entry-url')
assert.equal(calls[0].baseUrl, base)
console.log('ok - DSH 0.4 resolves the launch-token URL through webserver/entry-url')

const legacy = resolveAuthenticatedLocalUrl({
  ctx: ctx04,
  webServer: ctx04.webServer,
  connection: { authenticatedUrl: (url) => `${url}/?token=legacy` },
  baseUrl: base,
})
assert.equal(legacy, 'http://127.0.0.1:7979/?token=legacy')
console.log('ok - older hosts keep using connection.authenticatedUrl')

assert.throws(() => resolveAuthenticatedLocalUrl({
  ctx: { emit() {} },
  webServer: ctx04.webServer,
  connection: {},
  baseUrl: base,
}), /did not provide an authenticated entry URL/)
console.log('ok - missing provider fails clearly instead of returning a tokenless URL')

console.log('web-url: 4 cases passed')

assert.deepEqual(
  parseJson('\uFEFF{"ok":true,"actual":"0.4.0-rc.2"}'),
  { ok: true, actual: '0.4.0-rc.2' },
  'PowerShell UTF-8 BOM install results are readable',
)
console.log('ok - parseJson tolerates the UTF-8 BOM written by Windows PowerShell')
console.log('json: 1 case passed')
