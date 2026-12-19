export interface Device {
  id: string
  name: string
  type: string
  online: boolean
  last_seen: string | null
  latency_ms: number
  error: string
}

export interface Point {
  ts: string
  avg: number
  min: number
  max: number
}

export interface Series {
  device_id: string
  metric: string
  range: string
  resolution: string
  unit: string
  points: Point[]
}

export interface Alert {
  id: number
  device_id: string
  rule: string
  level: string
  message: string
  timestamp: string
}

export interface Cluster {
  nodes: PveNode[]
  resources: Guest[]
  storages: Record<string, Object>[]
}

export interface PveNode {
  name: string
  status: string
  cpu_pct: number
  mem_used: number
  mem_total: number
  disk_used: number
  disk_total: number
  uptime: number
  load_avg: number[]
}

export interface Guest {
  vmid: number
  name: string
  type: string
  node: string
  status: string
  cpu_pct: number
  mem_used: number
  mem_total: number
  net_in: number
  net_out: number
  disk_read: number
  disk_write: number
  uptime: number
}

export interface NAS {
  hostname: string
  version: string
  uptime_sec: number
  cpu_pct: number
  mem_used: number
  mem_total: number
  pools: Pool[]
  disks: Disk[]
  alerts: NASAlert[]
}

export interface Pool {
  name: string
  status: string
  healthy: boolean
  used_bytes: number
  total_bytes: number
  used_pct: number
}

export interface Disk {
  name: string
  model: string
  serial: string
  size_bytes: number
  temp_c: number
  smart_status: string
}

export interface NASAlert {
  uuid: string
  level: string
  formatted: string
  datetime: string
  dismissed: boolean
}

export interface Router {
  identity: string
  board_name: string
  version: string
  uptime: string
  cpu_load: number
  mem_used: number
  mem_total: number
  temp_c: number
  interfaces: Port[]
  dhcp_leases: Record<string, Object>[]
}

export interface Port {
  name: string
  type: string
  running: boolean
  disabled: boolean
  rx_bps: number
  tx_bps: number
  rx_bytes: number
  tx_bytes: number
  link_downs: number
}

export interface Wrt {
  hostname: string
  model: string
  release: string
  uptime_sec: number
  load: number[]
  mem_used: number
  mem_total: number
  temp_c: number
  interfaces: Port[]
}

export interface Clash {
  version: string
  mode: string
  allow_lan: boolean
  log_level: string
  ipv6: boolean
  tun_enabled: boolean
  memory_bytes: number
  up_bps: number
  down_bps: number
  connections_count: number
  upload_total: number
  download_total: number
}

export interface Summary {
  devices_online: number
  devices_total: number
  nodes_total: number
  vm_total: number
  lxc_total: number
  alerts_count: number
  openclash_up_bps: number
  openclash_down_bps: number
  openclash_mode: string
  truenas_healthy: boolean
}

export interface Overview {
  devices: Device[]
  summary: Summary
}

interface ApiFailure {
  code: string
  message: string
}

interface Envelope<T> {
  ok: boolean
  timestamp: string
  data?: T
  error?: ApiFailure
}

export function unwrap<T>(status: number, body: string): T {
  let result: Envelope<T>
  try {
    result = JSON.parse(body) as Envelope<T>
  } catch {
    throw new Error('HTTP ' + status + ' · 响应不是 JSON，请检查服务地址')
  }
  if (!result?.ok || status < 200 || status >= 300 || result.data === undefined) {
    throw new Error('HTTP ' + status + ' · ' + (result?.error?.code ?? '') + ' ' +
      (result?.error?.message ?? '响应格式异常'))
  }
  return result.data
}

export interface HistoryItem {
  time: string
  delay: number
}

export interface ProxyItem {
  name: string
  type: string
  alive?: boolean
  udp?: boolean
  history?: HistoryItem[]
  all?: string[]
  now?: string
}

export interface ProxyList {
  proxies: Record<string, ProxyItem>
}

export interface Delay {
  delay_ms: number
}

export interface Delays {
  delays: Record<string, number>
}

interface Metadata {
  process?: string
  network: string
  type: string
  host: string
  sourceIP: string
  destinationIP: string
  sourcePort: string
  destinationPort: string
}

export interface Connection {
  id: string
  metadata: Metadata
  chains: string[]
  upload: number
  download: number
  start: string
  rule: string
  rulePayload?: string
}

export interface Connections {
  uploadTotal: number
  downloadTotal: number
  connections: Connection[]
}

export interface Rule {
  type: string
  payload: string
  proxy: string
}

export interface Rules {
  rules: Rule[]
}

export interface Provider {
  name: string
  vehicleType: string
  updatedAt: string
  ruleCount?: number
  proxies?: ProxyItem[]
}

export interface Providers {
  providers: Record<string, Provider>
}

export interface Traffic {
  up_bps?: number
  down_bps?: number
  rx_bps?: number
  tx_bps?: number
}

export interface LogLine {
  type: string
  payload: string
}

export interface StreamEvent {
  channel: string
  device_id: string
  ts: string
  payload: Object
}

export function parseEvent(raw: string): StreamEvent {
  const event = JSON.parse(raw) as StreamEvent
  if (!event?.payload || !event.channel || !event.ts) {
    throw new Error('无效实时消息')
  }
  return event
}

export class LiveLog {
  public id: string
  public line: string

  constructor(id: string, line: string) {
    this.id = id
    this.line = line
  }
}

export interface DeviceConfig {
  id: string
  name: string
  type: string
  url: string
  username: string
  enabled: boolean
  insecure_skip_verify: boolean
  has_password: boolean
  has_token: boolean
  has_api_key: boolean
}

export interface DeviceTest {
  online: boolean
  latency_ms: number
  error: string
}

export class DeviceDraft {
  id: string = ''
  name: string = ''
  type: string = 'pve'
  url: string = ''
  username: string = ''
  enabled: boolean = true
  insecure_skip_verify: boolean = false

  constructor(source?: DeviceConfig) {
    if (source) {
      this.id = source.id
      this.name = source.name
      this.type = source.type
      this.url = source.url
      this.username = source.username
      this.enabled = source.enabled
      this.insecure_skip_verify = source.insecure_skip_verify
    }
  }

  body(secret: string): string {
    const data: Record<string, string | boolean> = {
      'id': this.id.trim(), 'name': this.name.trim() || this.id.trim(), 'type': this.type,
      'url': this.url.trim(), 'username': this.username.trim(), 'enabled': this.enabled,
      'insecure_skip_verify': this.insecure_skip_verify
    }
    if (secret.length > 0) {
      const key = this.type === 'truenas' ? 'api_key' :
        this.type === 'openwrt' || this.type === 'mikrotik' ? 'password' : 'token'
      data[key] = secret
    }
    return JSON.stringify(data)
  }
}
