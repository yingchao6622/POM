import { DeviceConfig, DeviceDraft } from '../models/Models'
import { ApiClient } from '../core/ApiClient'
import { Badge, Choices } from '../components/Controls'
import { confirmAction, message } from '../components/Format'

@Component
export struct DevicesPage {
  @Consume api: ApiClient
  back: () => void = () => {}
  registerBack: (handler: () => void) => void = () => {}
  changed: () => void = () => {}
  @State items: DeviceConfig[] = []
  @State editing: boolean = false
  @State original: DeviceConfig | undefined = undefined
  @State draft: DeviceDraft = new DeviceDraft()
  @State secret: string = ''
  @State busy: boolean = false
  @State notice: string = ''
  @State failed: boolean = false
  @State testing: string = ''

  aboutToAppear(): void {
    this.registerBack(() => { this.goBack() })
    this.reload()
  }

  aboutToDisappear(): void {
    this.registerBack(() => {})
  }

  private goBack(): void {
    if (this.busy) {
      return
    }
    if (this.editing) {
      this.editing = false
      this.secret = ''
      this.notice = ''
    } else {
      this.back()
    }
  }

  private reload(): void {
    this.run(async () => {
      this.items = (await this.api.deviceConfigs()) ?? []
    })
  }

  private async run(task: () => Promise<void>): Promise<void> {
    if (this.busy) {
      return
    }
    this.busy = true
    this.failed = false
    this.notice = ''
    try {
      await task()
    } catch (e) {
      this.failed = true
      this.notice = message(e as Error)
    } finally {
      this.busy = false
      this.testing = ''
    }
  }

  private edit(item?: DeviceConfig): void {
    this.original = item
    this.draft = new DeviceDraft(item)
    this.secret = ''
    this.notice = ''
    this.editing = true
  }

