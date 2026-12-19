import { Overview, Device, Alert } from '../models/Models'
import { ApiClient } from '../core/ApiClient'
import { Chart } from '../components/History'
import { Badge, Choices } from '../components/Controls'
import { rate, message, latencyColor } from '../components/Format'

@Component
export struct OverviewPage {
  @Consume api: ApiClient
  @Consume overview: Overview | undefined
  @Consume down: number[]
  @Consume up: number[]
  @State alerts: Alert[] = []
  @State error: string = ''
  jump: (index: number) => void = () => {}
  private shortcuts: string[] = ['OpenClash', 'PVE', 'TrueNAS', '网络', '统计', '设置']

  aboutToAppear(): void {
    this.refresh()
  }

  private async refresh(): Promise<void> {
    try {
      this.alerts = (await this.api.alerts(5)) ?? []
      this.error = ''
    } catch (e) {
      this.error = message(e as Error)
    }
  }

  build() {
    Column({ space: 12 }) {
      if (this.overview) {
        Column({ space: 10 }) {
          Text('在线设备   /   ' + this.overview.summary.devices_total).fontColor('#BEE8EF')
          Row() {
            Text(String(this.overview.summary.devices_online)).fontSize(46).fontWeight(FontWeight.Bold).fontColor(Color.White)
            Blank()
            Badge({ label: '告警 ' + this.overview.summary.alerts_count, good: !this.overview.summary.alerts_count })
          }.width('100%')
          Text('PVE  ' + this.overview.summary.nodes_total + ' 节点   ·   ' + this.overview.summary.vm_total +
            ' VM   ·   ' + this.overview.summary.lxc_total + ' LXC').fontColor(Color.White)
          if (this.overview.devices.some((d: Device) => d.type === 'truenas')) {
            Text(this.overview.summary.truenas_healthy ? 'TrueNAS  ·  存储池健康' : 'TrueNAS  ·  请检查存储池或连接')
              .fontColor('#BEE8EF')
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20).backgroundColor($r('app.color.panel')).backgroundColor('#133448')
        Column({ space: 8 }) {
          Text('OpenClash   /   ' + (this.overview.summary.openclash_mode || '—')).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Row({ space: 14 }) {
            Text('↓ ' + rate(this.down[this.down.length - 1] ?? this.overview.summary.openclash_down_bps)).fontColor('#14B89B')
            Text('↑ ' + rate(this.up[this.up.length - 1] ?? this.overview.summary.openclash_up_bps)).fontColor('#648EFF')
          }
          Chart({ values: this.down, secondary: this.up })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20).backgroundColor($r('app.color.panel'))
        Choices({ items: this.shortcuts, choose: (v: string) => { this.jump(this.shortcuts.indexOf(v) + 1) } })
        Column({ space: 12 }) {
          ForEach(this.overview.devices, (d: Device) => {
            Row({ space: 8 }) {
              Text(d.name).layoutWeight(1)
              Text(d.latency_ms + ' ms').fontColor(latencyColor(d.latency_ms)).fontSize(13)
              Badge({ label: d.online ? '在线' : '离线', good: d.online })
            }.width('100%')
            if (d.error) {
              Text(d.error).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
            }
          })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20).backgroundColor($r('app.color.panel'))
        Column({ space: 9 }) {
          Text('最近告警').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Text(this.error || (this.alerts.length ? '最近五条' : '暂无告警')).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          ForEach(this.alerts, (a: Alert) => {
            Text(a.device_id + ' · ' + a.message).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20).backgroundColor($r('app.color.panel')).onClick(() => { this.jump(6) })
      }
    }.width('100%')
  }
}
