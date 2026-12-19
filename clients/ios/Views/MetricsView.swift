import SwiftUI

extension Kind {
    var metrics: [String] {
        let memory = ["mem_pct", "mem_used_bytes", "mem_total_bytes"]
        let network = ["net_rx_bps", "net_tx_bps", "temp_c"]
        switch self {
        case .pve: return ["cpu_pct", "disk_pct", "load_1m", "uptime_sec"] + memory
        case .truenas: return ["cpu_pct", "disk_pct", "uptime_sec"] + memory
        case .mikrotik: return network + ["cpu_pct"] + memory
        case .openwrt: return network + ["load_1m", "uptime_sec"] + memory
        case .openclash: return ["openclash.down_bps", "openclash.up_bps", "openclash.connections", "mem_used_bytes"]
        }
    }
}

@MainActor
struct MetricsView: View {
    var body: some View {
        DeviceScreen(kind: nil) { device in
            List { History(id: device.id, metrics: device.type.metrics) }
        }.navigationTitle("历史统计")
    }
}
