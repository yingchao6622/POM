@Entry
@Component
struct PomWidgetCard {
  @LocalStorageProp('online') online: string = '—'
  @LocalStorageProp('speed') speed: string = '等待应用同步'
  @LocalStorageProp('alarms') alarms: string = '—'

  build() {
    Column({ space: 6 }) {
      Text('POM   /   在线').fontColor('#78E5CF').fontSize(14)
      Text(this.online).fontSize(28).fontWeight(FontWeight.Bold).fontColor(Color.White)
      Text(this.speed).fontSize(12).fontColor('#CFE2F8')
      Text('告警  ' + this.alarms).fontSize(13).fontColor('#FFD389')
    }.width('100%').height('100%').padding(14).justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Start).backgroundColor('#133448')
      .onClick(() => {
        postCardAction(this, { action: 'router', abilityName: 'EntryAbility' })
      })
  }
}
