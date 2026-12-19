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
        if (!this.proxies[this.group]) {
          this.group = this.groups()[0] ?? ''
        }
      } else if (this.section === '连接') {
        this.connections = (await this.api.connections(this.id)).connections ?? []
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
    this.feedback = '测速中…'
    try {
      if (group) {
        this.delays = (await this.api.groupDelay(this.id, name)).delays
      } else {
        const next: Record<string, number> = {}
        Object.keys(this.delays).forEach((key: string) => { next[key] = this.delays[key] })
        next[name] = (await this.api.delay(this.id, name)).delay_ms
        this.delays = next
      }
      this.feedback = '测速完成'
    } catch (e) {
      this.feedback = message(e as Error)
    } finally {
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

  private filtered(): M.Connection[] {
    return this.connections.filter((c: M.Connection) =>
      (c.metadata.host + ' ' + this.description(c)).toLowerCase().includes(this.query.toLowerCase()))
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
          Text(this.info.version + ' · ' + this.info.connections_count + ' 连接 · ' + bytes(this.info.memory_bytes)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          Text('↓ ' + rate(this.info.down_bps) + '   ↑ ' + rate(this.info.up_bps)).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Text('累计  ↓ ' + bytes(this.info.download_total) + '   ↑ ' + bytes(this.info.upload_total)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          Choices({ items: ['rule', 'global', 'direct'], selected: this.info.mode,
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
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20).backgroundColor($r('app.color.panel'))
        History({ device: this.id, metric: 'openclash.down_bps' })
      } else if (this.section === '策略') {
        Choices({ items: this.groups(), selected: this.group, choose: (v: string) => {
          this.group = v
          this.limit = 60
        } })
        if (this.group) {
          Text('当前 · ' + (this.proxies[this.group]?.now ?? '—')).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Button('整组测速').enabled(!this.busy).onClick(() => { this.measure(this.group, true) })
        }
        ForEach(this.names().slice(0, this.limit), (name: string) => {
          Row({ space: 8 }) {
            Text(name).layoutWeight(1).fontColor(this.proxies[this.group]?.now === name ?
              $r('app.color.accent') : $r('app.color.ink'))
            Text(this.delayText(name)).fontColor(latencyColor(this.delay(name)))
            Button('测速').fontSize(13).onClick(() => { this.measure(name, false) })
            if (this.group) {
              Button('切换').fontSize(13).onClick(() => {
                this.load(() => this.api.select(this.id, this.group, name))
              })
            }
          }.width('100%').enabled(!this.busy)
        })
        this.more(this.names().length)
      } else if (this.section === '连接' || this.section === '规则') {
        TextInput({ placeholder: '搜索域名、IP、规则或策略', text: this.query }).onChange((v: string) => {
          this.query = v
          this.limit = 60
        })
        if (this.section === '连接') {
          Button('全部断开 · ' + this.connections.length).enabled(!this.busy).onClick(() => {
            confirmAction('断开所有连接（包含未显示的连接）', () => { this.load(() => this.api.closeAll(this.id)) })
          })
          ForEach(this.filtered().slice(0, this.limit), (c: M.Connection) => {
            Column({ space: 6 }) {
              Text(c.metadata.host || c.metadata.destinationIP).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
              Text(this.description(c)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
              Text('↓ ' + bytes(c.download) + '   ↑ ' + bytes(c.upload)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
              Button('断开').enabled(!this.busy).onClick(() => { this.load(() => this.api.close(this.id, c.id)) })
            }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20).backgroundColor($r('app.color.panel'))
          })
          this.more(this.filtered().length)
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
          }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20).backgroundColor($r('app.color.panel'))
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