  private save(data: DeviceDraft, create: boolean, secret: string): void {
    this.run(async () => {
      const id = data.id.trim()
      if (!id || id === '.' || id === '..' || /[\/\\?#\s]/.test(id)) {
        throw new Error('请输入单段设备 ID，不能包含空白、斜杠、反斜杠、? 或 #')
      }
      if (!/^https?:\/\/[^\s/?#@]+(\/[^\s?#]*)?$/i.test(data.url.trim())) {
        throw new Error('请填写 HTTP(S) 服务根地址，不含账号、密码、查询串或片段')
      }
      const saved = create ? await this.api.createDevice(data, secret) : await this.api.updateDevice(data, secret)
      this.items = create ? [saved].concat(this.items) :
        this.items.map<DeviceConfig>((d: DeviceConfig) => d.id === saved.id ? saved : d)
      this.secret = ''
      this.editing = false
      this.notice = saved.name + (saved.enabled ? ' · 已启用' : ' · 已停用')
      this.changed()
    })
  }

  private remove(item: DeviceConfig): void {
    confirmAction('删除 ' + item.name + '（' + item.id + '）并停止采集，保留历史指标和告警', () => {
      this.run(async () => {
        await this.api.deleteDevice(item.id)
        this.items = this.items.filter((d: DeviceConfig) => d.id !== item.id)
        this.notice = item.name + ' · 已删除'
        this.changed()
      })
    })
  }

  private test(item: DeviceConfig): void {
    this.run(async () => {
      this.testing = item.id
      const result = await this.api.testDevice(item.id)
      this.failed = !result.online
      this.notice = item.name + (result.online ? ' · 在线 ' + result.latency_ms + ' ms' :
        ' · 离线 · ' + (result.error || '连接失败'))
    })
  }

  private credential(type: string): string {
    if (type === 'truenas') {
      return 'API Key' + (this.original?.has_api_key ? ' · 已配置' : '')
    }
    if (type === 'pve' || type === 'openclash') {
      return (type === 'pve' ? 'PVE Token' : 'Clash Secret') + (this.original?.has_token ? ' · 已配置' : '')
    }
    return '密码' + (this.original?.has_password ? ' · 已配置' : '')
  }

  @Builder
  form() {
    Column({ space: 12 }) {
      Text(this.original ? '编辑设备' : '新增设备').fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      Choices({ items: ['pve', 'truenas', 'mikrotik', 'openwrt', 'openclash'], selected: this.draft.type,
        choose: (type: string) => {
          if (type !== this.draft.type) {
            this.draft.type = type
            this.secret = ''
            this.draft.username = ''
          }
        } })
      TextInput({ text: this.draft.id, placeholder: '设备 ID · 保存后不可改' }).enabled(!this.original)
        .onChange((v: string) => { this.draft.id = v })
      TextInput({ text: this.draft.name, placeholder: '名称 · 默认使用 ID' })
        .onChange((v: string) => { this.draft.name = v })
      TextInput({ text: this.draft.url, placeholder: 'https://host:port' })
        .onChange((v: string) => { this.draft.url = v })
      if (this.draft.type !== 'pve' && this.draft.type !== 'openclash') {
        TextInput({ text: this.draft.username, placeholder: '用户名' }).onChange((v: string) => { this.draft.username = v })
      }
      Text(this.credential(this.draft.type)).fontSize(14).fontColor($r('app.color.muted'))
      TextInput({ text: this.secret, placeholder: this.original ? '留空保留原凭据' : '输入凭据' })
        .type(InputType.Password).onChange((v: string) => { this.secret = v })
      Row() {
        Text('启用采集').fontColor($r('app.color.ink'))
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.draft.enabled }).onChange((v: boolean) => { this.draft.enabled = v })
      }.width('100%')
      Row() {
        Text('跳过 TLS 证书验证').fontColor($r('app.color.warning'))
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.draft.insecure_skip_verify })
          .onChange((v: boolean) => { this.draft.insecure_skip_verify = v })
      }.width('100%')
      Button('保存设备').width('100%').backgroundColor($r('app.color.primary'))
        .onClick(() => { this.save(this.draft, !this.original, this.secret) })
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
      .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Button(this.editing ? '取消' : '返回').backgroundColor($r('app.color.surface'))
          .fontColor($r('app.color.ink')).onClick(() => { this.goBack() })
        Blank()
        if (!this.editing) {
          Button('刷新').onClick(() => { this.reload() })
          Button('新增设备').backgroundColor($r('app.color.primary')).onClick(() => { this.edit() })
        }
      }.width('100%')
      if (this.notice || this.busy) {
        Text(this.busy ? (this.testing ? this.testing + ' · 测试中，最长 25 秒' : '处理中…') : this.notice)
          .fontColor(this.failed ? $r('app.color.danger') : $r('app.color.accent')).fontSize(14)
      }
      Scroll() {
        Column({ space: 12 }) {
          if (this.editing) {
            this.form()
          } else {
            if (!this.items.length && !this.busy && !this.failed) {
              Text('暂无设备，添加后可测试连接').fontColor($r('app.color.muted'))
            }
            ForEach(this.items, (d: DeviceConfig) => {
              Column({ space: 9 }) {
                Row() {
                  Text(d.name).fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).layoutWeight(1)
                  Badge({ label: d.enabled ? '已启用' : '已停用', good: d.enabled })
                }.width('100%')
                Text(d.type.toUpperCase() + ' · ' + d.id).fontSize(13).fontColor($r('app.color.cyan'))
                Text(d.url).fontSize(14).fontColor($r('app.color.muted'))
                if (d.insecure_skip_verify) {
                  Text('已跳过 TLS 验证').fontSize(13).fontColor($r('app.color.warning'))
                }
                Row({ space: 6 }) {
                  Button('编辑').fontSize(13).height(34).layoutWeight(1).padding(0)
                    .backgroundColor($r('app.color.surface')).fontColor($r('app.color.cyan'))
                    .onClick(() => { this.edit(d) })
                  Button(d.enabled ? '停用' : '启用').fontSize(13).height(34).layoutWeight(1).padding(0)
                    .backgroundColor($r('app.color.surface')).fontColor($r('app.color.cyan'))
                    .onClick(() => {
                      const next = new DeviceDraft(d)
                      next.enabled = !d.enabled
                      this.save(next, false, '')
                    })
                  Button(this.testing === d.id ? '测试中' : '测试连接').fontSize(13).height(34).layoutWeight(1.55).padding(0)
                    .backgroundColor($r('app.color.surface')).fontColor($r('app.color.cyan'))
                    .onClick(() => { this.test(d) })
                  Button('删除').fontSize(13).height(34).layoutWeight(1).padding(0)
                    .backgroundColor($r('app.color.danger_soft')).fontColor($r('app.color.danger'))
                    .onClick(() => { this.remove(d) })
                }.width('100%')
              }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
                .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
            })
          }
        }.width('100%').padding({ bottom: 24 })
      }.layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%').padding({ left: 16, right: 16 }).enabled(!this.busy)
  }
}
