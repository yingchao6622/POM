import { DevicesPage } from './DevicesPage'
import { common } from '@kit.AbilityKit'
import { ApiClient } from '../core/ApiClient'
import { Settings, SettingsStore, applyTheme } from '../core/SettingsStore'
import { WsClient } from '../core/WsClient'
import { Device, Overview, Traffic, LogLine, LiveLog } from '../models/Models'
import { Badge, Choices } from '../components/Controls'
import { message } from '../components/Format'
import { publish } from '../pomformability/PomFormAbility'
import { OverviewPage } from './OverviewPage'
import { OpenClashPage } from './OpenClashPage'
import { PvePage } from './PvePage'
import { TrueNasPage } from './TrueNasPage'
import { NetworkPage } from './NetworkPage'
import { MetricsPage } from './MetricsPage'
import { SettingsPage } from './SettingsPage'

@Entry
@Component
struct Index {
  @Provide api: ApiClient = new ApiClient()
  @Provide overview: Overview | undefined = undefined
  @Provide logs: LiveLog[] = []
  @Provide down: number[] = []
  @Provide up: number[] = []
  @State managing: boolean = false
  @State selected: number = 0
  @State network: string = 'MikroTik v7'
  @State device: string = ''
  @State online: boolean = false
  @State ready: boolean = false
  @State error: string = ''
  private deviceBack: () => void = () => {}
  private config: Settings = new Settings()
  private store: SettingsStore = new SettingsStore()
  private stream?: WsClient
  private latest: Map<string, Traffic> = new Map<string, Traffic>()
  private tabs: string[] = ['总览', '代理', 'PVE', 'NAS', '网络', '统计', '设置']
  private version: number = 0
  @Provide visible: boolean = true

  aboutToAppear(): void {
    this.init()
  }

  onBackPress(): boolean {
    if (this.managing) {
      this.deviceBack()
      return true
    }
    return false
  }

  onPageHide(): void {
    this.visible = false
    this.stream?.stop()
    this.online = false
  }

  onPageShow(): void {
    if (!this.visible && this.api.base) {
      this.stream?.start()
      this.refresh()
    }
    this.visible = true
  }

  aboutToDisappear(): void {
    this.stream?.stop()
    this.version++
  }

  private async init(): Promise<void> {
    try {
      const value = await this.store.load(getContext(this) as common.UIAbilityContext)
      this.configure(value)
    } catch (e) {
      this.error = message(e as Error)
      this.selected = 6
    }
    this.ready = true
  }

  private async save(value: Settings): Promise<void> {
    await this.store.save(getContext(this) as common.UIAbilityContext, value)
    this.configure(value)
  }

  private configure(value: Settings): void {
    this.version++
    this.stream?.stop()
    this.config = value
    applyTheme(getContext(this) as common.UIAbilityContext, value.theme)
    this.api = new ApiClient(value.base, value.token)
    this.overview = undefined
    this.latest.clear()
    this.up = []
    this.down = []
    this.logs = []
    this.online = false
    this.error = ''
    this.device = ''
    this.selected = value.base ? 0 : 6
    if (!value.base) {
      return
    }
    this.stream = new WsClient(this.api, {
      overview: (data: Overview) => { this.accept(data) },
      connected: (ok: boolean) => { this.online = ok },
      traffic: (id: string, data: Traffic) => { this.record(id, data) },
      logs: (id: string, data: LogLine, ts: string) => {
        this.logs = [new LiveLog(id, ts.slice(11, 19) + ' ' + data.type + ' · ' + data.payload)].concat(this.logs.slice(0, 149))
      }
    })
    if (this.visible) {
      this.stream.start()
      this.refresh()
    }
  }

  private accept(data: Overview): void {
    if (!data.summary || !Array.isArray(data.devices)) {
      throw new Error('总览数据无效')
    }
    this.overview = data
    this.error = ''
    publish(getContext(this) as common.UIAbilityContext, data.summary)
  }

  private async refresh(): Promise<void> {
    const version = this.version
    try {
      const data = await this.api.overview()
      if (version === this.version) {
        this.accept(data)
      }
    } catch (e) {
      if (version === this.version) {
        this.error = message(e as Error)
      }
    }
  }

