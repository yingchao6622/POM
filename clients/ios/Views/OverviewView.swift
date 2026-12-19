import SwiftUI
import Charts

@MainActor
struct OverviewView: View {
    @Environment(Dashboard.self) private var model
    var body: some View {
        List {
            if let o = model.overview {
                let s = o.summary
                Section {
                    HStack(spacing: 18) {
                        Ring(fraction: Double(s.devices_online) / Double(max(1, s.devices_total)),
                             text: "\(s.devices_online)/\(s.devices_total)")
                        VStack(alignment: .leading, spacing: 6) {
                            Text("设备在线").font(.title3.bold())
                            Text(model.status).font(.caption)
                        }
                        Spacer()
                        NavigationLink { AlertList() } label: {
                            Badge(text: "\(s.alerts_count) 告警", good: s.alerts_count == 0)
                        }.fixedSize()
                    }.padding(.vertical, 6)
                }
                Section {
                    NavigationLink { OpenClashView() } label: {
                        Label("OpenClash · " + s.openclash_mode, systemImage: "bolt.fill")
                    }
                    TrafficChart(summary: s)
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
                            if !d.error.isEmpty { Text(d.error).font(.caption).foregroundStyle(.orange) }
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
        }.navigationTitle("总览").refreshable { await model.refresh() }
    }
}

@MainActor
private struct TrafficChart: View {
    @Environment(Dashboard.self) private var model
    let summary: Summary
    var body: some View {
        let speeds = model.samples
        VStack(spacing: 12) {
            HStack {
                Text("↓ " + Format.rate(speeds.last?.down ?? summary.openclash_down_bps)).foregroundStyle(.teal)
                Spacer()
                Text("↑ " + Format.rate(speeds.last?.up ?? summary.openclash_up_bps)).foregroundStyle(.indigo)
            }.font(.headline.monospacedDigit())
            Chart(speeds, id: \.time) { s in
                LineMark(x: .value("时间", s.time), y: .value("B/s", s.down))
                    .foregroundStyle(by: .value("方向", "下载"))
                LineMark(x: .value("时间", s.time), y: .value("B/s", s.up))
                    .foregroundStyle(by: .value("方向", "上传"))
            }.chartForegroundStyleScale(["下载": Color.teal, "上传": Color.indigo])
                .chartLegend(.hidden).chartXAxis(.hidden).frame(height: 125)
        }.padding(.vertical, 8)
    }
}
