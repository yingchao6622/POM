import { ApiClient } from '../core/ApiClient'
import { Point } from '../models/Models'
import { Choices } from './Controls'
import { message, rate } from './Format'

@Component
export struct Chart {
  @Prop @Watch('paint') values: number[] = []
  @Prop @Watch('paint') secondary: number[] = []
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true))
  private ready: boolean = false

  private line(data: number[], peak: number, color: string, tint: string): void {
    if (!data.length) {
      return
    }
    const c = this.ctx
    const height = c.height - 6
    c.beginPath()
    c.moveTo(0, height - data[0] / peak * (height - 6))
    for (let i = 1; i < data.length; i++) {
      c.lineTo(c.width * i / (data.length - 1), height - data[i] / peak * (height - 6))
    }
    if (data.length === 1) {
      c.lineTo(c.width, height - data[0] / peak * (height - 6))
    }
    c.strokeStyle = color
    c.lineWidth = 2
    c.stroke()
    c.lineTo(c.width, height)
    c.lineTo(0, height)
    c.closePath()
    const fill = c.createLinearGradient(0, 0, 0, height)
    fill.addColorStop(0, tint)
    fill.addColorStop(1, 'rgba(128,156,200,0)')
    c.fillStyle = fill
    c.fill()
  }

  private paint(): void {
    if (!this.ready || this.ctx.height < 12) {
      return
    }
    this.ctx.clearRect(0, 0, this.ctx.width, this.ctx.height)
    let peak = 0.01
    this.values.forEach((n: number) => { peak = Math.max(peak, n) })
    this.secondary.forEach((n: number) => { peak = Math.max(peak, n) })
    const c = this.ctx
    c.strokeStyle = 'rgba(132,153,183,0.32)'
    c.lineWidth = 1
    for (let i = 0; i <= 4; i++) {
      const y = 6 + (c.height - 12) * i / 4
      c.beginPath()
      c.moveTo(0, y)
      c.lineTo(c.width, y)
      c.stroke()
    }
    this.line(this.values, peak, '#069FB7', 'rgba(6,159,183,0.28)')
    this.line(this.secondary, peak, '#9270ED', 'rgba(146,112,237,0.24)')
  }

  private peakOf(data: number[]): string {
    let high = 0
    data.forEach((v: number) => { high = Math.max(high, v) })
    return rate(high)
  }

  build() {
    Column({ space: 8 }) {
      Canvas(this.ctx).height(136).width('100%').onReady(() => {
        this.ready = true
        this.paint()
      }).onAreaChange(() => { this.paint() })
      if (this.secondary.length) {
        Text('↓ 峰值 ' + this.peakOf(this.values) + '  ·  当前 ' + rate(this.values[this.values.length - 1] ?? 0))
          .fontFamily('monospace').fontSize(12).fontColor($r('app.color.cyan'))
        Text('↑ 峰值 ' + this.peakOf(this.secondary) + '  ·  当前 ' + rate(this.secondary[this.secondary.length - 1]))
          .fontFamily('monospace').fontSize(12).fontColor($r('app.color.purple'))
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct History {
  @Consume api: ApiClient
  @Prop @Watch('load') device: string = ''
  @Prop @Watch('load') metric: string = ''
  @State range: string = '1h'
  @State points: number[] = []
  @State info: string = ''
  @State span: string = ''
  private serial: number = 0

  aboutToAppear(): void {
    this.load()
  }

  private async load(): Promise<void> {
    const request = ++this.serial
    this.points = []
    this.span = ''
    this.info = '加载中…'
    if (!this.device || !this.metric) {
      return
    }
    try {
      const data = await this.api.series(this.device, this.metric, this.range)
      if (request !== this.serial) {
        return
      }
      const points: Point[] = data.points ?? []
      if (!points.length) {
        this.info = '暂无采样'
        return
      }
      let sum = 0
      let low = points[0].min
      let high = points[0].max
      this.points = points.map<number>((p: Point): number => {
        sum += p.avg
        low = Math.min(low, p.min)
        high = Math.max(high, p.max)
        return p.avg
      })
      this.info = '最新 ' + points[points.length - 1].avg.toFixed(2) + '   均值 ' + (sum / points.length).toFixed(2) + '   最低 ' + low.toFixed(2) +
        '   最高 ' + high.toFixed(2) + ' ' + data.unit
      this.span = points[0].ts.slice(5, 16) + ' → ' + points[points.length - 1].ts.slice(5, 16) + ' · ' + data.resolution
    } catch (e) {
      if (request === this.serial) {
        this.info = message(e as Error)
      }
    }
  }

  build() {
    Column({ space: 12 }) {
      Text(this.metric).fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      Choices({ items: ['1h', '24h', '7d', '30d', '1y'], selected: this.range, choose: (value: string) => {
        this.range = value
        this.load()
      } })
      if (this.points.length) {
        Chart({ values: this.points })
        Text(this.span).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
      }
      Text(this.info).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(20)
      .backgroundColor($r('app.color.panel')).border({ width: 1, color: $r('app.color.stroke') })
  }
}