  private record(id: string, data: Traffic): void {
    if (data.down_bps === undefined) {
      return
    }
    this.latest.set(id, data)
    let up = 0
    let down = 0
    this.overview?.devices.forEach((d: Device) => {
      if (d.type === 'openclash' && d.online) {
        up += this.latest.get(d.id)?.up_bps ?? 0
        down += this.latest.get(d.id)?.down_bps ?? 0
      }
    })
    this.up = this.up.slice(-59).concat([up])
    this.down = this.down.slice(-59).concat([down])
  }

  private devices(index: number): Device[] {
    const types = ['', 'openclash', 'pve', 'truenas', this.network === 'MikroTik v7' ? 'mikrotik' : 'openwrt']
    return (this.overview?.devices ?? []).filter((d: Device) => index === 5 || d.type === types[index])
  }

  private current(index: number): Device[] {
    const items = this.devices(index)
    const found = items.find((d: Device) => d.id === this.device)
    return found ? [found] : items.slice(0, 1)
  }

  @Builder
  content(index: number) {
    Scroll() {
      Column({ space: 14 }) {
        if (this.error) {
          Text(this.error).fontColor($r('app.color.danger'))
          Button('重新连接').onClick(() => { this.refresh() })
        }
        if (index === 6) {
          SettingsPage({ manage: () => { this.managing = true }, initial: this.config, save: (value: Settings) => this.save(value) })
        } else if (!this.api.base) {
          Button('配置后端').onClick(() => { this.selected = 6 })
        } else if (!this.overview) {
          Text('等待总览数据…').fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
        } else if (index === 0) {
          OverviewPage({ manage: () => { this.managing = true }, jump: (v: number) => { this.selected = v } })
        } else {
          if (index === 4) {
            Choices({ items: ['MikroTik v7', 'OpenWrt'], selected: this.network, choose: (v: string) => {
              this.network = v
              this.device = ''
            } })
          }
          if (this.devices(index).length === 0) {
            Text('尚未配置此类设备').fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
          } else {
            Choices({ items: this.devices(index).map<string>((d: Device) => d.id), selected: this.current(index)[0].id,
              choose: (id: string) => { this.device = id } })
            ForEach(this.current(index), (d: Device) => {
              if (index === 1) {
                OpenClashPage({ id: d.id })
              } else if (index === 2) {
                PvePage({ id: d.id })
              } else if (index === 3) {
                TrueNasPage({ id: d.id })
              } else if (index === 4) {
                NetworkPage({ id: d.id, kind: d.type })
              } else {
                MetricsPage({ id: d.id, kind: d.type })
              }
            }, (d: Device) => d.id)
          }
        }
      }.padding({ left: 16, right: 16, bottom: 32 }).width('100%')
    }.align(Alignment.Top).height('100%').scrollBar(BarState.Off)
  }

  build() {
    Column() {
      Row({ space: 10 }) {
        Text('POM').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Text(this.managing ? ' /  设备管理' : ' /  ' + this.tabs[this.selected]).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
        Blank()
        Badge({ label: this.online ? '实时连接' : this.api.base ? '未连接' : '未配置', good: this.online })
      }.width('100%').padding(18)
      if (this.managing) {
        DevicesPage({ registerBack: (handler: () => void) => { this.deviceBack = handler },
          back: () => { this.managing = false }, changed: () => {
          this.latest.clear()
          this.down = []
          this.up = []
          this.refresh()
        } }).layoutWeight(1)
      } else if (this.ready) {
        Tabs({ barPosition: BarPosition.End, index: this.selected }) {
          ForEach(this.tabs, (label: string, index: number) => {
            TabContent() {
              if (this.selected === index) {
                this.content(index)
              }
            }.tabBar(label)
          }, (label: string) => label)
        }.layoutWeight(1).barMode(BarMode.Scrollable).scrollable(false)
          .onChange((index: number) => {
            this.device = ''
            this.selected = index
          })
      }
    }.height('100%').width('100%').backgroundColor($r('app.color.canvas'))
  }
}
