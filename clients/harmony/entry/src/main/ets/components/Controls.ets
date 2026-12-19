import { bytes } from './Format'

@Component
export struct Badge {
  @Prop label: string = ''
  @Prop good: boolean = true

  build() {
    Text(this.label).fontSize(12).fontWeight(FontWeight.Medium).padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(16).backgroundColor(this.good ? $r('app.color.selected') : $r('app.color.danger_soft'))
      .fontColor(this.good ? $r('app.color.accent') : $r('app.color.danger'))
  }
}

@Component
export struct Meter {
  @Prop label: string = ''
  @Prop used: number = 0
  @Prop total: number = 0

  build() {
    Column({ space: 6 }) {
      Text(this.label + '   ' + bytes(this.used) + ' / ' + bytes(this.total)).fontSize(14).fontColor($r('app.color.muted')).lineHeight(21)
      Progress({ value: this.total > 0 ? this.used / this.total * 100 : 0, total: 100, type: ProgressType.Linear })
        .color(this.used > this.total * 0.9 ? $r('app.color.danger') : $r('app.color.accent')).width('100%')
    }.alignItems(HorizontalAlign.Start)
  }
}

@Component
export struct Choices {
  @Prop items: string[] = []
  @Prop selected: string = ''
  choose: (item: string) => void = () => {}

  build() {
    Scroll() {
      Row({ space: 7 }) {
        ForEach(this.items, (item: string) => {
          Button(item).height(34).fontSize(13).padding({ left: 14, right: 14 }).borderRadius(12)
            .fontColor(item === this.selected ? Color.White : $r('app.color.ink'))
            .backgroundColor(item === this.selected ? $r('app.color.primary') : $r('app.color.surface'))
            .onClick(() => this.choose(item))
        }, (item: string) => item)
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
  }
}
