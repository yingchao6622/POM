import SwiftUI

@MainActor
struct TrueNASView: View {
    @Environment(Dashboard.self) private var model
    var body: some View {
        DeviceScreen(kind: .truenas) { device in
            Remote(fetch: { try await $0.nas(device.id) }) { nas in
                List {
                    Section(nas.hostname) {
                        LabeledContent(nas.version, value: Format.duration(nas.uptime_sec))
                        LabeledContent("CPU", value: Format.number(nas.cpu_pct) + "%")
                        Usage(title: "内存", used: nas.mem_used, total: nas.mem_total)
                    }
                    Section("ZFS 存储池") {
                        ForEach(nas.pools, id: \.name) { pool in
                            HStack {
                                Ring(fraction: pool.used_pct / 100, text: Format.number(pool.used_pct) + "%")
                                VStack {
                                    HStack {
                                        Text(pool.name).bold()
                                        Spacer()
                                        Badge(text: pool.status, good: pool.healthy && pool.status == "ONLINE")
                                    }
                                    Usage(title: "容量", used: pool.used_bytes, total: pool.total_bytes)
                                }
                            }
                        }
                    }
                    Section("磁盘") {
                        ForEach(nas.disks, id: \.name) { disk in
                            VStack(alignment: .leading) {
                                HStack {
                                    Text(disk.name).bold()
                                    Text(Format.bytes(disk.size_bytes))
                                    Spacer()
                                    Text(Format.number(disk.temp_c) + "°C")
                                        .foregroundStyle(disk.temp_c > 50 ? Color.orange : Color.primary)
                                }
                                Text(disk.model + " · " + disk.serial).font(.caption)
                                Badge(text: "SMART " + disk.smart_status, good: ["OK", "PASSED"].contains(disk.smart_status.uppercased()))
                            }
                        }
                    }
                    Section("系统告警") {
                        ForEach(nas.alerts, id: \.uuid) { alert in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(alert.level + " · " + alert.datetime).font(.caption)
                                Text(alert.formatted)
                                Button(alert.dismissed ? "已忽略" : "忽略告警") {
                                    model.perform { try await $0.dismiss(device.id, alert.uuid) }
                                }.disabled(alert.dismissed)
                            }
                        }
                    }
                    History(id: device.id, metrics: Kind.truenas.metrics + nas.pools.map { "truenas.pool.\($0.name).used_pct" })
                }
            }
        }.navigationTitle("TrueNAS")
    }
}
