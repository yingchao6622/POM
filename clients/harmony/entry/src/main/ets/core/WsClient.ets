import { webSocket } from '@kit.NetworkKit'
import { ApiClient } from './ApiClient'
import { Overview, Traffic, LogLine, parseEvent } from '../models/Models'

export interface StreamSink {
  overview: (value: Overview) => void
  traffic: (id: string, value: Traffic) => void
  logs: (id: string, value: LogLine, ts: string) => void
  connected: (online: boolean) => void
}

export class WsClient {
  private socket?: webSocket.WebSocket
  private timer: number = -1
  private delay: number = 1000

  private api: ApiClient
  private sink: StreamSink
  private deviceId: string

  constructor(api: ApiClient, sink: StreamSink, deviceId: string = '') {
    this.api = api
    this.sink = sink
    this.deviceId = deviceId
  }

  stop(): void {
    clearTimeout(this.timer)
    const old = this.socket
    this.socket = undefined
    if (old) {
      old.close().catch(() => {})
    }
  }

  private retry(ws: webSocket.WebSocket): void {
    if (ws !== this.socket) {
      return
    }
    this.stop()
    this.sink.connected(false)
    this.timer = setTimeout(() => this.start(), this.delay)
    this.delay = Math.min(this.delay * 2, 30000)
  }

  start(): void {
    this.stop()
    const ws = webSocket.createWebSocket()
    this.socket = ws
    ws.on('open', () => {
      if (this.socket === ws) {
        this.delay = 1000
        this.sink.connected(true)
      }
    })
    ws.on('close', () => this.retry(ws))
    ws.on('error', () => this.retry(ws))
    ws.on('message', (err, raw) => {
      if (err || this.socket !== ws || typeof raw !== 'string') {
        return
      }
      try {
        const event = parseEvent(raw)
        if (event.channel === 'overview') {
          this.sink.overview(event.payload as Overview)
        } else if (event.channel === 'traffic') {
          this.sink.traffic(event.device_id, event.payload as Traffic)
        } else if (event.channel === 'logs') {
          this.sink.logs(event.device_id, event.payload as LogLine, event.ts)
        }
      } catch {
        // 丢弃损坏的单帧，保留连接。
      }
    })
    const url = this.api.base.replace(/^http/, 'ws') + '/ws/stream?channels=overview,traffic,logs' +
      (this.deviceId ? '&device_id=' + encodeURIComponent(this.deviceId) : '')
    ws.connect(url, { header: this.api.headers() }).then((ok: boolean) => {
      if (!ok) {
        this.retry(ws)
      }
    }).catch(() => this.retry(ws))
  }
}
