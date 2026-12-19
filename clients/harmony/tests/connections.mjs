import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { stripTypeScriptTypes } from 'node:module'

const source = name => readFileSync(new URL('../entry/src/main/ets/' + name + '.ets', import.meta.url), 'utf8')
  .replace(/^import .*$/gm, '').replaceAll('export ', '')
const logic = source('core/Connections')
// 只移除 ArkUI 装饰器与视图，直接执行面板的刷新、确认和断开逻辑。
const panel = source('components/ConnectionPanel').split('  @Builder')[0]
  .replace('struct ConnectionPanel', 'class ConnectionPanel').replace(/@\w+(?:\('[^']+'\))?\s*/g, '') + '}'
let confirm
const { ConnectionBook, FlowOptions, selectFlows, ConnectionPanel } = Function('confirmAction', 'message',
  stripTypeScriptTypes(logic + '\n' + panel) + '\nreturn {ConnectionBook, FlowOptions, selectFlows, ConnectionPanel}')(
  (label, run) => { confirm = run }, e => e.message)

const start = Date.parse('2026-01-01T00:00:00Z')
const flow = (id, ip = '10.0.0.1', network = 'tcp') => ({
  id, metadata: { sourceIP: ip, network, type: 'Tun', sourcePort: '12345', destinationIP: '1.1.1.1',
    destinationPort: '443', host: id + '.example', process: 'Browser' },
  rule: 'DomainSuffix', rulePayload: 'test.org', chains: ['HK', 'Auto'], download: 100, upload: 50,
  start: new Date(start).toISOString()
})
const book = new ConnectionBook()
const a = flow('a')
const b = flow('b', '10.0.0.1', 'udp')
const c = flow('c', '10.0.0.10')
const d = flow('d', 'fe80::1')
book.update([a, b, c, d, flow('e', ''), a], start)
const options = new FlowOptions(book.active, '', '')
assert.deepEqual(options.sources, ['全部来源', '10.0.0.1 · 2', '10.0.0.10 · 1', 'fe80::1 · 1'])
assert.deepEqual(options.chains, ['全部链路', '经由 HK', '经由 Auto'])
assert.match(book.active[3].route, /\[fe80::1\]:12345/)
for (const term of ['A.EXAMPLE', '1.1.1.1', '10.0.0.1', '12345', '443', 'suffix', 'TEST.ORG', 'hk', 'browser']) {
  assert.deepEqual(selectFlows(book.active, '10.0.0.1', 'TCP', 'Auto', term, '最新').map(f => f.data.id), ['a'])
}
assert.equal(selectFlows(book.active, '', 'UDP', 'H', '', '最新').length, 0)
book.update([{ ...b, upload: 250, download: 10 }, { ...a, download: 700 }, flow('z')], start + 2000)
assert.equal(book.active[0].down, 0)
assert.equal(book.active[0].up, 100)
assert.equal(book.active[1].down, 300)
assert.equal(book.active[2].down, 0)
for (const [order, first] of [['下载速率','a'], ['上传速率','b'], ['总下载','a'], ['总上传','b'], ['域名','a']]) {
  assert.equal(selectFlows(book.active, '', '全部', '', '', order)[0].data.id, first)
}
book.update([], start + 4000)
book.update([], start + 6000)
assert.equal(book.history.length, 6)
assert.equal(book.history[1].duration(), '2秒')
assert.equal(book.history[1].down, 0)
assert.equal(selectFlows(book.history, '', '全部', '', '', '最新')[0].closed, start + 4000)
assert.equal(new FlowOptions(book.active, '10.0.0.1', '').sources[1], '10.0.0.1 · 0')
book.update([a], start + 8000)
assert(!book.history.some(f => f.data.id === 'a'))
book.update(Array.from({ length: 205 }, (_, i) => flow('old' + i)), start + 9000)
book.update([b], start + 10000)
book.update([], start + 11000)
assert.equal(book.history.length, 200)
assert.equal(book.history[0].data.id, 'b')

const ui = new ConnectionPanel()
ui.visible = true
ui.mounted = true
ui.paused = true
const deleted = []
const matches = Array.from({ length: 65 }, (_, i) => flow(String(i)))
ui.api = {
  connections: async () => ({ connections: [...matches, c] }),
  close: async (_, id) => {
    deleted.push(id)
    if (id === '4') throw Error('offline')
  }
}
await ui.refresh()
ui.source = '10.0.0.1'
ui.filter()
ui.confirmFiltered()
assert.deepEqual(deleted, [])
matches.push(flow('late'))
await ui.refresh()
confirm()
await new Promise(resolve => setImmediate(resolve))
assert.deepEqual(deleted, matches.slice(0, 65).map(f => f.id))
assert.match(ui.feedback, /失败 1/)
assert.equal(ui.timer, -1)
ui.api.connections = async () => ({})
await ui.refresh()
assert.equal(ui.book.history.length, 0)
assert.match(ui.errorText, /缺少连接列表/)
ui.api.connections = async () => ({ connections: 'bad' })
await ui.refresh()
assert.equal(ui.book.history.length, 0)
assert.match(ui.errorText, /格式错误/)
ui.api.connections = async () => ({ connections: null })
const pending = ui.refresh(true)
ui.stopTimer()
await pending
assert.equal(ui.book.active.length, 67)
await ui.refresh()
assert.equal(ui.book.history.length, 67)
ui.paused = false
ui.schedule()
assert.notEqual(ui.timer, -1)
ui.visible = false
ui.schedule()
assert.equal(ui.timer, -1)
ui.view = '已关闭'
await ui.disconnect(['a'], false)
assert.equal(deleted.length, 65)
console.log('PASS · 来源 IP、组合搜索、六种排序、速率、关闭历史、刷新与批量断开')
