import { Overview, Device, Alert } from '../models/Models'
import { ApiClient } from '../core/ApiClient'
import { Chart } from '../components/History'
import { Badge, Choices } from '../components/Controls'
import { rate, message, latencyColor } from '../components/Format'

@Component
export struct OverviewPage {
  manage: () => void = () => {}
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

  @Builder
  metric(label: string, value: string, tone: ResourceColor) {
    Column({ space: 6 }) {
      Text(label).fontSize(13).fontColor($r('app.color.muted'))
      Text(value).fontFamily('monospace').fontWeight(FontWeight.Bold).fontColor(tone)
        .maxLines(1).maxFontSize(26).minFontSize(12).height(34).width('100%')
    }.alignItems(HorizontalAlign.Start).layoutWeight(1).padding(14).borderRadius(16)
      .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
  }

  build() {
    Column({ space: 12 }) {
      if (this.overview) {
        Row({ space: 10 }) {
          this.metric('在线设备 / 总数', this.overview.summary.devices_online + ' / ' + this.overview.summary.devices_total,
            this.overview.summary.devices_online === this.overview.summary.devices_total ?
              $r('app.color.accent') : $r('app.color.warning'))
          this.metric('活跃告警', String(this.overview.summary.alerts_count),
            this.overview.summary.alerts_count ? $r('app.color.danger') : $r('app.color.accent'))
        }.width('100%')
        Row({ space: 10 }) {
          this.metric('PVE 节点', String(this.overview.summary.nodes_total), $r('app.color.cyan'))
          this.metric('VM / LXC', this.overview.summary.vm_total + ' / ' + this.overview.summary.lxc_total, $r('app.color.purple'))
        }.width('100%')
        Row({ space: 10 }) {
          this.metric('↓ 实时下载', rate(this.down[this.down.length - 1] ?? this.overview.summary.openclash_down_bps),
            $r('app.color.cyan'))
          this.metric('↑ 实时上传', rate(this.up[this.up.length - 1] ?? this.overview.summary.openclash_up_bps),
            $r('app.color.purple'))
        }.width('100%')
        Column({ space: 10 }) {
          Text('OpenClash  ·  ' + (this.overview.summary.openclash_mode || '—')).fontSize(18)
            .fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          if (this.down.length) {
            Chart({ values: this.down, secondary: this.up })
          } else {
            Text('等待实时流量样本…').fontSize(13).fontColor($r('app.color.muted'))
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
        Choices({ items: this.shortcuts, choose: (v: string) => { this.jump(this.shortcuts.indexOf(v) + 1) } })
        Column({ space: 12 }) {
          Row() {
            Text('设备状态').fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            Blank()
            Button('设备管理').backgroundColor($r('app.color.primary')).onClick(() => { this.manage() })
          }.width('100%')
          if (this.overview.devices.some((d: Device) => d.type === 'truenas')) {
            Badge({ label: this.overview.summary.truenas_healthy ? 'TrueNAS · 存储池健康' : 'TrueNAS · 请检查存储池或连接',
              good: this.overview.summary.truenas_healthy })
          }
          ForEach(this.overview.devices, (d: Device) => {
            Row({ space: 8 }) {
              Text(d.name).fontColor($r('app.color.ink')).layoutWeight(1)
              Text(d.latency_ms + ' ms').fontColor(latencyColor(d.latency_ms)).fontSize(13)
              Badge({ label: d.online ? '在线' : '离线', good: d.online })
            }.width('100%')
            if (d.error) {
              Text(d.error).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
            }
          })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
        Column({ space: 9 }) {
          Text('最近告警').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Text(this.error || (this.alerts.length ? '最近五条' : '暂无告警')).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          ForEach(this.alerts, (a: Alert) => {
            Text(a.device_id + ' · ' + a.message).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') }).onClick(() => { this.jump(6) })
      }
    }.width('100%')
  }
}
