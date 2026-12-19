import * as M from '../models/Models'
import { ApiClient } from '../core/ApiClient'
import { Badge, Meter, Choices } from '../components/Controls'
import { History } from '../components/History'
import { rate, uptime, confirmAction, message } from '../components/Format'

@Component
export struct NetworkPage {
  @Consume api: ApiClient
  @Prop id: string = ''
  @State busy: boolean = false
  @State feedback: string = ''
  @Prop kind: string = ''
  @State title: string = ''
  @State detail: string = ''
  @State used: number = 0
  @State total: number = 0
  @State ports: M.Port[] = []
  @State leases: Record<string, Object>[] = []
  @State metric: string = 'net_rx_bps'

  aboutToAppear(): void {
    this.load()
  }

  private async load(action?: () => Promise<Object>): Promise<void> {
    if (this.busy) {
      return
    }
    this.busy = true
    this.feedback = ''
    try {
      if (action) {
        await action()
        this.feedback = '操作已提交'
      }
      if (this.kind === 'mikrotik') {
        const r = await this.api.router(this.id)
        this.title = r.identity + ' · ' + r.board_name + ' · ' + r.version
        this.detail = 'CPU ' + r.cpu_load + '% · ' + r.temp_c + ' °C · ' + r.uptime
        this.leases = r.dhcp_leases ?? []
        this.setSystem(r.mem_used, r.mem_total, r.interfaces)
      } else {
        const w = await this.api.wrt(this.id)
        this.title = w.hostname + ' · ' + w.model + ' · ' + w.release
        this.detail = '负载 ' + (w.load ?? []).join(' / ') + ' · ' + w.temp_c + ' °C · ' + uptime(w.uptime_sec)
        this.setSystem(w.mem_used, w.mem_total, w.interfaces)
      }
    } catch (e) {
      this.feedback += (this.feedback ? '，刷新失败 · ' : '') + message(e as Error)
    } finally {
      this.busy = false
    }
  }

  private setSystem(used: number, total: number, ports: M.Port[]): void {
    this.used = used
    this.total = total
    this.ports = ports ?? []
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text(this.kind === 'mikrotik' ? 'MikroTik v7' : 'OpenWrt').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Blank()
        Button(this.busy ? '处理中…' : '刷新').enabled(!this.busy).onClick(() => { this.load() })
      }.width('100%')
      if (this.feedback) {
        Text(this.feedback).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
      }
      if (this.title) {
        Column({ space: 9 }) {
          Text(this.title).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Text(this.detail).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          Meter({ label: '内存', used: this.used, total: this.total })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
      }
      Choices({ items: ['net_rx_bps', 'net_tx_bps', 'temp_c'], selected: this.metric, choose: (v: string) => { this.metric = v } })
      History({ device: this.id, metric: this.metric })
      ForEach(this.ports, (port: M.Port) => {
        Column({ space: 8 }) {
          Row({ space: 8 }) {
            Text(port.name).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).layoutWeight(1)
            Badge({ label: port.running ? 'UP' : 'DOWN', good: port.running })
            if (this.kind === 'mikrotik') {
              Row() {
                Toggle({ type: ToggleType.Switch, isOn: !port.disabled }).hitTestBehavior(HitTestMode.None)
              }.enabled(!this.busy)
                .onClick(() => {
                  confirmAction((port.disabled ? '启用 ' : '禁用 ') + port.name + '，可能中断管理连接',
                    () => { this.load(() => this.api.toggle(this.id, port.name, !port.disabled)) })
                })
            }
          }.width('100%')
          Text('↓ ' + rate(port.rx_bps) + '    ↑ ' + rate(port.tx_bps)).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Choices({ items: ['接收历史', '发送历史'], choose: (v: string) => {
            this.metric = this.kind + '.iface.' + port.name + (v === '接收历史' ? '.rx_bps' : '.tx_bps')
          } })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
      })
      if (this.kind === 'mikrotik') {
        Text('DHCP 租约 · ' + this.leases.length).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        ForEach(this.leases, (lease: Record<string, Object>) => {
          Text(String(lease['address'] ?? '') + '  ' + String(lease['host-name'] ?? '') + '  ' +
            String(lease['status'] ?? '')).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
        })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
