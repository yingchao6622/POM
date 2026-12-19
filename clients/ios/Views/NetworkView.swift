import SwiftUI

@MainActor
struct NetworkView: View {
    @State private var kind = Kind.mikrotik
    var body: some View {
        VStack {
            Picker("平台", selection: $kind) {
                Text("MikroTik v7").tag(Kind.mikrotik)
                Text("OpenWrt").tag(Kind.openwrt)
            }.pickerStyle(.segmented).padding(.horizontal)
            DeviceScreen(kind: kind) { device in
                if device.type == .mikrotik {
                    Remote(fetch: { try await $0.router(device.id) }) { r in
                        List {
                            Section(r.identity) {
                                LabeledContent(r.board_name + " · " + r.version, value: r.uptime)
                                LabeledContent("CPU", value: Format.number(r.cpu_load) + "%")
                                LabeledContent("温度", value: Format.number(r.temp_c) + "°C")
                                Usage(title: "内存", used: r.mem_used, total: r.mem_total)
                            }
                            Interfaces(device: device, ports: r.interfaces)
                            Section("DHCP 租约 · \(r.dhcp_leases.count)") {
                                ForEach(r.dhcp_leases.indices, id: \.self) { i in
                                    let lease = r.dhcp_leases[i]
                                    LabeledContent(lease.host ?? lease.mac ?? "未知主机", value: (lease.address ?? "") + " " + (lease.status ?? ""))
                                }
                            }
                        }
                    }
                } else {
                    Remote(fetch: { try await $0.wrt(device.id) }) { w in
                        List {
                            Section(w.hostname) {
                                LabeledContent(w.model + " · " + w.release, value: Format.duration(w.uptime_sec))
                                LabeledContent("负载", value: w.load.map(Format.number).joined(separator: " / "))
                                LabeledContent("温度", value: Format.number(w.temp_c) + "°C")
                                Usage(title: "内存", used: w.mem_used, total: w.mem_total)
                            }
                            Interfaces(device: device, ports: w.interfaces)
                        }
                    }
                }
            }.id(kind)
        }.navigationTitle("网络")
    }
}

@MainActor
private struct Interfaces: View {
    @Environment(Dashboard.self) private var model
    let device: Device
    let ports: [NetInterface]
    @State private var pending: NetInterface?
    private var metrics: [String] {
        device.type.metrics + ports.flatMap { port in
            ["rx_bps", "tx_bps"].map { "\(device.type.rawValue).iface.\(port.name).\($0)" }
        }
    }
    var body: some View {
        Section("网络接口") {
            if let speed = model.traffic[device.id] {
                LabeledContent("实时总计", value: "↓ " + Format.rate(speed.rx_bps ?? 0) + " ↑ " + Format.rate(speed.tx_bps ?? 0))
            }
            ForEach(ports, id: \.name) { port in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(port.name).bold()
                        Badge(text: port.running ? "UP" : "DOWN", good: port.running)
                        Spacer()
                        if device.type == .mikrotik {
                            Toggle("启用", isOn: Binding(get: { !port.disabled }, set: { _ in pending = port })).labelsHidden()
                        }
                    }
                    Text("↓ " + Format.rate(port.rx_bps) + "   ↑ " + Format.rate(port.tx_bps)).monospacedDigit()
                    Text("\(port.type) · RX \(Format.bytes(port.rx_bytes)) · TX \(Format.bytes(port.tx_bytes))").font(.caption).foregroundStyle(.secondary)
                }
            }
        }.alert("更改接口可能中断网络", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { port in
            Button((port.disabled ? "启用 " : "禁用 ") + port.name, role: .destructive) {
                model.perform { try await $0.toggle(device.id, port.name, disabled: !port.disabled) }
            }
            Button("取消", role: .cancel) {}
        }
        History(id: device.id, metrics: metrics)
    }
}
