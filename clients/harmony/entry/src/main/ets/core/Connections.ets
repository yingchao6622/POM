import { Connection } from '../models/Models'

function endpoint(ip: string, port: string): string {
  return (ip && ip.includes(':') ? '[' + ip + ']' : ip || '—') + ':' + (port || '—')
}

export class Flow {
  data: Connection
  title: string
  route: string
  rule: string
  path: string
  search: string
  started: number
  seconds: number
  down: number = 0
  up: number = 0
  closed: number = 0

  constructor(c: Connection, now: number, elapsed: number, previous?: Flow) {
    this.data = c
    const m = c.metadata
    this.title = m.host || m.destinationIP || '—'
    this.route = endpoint(m.sourceIP, m.sourcePort) + ' → ' + endpoint(m.destinationIP, m.destinationPort)
    this.rule = (c.rule || '—') + (c.rulePayload ? ' (' + c.rulePayload + ')' : '')
    this.path = (c.chains ?? []).join(' → ')
    this.search = [this.title, this.route, this.rule, this.path, m.process || ''].join(' ').toLowerCase()
    this.started = Date.parse(c.start) || 0
    this.seconds = this.started ? Math.max(0, Math.floor((now - this.started) / 1000)) : 0
    if (previous && elapsed > 0) {
      this.down = Math.max(0, c.download - previous.data.download) / elapsed
      this.up = Math.max(0, c.upload - previous.data.upload) / elapsed
    }
  }

  duration(): string {
    const s = this.seconds
    return (s >= 3600 ? Math.floor(s / 3600) + '时' : '') +
      (s >= 60 ? Math.floor(s / 60) % 60 + '分' : '') + s % 60 + '秒'
  }
}

export class ConnectionBook {
  active: Flow[] = []
  history: Flow[] = []
  private sampled: number = 0

  update(items: Connection[], now: number): void {
    const old = new Map<string, Flow>()
    this.active.forEach((f: Flow) => { old.set(f.data.id, f) })
    const next: Flow[] = []
    const ids = new Set<string>()
    for (const c of items) {
      if (!c.id || !c.metadata) {
        throw new Error('连接数据不完整')
      }
      if (!ids.has(c.id)) {
        next.push(new Flow(c, now, (now - this.sampled) / 1000, old.get(c.id)))
        ids.add(c.id)
      }
    }
    // 用最后一次看到连接的时长，避免将暂停时间算入已关闭连接。
    const ended = this.active.filter((f: Flow) => !ids.has(f.data.id)).slice(0, 200)
    ended.forEach((f: Flow) => {
      f.closed = now
      f.down = 0
      f.up = 0
    })
    this.history = ended.concat(this.history.filter((f: Flow) => !ids.has(f.data.id))).slice(0, 200)
    this.active = next
    this.sampled = now
  }
}

export class FlowOptions {
  sources: string[] = ['全部来源']
  chains: string[] = ['全部链路']
  private counts: Map<string, number> = new Map<string, number>()

  constructor(rows: Flow[], source: string, chain: string) {
    const nodes = new Set<string>()
    for (const f of rows) {
      const ip = f.data.metadata.sourceIP
      if (ip) {
        this.counts.set(ip, (this.counts.get(ip) ?? 0) + 1)
      }
      for (const node of f.data.chains ?? []) {
        nodes.add(node)
      }
    }
    // 已选条件即使暂时无匹配也保留，避免自动扩大断开范围。
    if (source && !this.counts.has(source)) {
      this.counts.set(source, 0)
    }
    if (chain) {
      nodes.add(chain)
    }
    this.counts.forEach((count: number, ip: string) => { this.sources.push(this.label(ip)) })
    nodes.forEach((node: string) => { this.chains.push('经由 ' + node) })
  }

  label(ip: string): string {
    return ip ? ip + ' · ' + (this.counts.get(ip) ?? 0) : '全部来源'
  }
}

export function selectFlows(rows: Flow[], source: string, network: string, chain: string,
  query: string, order: string): Flow[] {
  const term = query.trim().toLowerCase()
  const list = rows.filter((f: Flow) => {
    const m = f.data.metadata
    return (!source || m.sourceIP === source) && (network === '全部' || m.network?.toUpperCase() === network) &&
      (!chain || (f.data.chains ?? []).includes(chain)) && f.search.includes(term)
  })
  return list.sort((a: Flow, b: Flow): number => {
    switch (order) {
      case '上传速率': return b.up - a.up
      case '总下载': return b.data.download - a.data.download
      case '总上传': return b.data.upload - a.data.upload
      case '最新': return (b.closed || b.started) - (a.closed || a.started)
      case '域名': return a.title.localeCompare(b.title)
      default: return b.down - a.down
    }
  })
}
