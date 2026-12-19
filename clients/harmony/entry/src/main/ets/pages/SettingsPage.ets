import { ApiClient } from '../core/ApiClient'
import { Settings, normalizeBase } from '../core/SettingsStore'
import { Alert } from '../models/Models'
import { Choices } from '../components/Controls'
import { message } from '../components/Format'

@Component
export struct SettingsPage {
  manage: () => void = () => {}
  @Consume api: ApiClient
  initial: Settings = new Settings()
  save: (settings: Settings) => Promise<void> = async () => {}
  @State base: string = ''
  @State token: string = ''
  @State theme: string = ''
  @State status: string = ''
  @State busy: boolean = false
  @State alerts: Alert[] = []

  aboutToAppear(): void {
    this.base = this.initial.base
    this.token = this.initial.token
    this.theme = this.initial.theme
    if (this.base) {
      this.run('history')
    }
  }

  private async run(op: string): Promise<void> {
    this.busy = true
    this.status = '处理中…'
    try {
      if (op === 'history') {
        this.alerts = (await this.api.alerts()) ?? []
        this.status = '最近 ' + this.alerts.length + ' 条告警'
      } else if (op === 'notify') {
        await this.api.test()
        this.status = '测试通知已提交'
      } else {
        const settings = new Settings(normalizeBase(this.base), this.token.trim(), this.theme)
        if (op === 'test') {
          const devices = await new ApiClient(settings.base, settings.token).devices()
          this.status = '连接成功 · ' + (devices ?? []).length + ' 台设备'
        } else {
          await this.save(settings)
          this.status = '已保存'
        }
      }
    } catch (e) {
      this.status = message(e as Error)
    } finally {
      this.busy = false
    }
  }

  build() {
    Column({ space: 14 }) {
      Column({ space: 12 }) {
        Text('服务连接').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        TextInput({ text: this.base, placeholder: 'http://192.168.1.10:8080' }).onChange((v: string) => { this.base = v })
        TextInput({ text: this.token, placeholder: 'API Token（可留空）' }).type(InputType.Password)
          .onChange((v: string) => { this.token = v })
        if (this.base.startsWith('http://')) {
          Text('HTTP 会明文传输数据和令牌，仅建议用于隔离的 Demo 网络。').fontColor($r('app.color.danger'))
        }
        Text('外观').fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
        Choices({ items: ['跟随系统', '浅色', '深色'], selected: this.theme, choose: (v: string) => { this.theme = v } })
        Row({ space: 10 }) {
          Button('测试连接').onClick(() => { this.run('test') })
          Button('保存并连接').backgroundColor($r('app.color.primary')).onClick(() => { this.run('save') })
        }
        Text(this.status).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
      }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
        .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') }).enabled(!this.busy)
      if (this.api.base) {
        Button('设备管理 · 已保存服务').width('100%').backgroundColor($r('app.color.primary'))
          .enabled(!this.busy).onClick(() => { this.manage() })
        Column({ space: 10 }) {
          Text('已保存服务 · 告警历史').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          Row({ space: 8 }) {
            Button('刷新').onClick(() => { this.run('history') })
            Button('发送测试通知').onClick(() => { this.run('notify') })
          }.enabled(!this.busy)
          ForEach(this.alerts, (a: Alert) => {
            Text(a.level + ' · ' + a.device_id + ' · ' + a.timestamp).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
            Text(a.message)
            Divider()
          })
        }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
          .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
      }
    }.width('100%')
  }
}
