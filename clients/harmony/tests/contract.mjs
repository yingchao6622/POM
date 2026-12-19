// Node 22.13+。只替换系统网络边界，执行工程中的模型、路由和序列化代码。
import { readFileSync, readdirSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'
import assert from 'node:assert/strict'
import { fileURLToPath } from 'node:url'

process.chdir(fileURLToPath(new URL('..', import.meta.url)))
const read = file => readFileSync(file, 'utf8')
const root = 'entry/src/main/ets/'
const files = readdirSync('.', { recursive: true }).filter(f => !/(^|\/)(build|oh_modules|\.hvigor)\//.test(f))
for (const file of files.filter(f => /\.json5?$/.test(f))) JSON.parse(read(file))
for (const file of files.filter(f => f.endsWith('.ets'))) {
  const code = read(file)
  assert.doesNotMatch(code, /\b(any|unknown)\b|\.\.\.|\b(let|const)\s*[\[{]|\[\w+:\s*string\]/)
  for (const match of code.matchAll(/from '([.][^']+)'/g)) {
    read(fileURLToPath(new URL('../' + file + '/../' + match[1] + '.ets', import.meta.url)))
  }
}
const colors = ['base', 'dark'].map(mode => JSON.parse(read('entry/src/main/resources/' + mode + '/element/color.json')).color.map(c => c.name))
for (const file of files.filter(f => f.endsWith('.ets'))) {
  for (const match of read(file).matchAll(/app\.color\.(\w+)/g)) {
    colors.forEach(names => assert(names.includes(match[1])))
  }
}
const load = (file, bindings = {}) => {
  const src = stripTypeScriptTypes(read(root + file + '.ets').replace(/^import .*$/gm, ''))
  const names = Array.from(src.matchAll(/export (?:class|function) (\w+)/g), m => m[1])
  return Function(...Object.keys(bindings), src.replaceAll('export ', '') + '\nreturn {' + names.join(',') + '}')(...Object.values(bindings))
}
const M = load('models/Models')
let status = 200
let body = '{"ok":true,"data":{}}'
const calls = []
let disposed = 0
function record(url, method, headers, data) {
  assert.equal(headers.Authorization, 'Bearer test')
  calls.push([method + ' ' + url.replace('https://pom', '').split('?')[0], data ? JSON.parse(data) : null, url])
}
const http = {
  HttpDataType: { STRING: 1 },
  RequestMethod: Object.fromEntries(['GET','PUT','DELETE','POST'].map(k => [k,k])),
  createHttp: () => ({
    request(url, opts) {
      record(url, opts.method, opts.header, opts.extraData)
      return { responseCode: status, result: body }
    },
    destroy() { disposed++ }
  })
}
const rcp = {
  Request: class { constructor(url) { this.url = url } },
  createSession: () => ({
    fetch(req) {
      record(req.url, req.method, req.headers, req.content)
      return { statusCode: status, toString: () => body }
    },
    close() { disposed++ }
  })
}
const { ApiClient } = load('core/ApiClient', { http, rcp, M })
const a = new ApiClient('https://pom', 'test')
const id = 'device'
await a.overview()
await a.devices()
await a.series(id, 'cpu_pct', '1h')
await a.cluster(id)
await a.action(id, { node: 'node', type: 'qemu', vmid: 101 }, 'start')
await a.nas(id)
await a.dismiss(id, 'uuid')
await a.router(id)
await a.toggle(id, 'name', true)
await a.wrt(id)
await a.status(id)
await a.proxies(id)
await a.select(id, 'group', 'HK 01')
await a.delay(id, 'name')
await a.groupDelay(id, 'group')
await a.connections(id)
await a.closeAll(id)
await a.close(id, 'id')
await a.rules(id)
for (const kind of ['proxies','rules']) {
  await a.providers(id, kind)
  await a.update(id, kind, 'name')
}
await a.config(id, 'tun', true)
for (const op of ['reload','flush-fakeip','flush-dns']) await a.maintain(id, op)
await a.alerts()
await a.test()
const config = {
  id, name: 'Home', type: 'mikrotik', url: 'https://router', username: 'admin',
  enabled: false, insecure_skip_verify: true
}
const saved = { ...config, has_password: true, has_token: false, has_api_key: false }
body = JSON.stringify({ ok: true, data: [saved] })
const [item] = await a.deviceConfigs()
assert.deepEqual(item, saved)
const draft = new M.DeviceDraft(item)
body = JSON.stringify({ ok: true, data: saved })
assert.deepEqual(await a.createDevice(draft, 'pass'), saved)
assert.deepEqual(calls.at(-1)[1], { ...config, password: 'pass' })
draft.enabled = true
await a.updateDevice(draft, '')
assert.deepEqual(calls.at(-1)[1], { ...config, enabled: true })
body = '{"ok":true,"data":{}}'
await a.deleteDevice(id)
const offline = { online: false, latency_ms: 25, error: 'timeout' }
body = JSON.stringify({ ok: true, data: offline })
assert.deepEqual(await a.testDevice(id), offline)
assert.equal(calls.at(-1)[1], null)
const expected = Array.from(read('../../docs/architecture.md').matchAll(/^- `(\w+ \/api\/v1\/[^?`]+)/gm),
  m => m[1].replace('{device_id}',id).replace('{type}','qemu').replace('{vmid}','101').replace(/[{}]/g,''))
for (const row of read('../../docs/architecture.md').matchAll(/^\| (\w+) \| `(\/api\/v1\/devices[^`]*)`/gm)) {
  expected.push(row[1] + ' ' + row[2].replace('{id}', id))
}
assert.equal(expected.length, 34)
assert.deepEqual(calls.map(c => c[0]), expected)
assert.deepEqual(calls[4][1], { action: 'start' })
assert.deepEqual(calls[8][1], { disabled: true })
assert.deepEqual(calls[12][1], { name: 'HK 01' })
assert.deepEqual(calls[23][1], { tun: { enable: true } })
assert.match(calls[2][2], /device_id=device&metric=cpu_pct&range=1h/)
assert.match(calls[13][2], /timeout=5000/)
for (const [type, key] of Object.entries({ pve: 'token', openclash: 'token', truenas: 'api_key', openwrt: 'password' })) {
  draft.type = type
  draft.id = 'edge 1'
  await a.updateDevice(draft, 'new')
  assert.deepEqual(calls.at(-1)[1], { ...config, type, id: draft.id, enabled: true, [key]: 'new' })
  assert.match(calls.at(-1)[2], /devices\/edge%201$/)
  await a.updateDevice(draft)
  assert.equal(key in calls.at(-1)[1], false)
}
await a.select(id, 'A / B', 'node')
assert.match(calls.at(-1)[2], /A%20%2F%20B/)
status = 401
body = '{"ok":false,"error":{"code":"AUTH","message":"denied"}}'
await assert.rejects(a.overview(), /401.*denied/)
await assert.rejects(a.config(id, 'ipv6', true), /401.*denied/)
body = '<html>'
await assert.rejects(a.overview(), /JSON/)
assert.equal(disposed, calls.length)
const sockets = []
const webSocket = { createWebSocket() {
  const socket = {
    on(k, cb) { this[k === 'close' ? 'closed' : k] = cb },
    connect(url, opts) {
      assert.equal(url, 'wss://pom/ws/stream?channels=overview,traffic,logs')
      assert.equal(opts.header.Authorization, 'Bearer test')
      return Promise.resolve(true)
    },
    close() { return Promise.resolve() }
  }
  sockets.push(socket)
  return socket
} }
const events = []
const { WsClient } = load('core/WsClient', { webSocket, parseEvent: M.parseEvent })
const ws = new WsClient(a, {
  connected: ok => events.push(ok), overview: () => events.push('overview'),
  logs: () => events.push('logs'), traffic: () => events.push('traffic')
})
ws.start()
sockets[0].open()
sockets[0].message(null, 'broken')
for (const channel of ['overview','traffic','logs']) {
  sockets[0].message(null, JSON.stringify({ channel, device_id: id, ts: 'now', payload: {} }))
}
sockets[0].error()
sockets[0].closed()
await new Promise(resolve => setTimeout(resolve, 1100))
assert.equal(sockets.length, 2)
ws.stop()
sockets[1].closed()
assert.deepEqual(events, [true, 'overview', 'traffic', 'logs', false])
console.log('PASS · resources, syntax patterns, 34 REST routes, envelopes, disposal, WS dispatch and reconnect')

await import('./connections.mjs')
