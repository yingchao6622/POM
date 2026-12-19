import * as M from '../models/Models'
import { ApiClient } from '../core/ApiClient'
import { Badge, Meter, Choices } from '../components/Controls'
import { History } from '../components/History'
import { uptime, confirmAction, message } from '../components/Format'

@Component
export struct PvePage {
  @Consume api: ApiClient
  @Prop id: string = ''
  @State busy: boolean = false
  @State feedback: string = ''
  @State nodes: M.PveNode[] = []
  @State guests: M.Guest[] = []
  @State node: string = '全部节点'
  @State filter: string = '全部'
  @State query: string = ''
  private actions: string[] = ['启动', '停止', '关机', '重启', '挂起', '恢复']
  private commands: string[] = ['start', 'stop', 'shutdown', 'reboot', 'suspend', 'resume']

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
      const cluster = await this.api.cluster(this.id)
      this.nodes = cluster.nodes ?? []
      this.guests = cluster.resources ?? []
      if (!this.names().includes(this.node)) {
        this.node = '全部节点'
      }
    } catch (e) {
      this.feedback += (this.feedback ? '，刷新失败 · ' : '') + message(e as Error)
    } finally {
      this.busy = false
    }
  }

  private names(): string[] {
    return ['全部节点'].concat(this.nodes.map<string>((n: M.PveNode) => n.name))
  }

  private match(name: string): boolean {
    return this.node === '全部节点' || this.node === name
  }

  private visible(): M.Guest[] {
    return this.guests.filter((g: M.Guest) => this.match(g.node) &&
      (this.filter === '全部' || g.type === (this.filter === 'VM' ? 'qemu' : 'lxc')) &&
      (g.name + g.vmid).toLowerCase().includes(this.query))
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('PVE 集群').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Blank()
        Button(this.busy ? '处理中…' : '刷新').enabled(!this.busy).onClick(() => { this.load() })
      }.width('100%')
      if (this.feedback) {
        Text(this.feedback).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
      }
      Text(this.nodes.length + ' 节点  ·  ' + this.guests.length + ' 实例  ·  ' +
        this.guests.filter((g: M.Guest) => g.status === 'running').length + ' 运行中').fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
      Choices({ items: this.names(), selected: this.node, choose: (v: string) => { this.node = v } })
      ForEach(this.nodes.filter((n: M.PveNode) => this.match(n.name)), (n: M.PveNode) => {
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Text(n.name).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            Badge({ label: n.status, good: n.status === 'online' })
          }
          Text('CPU ' + n.cpu_pct.toFixed(1) + '%  ·  ' + uptime(n.uptime)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          Meter({ label: '内存', used: n.mem_used, total: n.mem_total })
          Meter({ label: '磁盘', used: n.disk_used, total: n.disk_total })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
      })
      History({ device: this.id, metric: this.node === '全部节点' ? 'cpu_pct' : 'pve.node.' + this.node + '.cpu_pct' })
      Choices({ items: ['全部', 'VM', 'LXC'], selected: this.filter, choose: (v: string) => { this.filter = v } })
      TextInput({ placeholder: '实例名或 VMID' }).onChange((v: string) => { this.query = v.toLowerCase() })
      ForEach(this.visible(), (g: M.Guest) => {
        Column({ space: 9 }) {
          Text(g.vmid + '  ' + g.name).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Badge({ label: g.node + ' · ' + g.type + ' · ' + g.status, good: g.status === 'running' })
          Text('CPU ' + g.cpu_pct.toFixed(1) + '%  ·  ' + uptime(g.uptime)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          Meter({ label: '内存', used: g.mem_used, total: g.mem_total })
          Choices({ items: this.actions, choose: (label: string) => {
            confirmAction(label + ' ' + g.node + ' / ' + g.vmid + ' ' + g.name,
              () => { this.load(() => this.api.action(this.id, g, this.commands[this.actions.indexOf(label)])) })
          } })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
      })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
