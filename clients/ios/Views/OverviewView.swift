import SwiftUI
import Charts

@MainActor
struct OverviewView: View {
    @Environment(Dashboard.self) private var model
    @State private var showAlerts = false
    var body: some View {
        List {
            if let o = model.overview {
                let s = o.summary
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    metric("在线设备", "antenna.radiowaves.left.and.right", "\(s.devices_online) / \(s.devices_total)",
                           s.devices_online == s.devices_total ? Theme.good : Theme.warning)
                    Button { showAlerts = true } label: {
                        metric("活跃告警", "bell.fill", String(s.alerts_count), s.alerts_count == 0 ? Theme.good : Theme.danger)
                    }
                    metric("节点 / VM", "server.rack", "\(s.nodes_total) / \(s.vm_total)", Theme.info)
                    metric("LXC 容器", "shippingbox.fill", String(s.lxc_total), Theme.info)
                    metric("下载", "arrow.down", Format.rate(model.samples.last?.down ?? s.openclash_down_bps), Theme.download)
                    metric("上传", "arrow.up", Format.rate(model.samples.last?.up ?? s.openclash_up_bps), Theme.upload)
                }.buttonStyle(.plain).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                Section {
                    NavigationLink { OpenClashView() } label: {
                        Label("OpenClash · " + s.openclash_mode, systemImage: "bolt.fill")
                    }
                    TrafficChart()
                } footer: {
                    Text(model.status).font(.caption)
                }
                Section("基础设施") {
                    NavigationLink { PVEView() } label: {
                        Label("PVE · \(s.nodes_total) 节点", systemImage: "server.rack")
                        Spacer()
                        Text("\(s.vm_total) VM · \(s.lxc_total) LXC").font(.caption)
                    }
                    NavigationLink { TrueNASView() } label: {
                        Label("TrueNAS", systemImage: "externaldrive.fill")
                        Spacer()
                        Badge(text: s.truenas_healthy ? "池健康" : "需检查", good: s.truenas_healthy)
                    }
                    NavigationLink { NetworkView() } label: {
                        Label("MikroTik / OpenWrt", systemImage: "network")
                    }
                }
                Section("设备状态") {
                    ForEach(o.devices) { d in
                        VStack(alignment: .leading) {
                            HStack {
                                Text(d.name)
                                Spacer()
                                Badge(text: d.online ? "\(d.latency_ms) ms" : "离线", good: d.online)
                            }
                            if !d.error.isEmpty { Text(d.error).font(.caption).foregroundStyle(Theme.danger) }
                        }
                    }
                }
                Section("最近告警") {
                    if model.alerts.isEmpty { Text("暂无告警") }
                    ForEach(model.alerts.prefix(3)) { AlertRow(event: $0) }
                }
            } else {
                ContentUnavailableView("POM", systemImage: "antenna.radiowaves.left.and.right",
                                       description: Text(model.configured ? model.status : "先配置后端地址和令牌"))
                NavigationLink("连接设置") { SettingsView() }
            }
        }.navigationTitle("总览")
        .navigationDestination(isPresented: $showAlerts) { AlertList() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink { DeviceManagement() } label: {
                    Label("设备管理", systemImage: "slider.horizontal.3")
                }.disabled(!model.configured)
            }
        }.refreshable { await model.refresh() }
    }

    private func metric(_ title: String, _ icon: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(Theme.caption).foregroundStyle(color)
            Text(value).font(Theme.metric).lineLimit(1).minimumScaleFactor(0.52)
                .contentTransition(.numericText())
        }.frame(maxWidth: .infinity, alignment: .leading).panel()
    }
}

@MainActor
private struct TrafficChart: View {
    @Environment(Dashboard.self) private var model
    var body: some View {
        let speeds = model.samples
        VStack(spacing: 12) {
            if speeds.isEmpty {
                Text("等待实时采样").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack {
                    Text("↓ 峰值 " + Format.rate(speeds.map(\.down).max() ?? 0)).foregroundStyle(Theme.download)
                    Spacer()
                    Text("↑ 峰值 " + Format.rate(speeds.map(\.up).max() ?? 0)).foregroundStyle(Theme.upload)
                }.font(Theme.caption)
                Chart {
                    ForEach([false, true], id: \.self) { upload in
                        let color = upload ? Theme.upload : Theme.download
                        let direction = upload ? "上传" : "下载"
                        ForEach(speeds, id: \.time) { sample in
                            let rate = upload ? sample.up : sample.down
                            AreaMark(x: .value("时间", sample.time), y: .value("B/s", rate),
                                     series: .value("方向", direction), stacking: .unstacked)
                                .foregroundStyle(Theme.fill(color))
                            LineMark(x: .value("时间", sample.time), y: .value("B/s", rate),
                                     series: .value("方向", direction)).foregroundStyle(color)
                        }
                        if let last = speeds.last {
                            PointMark(x: .value("时间", last.time), y: .value("B/s", upload ? last.up : last.down))
                                .foregroundStyle(color).symbolSize(28)
                        }
                    }
                }.metricAxis(Format.rate).chartXAxis(.hidden).frame(height: 144)
            }
        }.padding(.vertical, 8)
    }
}
