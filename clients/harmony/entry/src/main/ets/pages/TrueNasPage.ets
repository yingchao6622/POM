import * as M from '../models/Models'
import { ApiClient } from '../core/ApiClient'
import { Badge, Meter, Choices } from '../components/Controls'
import { History } from '../components/History'
import { bytes, uptime, message } from '../components/Format'

@Component
export struct TrueNasPage {
  @Consume api: ApiClient
  @Prop id: string = ''
  @State busy: boolean = false
  @State feedback: string = ''
  @State data: M.NAS | undefined = undefined
  @State metric: string = 'cpu_pct'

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
      this.data = await this.api.nas(this.id)
    } catch (e) {
      this.feedback += (this.feedback ? '，刷新失败 · ' : '') + message(e as Error)
    } finally {
      this.busy = false
    }
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('TrueNAS SCALE').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Blank()
        Button(this.busy ? '处理中…' : '刷新').enabled(!this.busy).onClick(() => { this.load() })
      }.width('100%')
      if (this.feedback) {
        Text(this.feedback).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
      }
      if (this.data) {
        Column({ space: 10 }) {
          Text(this.data.hostname + ' · ' + this.data.version).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Text('CPU ' + this.data.cpu_pct.toFixed(1) + '%  ·  ' + uptime(this.data.uptime_sec)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          Meter({ label: '内存', used: this.data.mem_used, total: this.data.mem_total })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
        Text('ZFS 存储池').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        ForEach(this.data.pools ?? [], (pool: M.Pool) => {
          Column({ space: 8 }) {
            Badge({ label: pool.name + ' · ' + pool.status, good: pool.healthy && pool.status === 'ONLINE' })
            Meter({ label: pool.used_pct.toFixed(1) + '%', used: pool.used_bytes, total: pool.total_bytes })
            Button('查看容量历史').onClick(() => { this.metric = 'truenas.pool.' + pool.name + '.used_pct' })
          }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
            .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
        })
        Choices({ items: ['cpu_pct', 'mem_pct'], selected: this.metric, choose: (v: string) => { this.metric = v } })
        History({ device: this.id, metric: this.metric })
        Text('磁盘').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        ForEach(this.data.disks ?? [], (disk: M.Disk) => {
          Column({ space: 6 }) {
            Text(disk.name + ' · ' + disk.model + ' · ' + bytes(disk.size_bytes)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
            Text(disk.temp_c + ' °C  ·  SMART ' + (disk.smart_status || '未知')).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
            .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
        })
        Text('系统告警').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        ForEach(this.data.alerts ?? [], (a: M.NASAlert) => {
          Column({ space: 6 }) {
            Text(a.level + ' · ' + a.datetime).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
            Text(a.formatted)
            Button(a.dismissed ? '已忽略' : '忽略').enabled(!a.dismissed && !this.busy)
              .onClick(() => { this.load(() => this.api.dismiss(this.id, a.uuid)) })
          }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
            .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
        })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
