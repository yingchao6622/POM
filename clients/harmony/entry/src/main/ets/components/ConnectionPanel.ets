import { ApiClient } from '../core/ApiClient'
import { ConnectionBook, Flow, FlowOptions, selectFlows } from '../core/Connections'
import { Choices } from './Controls'
import { bytes, rate, confirmAction, message } from './Format'

@Component
export struct ConnectionPanel {
  @Consume api: ApiClient
  @Consume @Watch('schedule') visible: boolean
  @Prop device: string = ''
  book: ConnectionBook = new ConnectionBook()
  @State paused: boolean = false
  @State busy: boolean = false
  @State feedback: string = ''
  @State errorText: string = ''
  @State view: string = '活跃'
  @State source: string = ''
  @State network: string = '全部'
  @State chain: string = ''
  @State query: string = ''
  @State order: string = '下载速率'
  @State options: FlowOptions = new FlowOptions([], '', '')
  @State results: Flow[] = []
  @State total: number = 0
  @State limit: number = 60
  private mounted: boolean = false
  private timer: number = -1
  private revision: number = 0

  aboutToAppear(): void {
    this.mounted = true
    this.filter()
    this.refresh()
  }

  aboutToDisappear(): void {
    this.mounted = false
    this.stopTimer()
  }

  private stopTimer(): void {
    clearTimeout(this.timer)
    this.timer = -1
    this.revision++
  }

  private schedule(): void {
    this.stopTimer()
    if (this.mounted && this.visible && !this.paused && !this.busy) {
      this.timer = setTimeout(() => { this.refresh(true) }, 2000)
    }
  }

  private filter(reset: boolean = true): void {
    const rows = this.view === '活跃' ? this.book.active : this.book.history
    this.total = rows.length
    this.options = new FlowOptions(rows, this.source, this.chain)
    this.results = selectFlows(rows, this.source, this.network, this.chain, this.query, this.order)
    if (reset) {
      this.limit = 60
    }
  }

  private async refresh(auto: boolean = false): Promise<void> {
    this.stopTimer()
    const ticket = this.revision
    if (!auto) {
      this.busy = true
    }
    try {
      const snapshot = await this.api.connections(this.device)
      if (ticket !== this.revision || !this.mounted) {
        return
      }
      if (snapshot.connections === undefined) {
        throw new Error('缺少连接列表')
      }
      const items = snapshot.connections ?? []
      if (!Array.isArray(items)) {
        throw new Error('连接列表格式错误')
      }
      this.book.update(items, Date.now())
      this.filter(false)
      this.errorText = ''
    } catch (e) {
      if (ticket === this.revision) {
        this.errorText = '刷新失败 · ' + message(e as Error)
      }
    } finally {
      if (!auto && this.mounted) {
        this.busy = false
      }
      if (ticket === this.revision || !auto) {
        this.schedule()
      }
    }
  }

  private async closeOne(id: string): Promise<boolean> {
    try {
      await this.api.close(this.device, id)
      return true
    } catch (e) {
      this.feedback = message(e as Error)
      return false
    }
  }

  private async disconnect(ids: string[], all: boolean): Promise<void> {
    if (!this.mounted || this.busy || this.view !== '活跃') {
      return
    }
    this.stopTimer()
    this.busy = true
    this.feedback = ''
    try {
      if (all) {
        await this.api.closeAll(this.device)
        this.feedback = '已提交全部断开请求'
      } else {
        let failed = 0
        for (let i = 0; i < ids.length; i += 4) {
          const batch = ids.slice(i, i + 4).map<Promise<boolean>>((id: string) => this.closeOne(id))
          const done = await Promise.all(batch)
          failed += done.filter((ok: boolean) => !ok).length
        }
        this.feedback = '断开成功 ' + (ids.length - failed) + ' / ' + ids.length +
          (failed ? ' · 失败 ' + failed + ' · ' + this.feedback : '')
      }
    } catch (e) {
      this.feedback = message(e as Error)
    } finally {
      if (this.mounted) {
        await this.refresh()
      }
    }
  }

  private confirmFiltered(): void {
    const ids = this.results.map<string>((f: Flow) => f.data.id)
    confirmAction('断开当前筛选的 ' + ids.length + ' 条连接（含未展开项）', () => {
      this.disconnect(ids, false)
    })
  }

