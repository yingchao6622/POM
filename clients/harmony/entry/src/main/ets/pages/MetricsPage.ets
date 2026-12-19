import { History } from '../components/History'
import { Choices } from '../components/Controls'

@Component
export struct MetricsPage {
  @Prop id: string = ''
  @Prop kind: string = ''
  @State metric: string = ''
  @State custom: string = ''

  private options(): string[] {
    if (this.kind === 'openclash') {
      return ['openclash.down_bps', 'openclash.up_bps', 'openclash.connections', 'mem_used_bytes']
    }
    const items = ['mem_pct', 'mem_used_bytes', 'mem_total_bytes']
    if (this.kind !== 'openwrt') {
      items.unshift('cpu_pct')
    }
    if (this.kind !== 'mikrotik') {
      items.push('uptime_sec')
    }
    if (this.kind === 'pve' || this.kind === 'openwrt') {
      items.push('load_1m')
    }
    if (this.kind === 'mikrotik' || this.kind === 'openwrt') {
      items.push('temp_c', 'net_rx_bps', 'net_tx_bps')
    } else {
      items.push('disk_pct')
    }
    return items
  }

  aboutToAppear(): void {
    this.metric = this.options()[0]
  }

  build() {
    Column({ space: 12 }) {
      Text('历史统计').fontSize(19).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      Choices({ items: this.options(), selected: this.metric, choose: (name: string) => { this.metric = name } })
      Row({ space: 6 }) {
        TextInput({ placeholder: '输入节点、存储池或接口指标', text: this.custom })
          .layoutWeight(1).onChange((value: string) => { this.custom = value })
        Button('查询').enabled(!!this.custom.trim()).onClick(() => { this.metric = this.custom.trim() })
      }
      History({ device: this.id, metric: this.metric })
    }.alignItems(HorizontalAlign.Start)
  }
}
