import * as M from '../models/Models'
import { ApiClient } from '../core/ApiClient'
import { Choices } from '../components/Controls'
import { History } from '../components/History'
import { bytes, rate, confirmAction, message } from '../components/Format'
import { latencyColor } from '../components/Format'

@Component
export struct OpenClashPage {
  @Consume api: ApiClient
  @Prop id: string = ''
  @State busy: boolean = false
  @State feedback: string = ''
  @Consume logs: M.LiveLog[]
  @State section: string = '面板'
  @State info: M.Clash | undefined = undefined
  @State proxies: Record<string, M.ProxyItem> = {}
  @State group: string = ''
  @State delays: Record<string, number> = {}
  @State connections: M.Connection[] = []
  @State results: M.Connection[] = []
  @State order: string = '下载量'
  @State measuring: string = ''
  @State batch: boolean = false
  @State rules: M.Rule[] = []
  @State kind: string = 'proxies'
  @State providers: Record<string, M.Provider> = {}
  @State query: string = ''
  @State limit: number = 60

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
      if (this.section === '面板') {
        this.info = await this.api.status(this.id)
      } else if (this.section === '策略') {
        this.proxies = (await this.api.proxies(this.id)).proxies ?? {}
        if (!this.proxies[this.group]?.all?.length) {
          this.group = this.groups()[0] ?? ''
        }
      } else if (this.section === '连接') {
        this.connections = (await this.api.connections(this.id)).connections ?? []
        this.sortConnections()
      } else if (this.section === '规则') {
        this.rules = (await this.api.rules(this.id)).rules ?? []
      } else if (this.section === '订阅') {
        this.providers = (await this.api.providers(this.id, this.kind)).providers ?? {}
      }
    } catch (e) {
      this.feedback += (this.feedback ? '，刷新失败 · ' : '') + message(e as Error)
    } finally {
      this.busy = false
    }
  }

  private groups(): string[] {
    return Object.keys(this.proxies).filter((key: string) => !!this.proxies[key].all?.length)
  }

  private names(): string[] {
    return this.proxies[this.group]?.all ?? Object.keys(this.proxies)
  }

  private delay(name: string): number {
    const history = this.proxies[name]?.history ?? []
    return this.delays[name] ?? history[history.length - 1]?.delay ?? -1
  }

  private delayText(name: string): string {
    const ms = this.delay(name)
    return ms < 0 ? '—' : ms === 0 ? '超时' : ms + ' ms'
  }

  private async measure(name: string, group: boolean): Promise<void> {
    if (this.busy) {
      return
    }
    this.busy = true
    this.measuring = name
    this.batch = group
    this.feedback = name + ' · 测速中…'
    try {
      const next: Record<string, number> = {}
      Object.keys(this.delays).forEach((key: string) => { next[key] = this.delays[key] })
      if (group) {
        const results = (await this.api.groupDelay(this.id, name)).delays
        const nodes = this.names()
        let passed = 0
        nodes.forEach((node: string) => {
          next[node] = results[node] ?? 0
          if (next[node] > 0) {
            passed++
          }
        })
        this.feedback = name + ' · ' + passed + ' / ' + nodes.length + ' 可用'
      } else {
        next[name] = (await this.api.delay(this.id, name)).delay_ms
        this.feedback = name + ' · ' + (next[name] > 0 ? next[name] + ' ms' : '超时')
      }
      this.delays = next
    } catch (e) {
      this.feedback = name + ' · ' + message(e as Error)
    } finally {
      this.measuring = ''
      this.batch = false
      this.busy = false
    }
  }

  private patch(key: string, value: string | boolean): void {
    this.load(() => this.api.config(this.id, key, value))
  }

  private description(c: M.Connection): string {
    return c.metadata.sourceIP + ' → ' + c.metadata.destinationIP + ':' + c.metadata.destinationPort +
      ' · ' + c.rule + ' · ' + (c.chains ?? []).join(' / ')
  }

  private sortConnections(): void {
    const term = this.query.trim().toLowerCase()
    const list = this.connections.filter((c: M.Connection) =>
      (c.metadata.host + ' ' + this.description(c)).toLowerCase().includes(term))
    list.sort((a: M.Connection, b: M.Connection): number => {
      if (this.order === '最新') {
        return Date.parse(b.start) - Date.parse(a.start)
      }
      return this.order === '上传量' ? b.upload - a.upload : b.download - a.download
    })
    this.results = list
  }

  @Builder
  pill(label: string, tone: ResourceColor) {
    Text(label).fontSize(13).fontColor(tone).fontFamily('monospace')
      .padding({ left: 10, right: 10, top: 6, bottom: 6 }).borderRadius(16).backgroundColor($r('app.color.surface'))
  }

  @Builder
  nodeCard(name: string) {
    Column({ space: 8 }) {
      Text((this.proxies[this.group]?.now === name ? '✓ ' : '') + name)
        .fontWeight(FontWeight.Medium).fontSize(14).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontColor($r('app.color.ink')).height(40).width('100%')
      Row({ space: 4 }) {
        Text(this.batch || this.measuring === name ? '测速中' : this.delayText(name))
          .fontSize(12).fontFamily('monospace').fontColor(this.batch || this.measuring === name ?
            $r('app.color.cyan') : latencyColor(this.delay(name)))
          .padding({ left: 6, right: 6, top: 4, bottom: 4 }).borderRadius(12).backgroundColor($r('app.color.surface'))
        Blank()
        Button('测速').fontSize(12).height(30).padding({ left: 8, right: 8 })
          .backgroundColor($r('app.color.surface')).fontColor($r('app.color.cyan'))
          .onClick(() => { this.measure(name, false) })
      }.width('100%')
      if (this.group) {
        Button(this.proxies[this.group]?.now === name ? '使用中' : '切换').width('100%').height(30).fontSize(13)
          .enabled(this.proxies[this.group]?.now !== name).backgroundColor($r('app.color.primary'))
          .onClick(() => { this.load(() => this.api.select(this.id, this.group, name)) })
      }
    }.width('100%').padding(10).borderRadius(16).enabled(!this.busy)
      .backgroundColor(this.proxies[this.group]?.now === name ? $r('app.color.selected') : $r('app.color.panel'))
      .border({ width: 1.5, color: this.proxies[this.group]?.now === name ? $r('app.color.accent') : $r('app.color.stroke') })
  }

  private matches(): string[] {
    return this.rules.map<string>((r: M.Rule) => r.type + '  ' + r.payload + ' → ' + r.proxy)
      .filter((line: string) => line.toLowerCase().includes(this.query.toLowerCase()))
  }

  @Builder
  more(count: number) {
    if (count > this.limit) {
      Button('显示更多 · 共 ' + count).onClick(() => { this.limit += 60 })
    }
  }

  @Builder
  switchRow(key: string, value: boolean) {
    Row() {
      Text(key).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
      Blank()
      Toggle({ type: ToggleType.Switch, isOn: value }).hitTestBehavior(HitTestMode.None)
    }.width('100%').enabled(!this.busy).onClick(() => { this.patch(key, !value) })
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('OpenClash').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Blank()
        Button(this.busy ? '处理中…' : '刷新').enabled(!this.busy).onClick(() => { this.load() })
      }.width('100%')
      if (this.feedback) {
        Text(this.feedback).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
      }
      Choices({ items: ['面板', '策略', '连接', '规则', '订阅', '日志'], selected: this.section, choose: (v: string) => {
        if (!this.busy) {
          this.section = v
          this.query = ''
          this.limit = 60
          this.load()
        }
      } })
      if (this.section === '面板' && this.info) {
        Column({ space: 12 }) {
          Row({ space: 6 }) {
            this.pill(this.info.connections_count + ' 连接', $r('app.color.ink'))
            this.pill(bytes(this.info.memory_bytes), $r('app.color.muted'))
            Text(this.info.version).fontSize(12).fontColor($r('app.color.muted')).layoutWeight(1)
          }.width('100%')
          Row({ space: 6 }) {
            this.pill('↓ ' + rate(this.info.down_bps), $r('app.color.cyan'))
            this.pill('↑ ' + rate(this.info.up_bps), $r('app.color.purple'))
          }
          Text('累计  ↓ ' + bytes(this.info.download_total) + '   ↑ ' + bytes(this.info.upload_total)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          Choices({ items: ['rule', 'global', 'direct'], selected: this.info.mode.toLowerCase(),
            choose: (v: string) => { this.patch('mode', v) } })
          this.switchRow('allow-lan', this.info.allow_lan)
          this.switchRow('ipv6', this.info.ipv6)
          this.switchRow('tun', this.info.tun_enabled)
          Text('日志等级').fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          Choices({ items: ['silent', 'error', 'warning', 'info', 'debug'], selected: this.info.log_level,
            choose: (v: string) => { this.patch('log-level', v) } })
          Choices({ items: ['reload', 'flush-fakeip', 'flush-dns'], choose: (v: string) => {
            confirmAction('执行 ' + v, () => { this.load(() => this.api.maintain(this.id, v)) })
          } })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
        History({ device: this.id, metric: 'openclash.down_bps' })
      } else if (this.section === '策略') {
        if (this.group) {
          Column({ space: 12 }) {
            Choices({ items: this.groups(), selected: this.group, choose: (v: string) => {
              if (!this.busy) {
                this.group = v
                this.limit = 60
                this.feedback = ''
              }
            } })
            Row({ space: 8 }) {
              Text(this.names().length + ' 节点 · ' + (this.proxies[this.group]?.now || '未选择'))
                .layoutWeight(1).fontSize(14).fontColor($r('app.color.ink'))
              Button(this.batch ? '测速中…' : '整组测速').enabled(!this.busy).fontSize(13)
                .backgroundColor($r('app.color.primary')).onClick(() => { this.measure(this.group, true) })
            }.width('100%')
          }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
            .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
        }
        GridRow({ columns: { xs: 1, sm: 2, md: 3, lg: 4, xl: 5, xxl: 6 }, gutter: 10 }) {
          ForEach(this.names().slice(0, this.limit), (name: string) => {
            GridCol() {
              this.nodeCard(name)
            }
          }, (name: string) => name)
        }.width('100%')
        this.more(this.names().length)
      } else if (this.section === '连接' || this.section === '规则') {
        TextInput({ placeholder: '搜索域名、IP、规则或策略', text: this.query }).onChange((v: string) => {
          this.query = v
          if (this.section === '连接') {
            this.sortConnections()
          }
          this.limit = 60
        })
        if (this.section === '连接') {
          Choices({ items: ['下载量', '上传量', '最新'], selected: this.order, choose: (v: string) => {
            this.order = v
            this.limit = 60
            this.sortConnections()
          } })
          Row() {
            Text('匹配 ' + this.results.length + ' / ' + this.connections.length).fontSize(14).fontColor($r('app.color.muted'))
            Blank()
            Button('全部断开').enabled(!this.busy && this.connections.length > 0)
              .backgroundColor($r('app.color.danger_soft')).fontColor($r('app.color.danger')).onClick(() => {
                confirmAction('断开所有连接（包含未显示的连接）', () => { this.load(() => this.api.closeAll(this.id)) })
              })
          }.width('100%')
          ForEach(this.results.slice(0, this.limit), (c: M.Connection) => {
            Column({ space: 6 }) {
              Text(c.metadata.host || c.metadata.destinationIP).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
              Text(this.description(c)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
              Row({ space: 6 }) {
                Text('↓ ' + bytes(c.download)).fontSize(13).fontColor($r('app.color.cyan'))
                Text('↑ ' + bytes(c.upload)).fontSize(13).fontColor($r('app.color.purple'))
                Blank()
                Button('断开').fontSize(13).height(32).enabled(!this.busy).backgroundColor($r('app.color.danger_soft'))
                  .fontColor($r('app.color.danger')).onClick(() => { this.load(() => this.api.close(this.id, c.id)) })
              }.width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
              .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
          })
          this.more(this.results.length)
        } else {
          ForEach(this.matches().slice(0, this.limit), (line: string) => {
            Text(line).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          })
          this.more(this.matches().length)
        }
      } else if (this.section === '订阅') {
        Choices({ items: ['proxies', 'rules'], selected: this.kind, choose: (v: string) => {
          if (!this.busy) {
            this.kind = v
            this.providers = {}
            this.load()
          }
        } })
        ForEach(Object.keys(this.providers), (key: string) => {
          Column({ space: 7 }) {
            Text(key + ' · ' + this.providers[key].vehicleType).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            Text(this.providers[key].updatedAt).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
            Button('更新订阅').enabled(!this.busy).onClick(() => {
              this.load(() => this.api.update(this.id, this.kind, key))
            })
          }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
            .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
        })
      } else if (this.section === '日志') {
        Text('最新在前 · 等待实时消息').fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
        ForEach(this.logs.filter((l: M.LiveLog) => l.id === this.id), (l: M.LiveLog) => {
          Text(l.line).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
        })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