  @Builder
  card(f: Flow) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(f.title).fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).layoutWeight(1)
        Text((f.data.metadata.network || '—').toUpperCase() + ' / ' + (f.data.metadata.type || '—'))
          .fontSize(12).fontColor($r('app.color.accent')).backgroundColor($r('app.color.selected'))
          .padding(6).borderRadius(10)
      }.width('100%')
      Text(f.route).fontSize(13).fontFamily('monospace').fontColor($r('app.color.muted'))
      Text(f.rule).fontSize(14).fontColor($r('app.color.ink'))
      Text(f.path || '无链路').fontSize(13).fontColor($r('app.color.muted'))
      if (f.data.metadata.process) {
        Text('进程 · ' + f.data.metadata.process).fontSize(13).fontColor($r('app.color.muted'))
      }
      Row({ space: 6 }) {
        Text('↓ ' + rate(f.down) + '\n总下载 ' + bytes(f.data.download)).layoutWeight(1)
          .fontSize(13).lineHeight(20).fontColor($r('app.color.cyan'))
        Text('↑ ' + rate(f.up) + '\n总上传 ' + bytes(f.data.upload)).layoutWeight(1)
          .fontSize(13).lineHeight(20).fontColor($r('app.color.purple'))
      }.width('100%')
      Row() {
        Text((f.closed ? '已关闭 · ' : '已连接 · ') + f.duration()).fontSize(13).fontColor($r('app.color.muted'))
        Blank()
        if (!f.closed) {
          Button('断开').height(32).fontSize(13).enabled(!this.busy).backgroundColor($r('app.color.danger_soft'))
            .fontColor($r('app.color.danger')).onClick(() => { this.disconnect([f.data.id], false) })
        }
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
      .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text('匹配 ' + this.results.length + ' / ' + this.total).fontSize(14).fontColor($r('app.color.muted')).layoutWeight(1)
        Button(this.paused ? '恢复自动刷新' : '暂停自动刷新').height(34).fontSize(13).enabled(!this.busy)
          .onClick(() => {
            this.paused = !this.paused
            if (this.paused) {
              this.stopTimer()
            } else {
              this.refresh()
            }
          })
        Button(this.busy ? '处理中' : '刷新').height(34).fontSize(13).enabled(!this.busy)
          .onClick(() => { this.refresh() })
      }.width('100%')
      if (this.feedback || this.errorText) {
        Text(this.feedback + (this.errorText ? ' ' + this.errorText : '')).fontSize(13).fontColor($r('app.color.muted'))
      }
      Choices({ items: ['活跃', '已关闭'], selected: this.view, choose: (v: string) => {
        this.view = v
        this.filter()
      } })
      TextInput({ placeholder: '域名、IP、端口、规则、链路或进程', text: this.query }).onChange((v: string) => {
        this.query = v
        this.filter()
      })
      Choices({ items: this.options.sources, selected: this.options.label(this.source), choose: (v: string) => {
        this.source = v === '全部来源' ? '' : v.split(' · ')[0]
        this.filter()
      } })
      Choices({ items: ['全部', 'TCP', 'UDP'], selected: this.network, choose: (v: string) => {
        this.network = v
        this.filter()
      } })
      Choices({ items: this.options.chains, selected: this.chain ? '经由 ' + this.chain : '全部链路', choose: (v: string) => {
        this.chain = v === '全部链路' ? '' : v.slice(3)
        this.filter()
      } })
      Choices({ items: ['下载速率', '上传速率', '总下载', '总上传', '最新', '域名'], selected: this.order,
        choose: (v: string) => {
          this.order = v
          this.filter()
        } })
      if (this.view === '活跃') {
        Row({ space: 8 }) {
          Button('断开当前筛选结果').fontSize(13).layoutWeight(1).enabled(!this.busy && this.results.length > 0)
            .backgroundColor($r('app.color.danger_soft')).fontColor($r('app.color.danger'))
            .onClick(() => { this.confirmFiltered() })
          Button('全部断开').fontSize(13).enabled(!this.busy && this.total > 0)
            .backgroundColor($r('app.color.danger_soft')).fontColor($r('app.color.danger')).onClick(() => {
              confirmAction('断开全部活跃连接（包括筛选之外的连接）', () => { this.disconnect([], true) })
            })
        }.width('100%')
      }
      if (!this.results.length) {
        Text('暂无匹配连接').fontSize(14).fontColor($r('app.color.muted'))
      }
      ForEach(this.results.slice(0, this.limit), (f: Flow) => {
        this.card(f)
      }, (f: Flow) => JSON.stringify(f))
      if (this.results.length > this.limit) {
        Button('显示更多 · 共 ' + this.results.length).onClick(() => { this.limit += 60 })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
