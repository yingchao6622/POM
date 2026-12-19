import SwiftUI

@MainActor
struct PVEView: View {
    var body: some View {
        DeviceScreen(kind: .pve) { device in
            Remote(fetch: { try await $0.cluster(device.id) }) { cluster in
                ClusterPanel(id: device.id, cluster: cluster)
            }
        }.navigationTitle("PVE 集群")
    }
}

private extension Power {
    var label: String {
        switch self {
        case .start: return "启动"
        case .stop: return "强制停止"
        case .shutdown: return "正常关机"
        case .reboot: return "重启"
        case .suspend: return "挂起"
        case .resume: return "恢复"
        }
    }
}

private struct PowerRequest: Identifiable {
    let id = UUID()
    let resource: Resource
    let power: Power
}

@MainActor
private struct ClusterPanel: View {
    @Environment(Dashboard.self) private var model
    let id: String
    let cluster: Cluster
    @State private var node = ""
    @State private var filter = ""
    @State private var pending: PowerRequest?
    private var metrics: [String] {
        node.isEmpty ? Kind.pve.metrics : ["pve.node.\(node).cpu_pct", "pve.node.\(node).mem_pct"] + Kind.pve.metrics
    }
    private var guests: [Resource] {
        cluster.resources.filter { (node.isEmpty || $0.node == node) && (filter.isEmpty || $0.type == filter) }
    }
    var body: some View {
        List {
            Section("集群 · \(cluster.nodes.count) 节点 · \(cluster.resources.count) 实例") {
                Picker("节点", selection: $node) {
                    Text("全部").tag("")
                    ForEach(cluster.nodes, id: \.name) { Text($0.name).tag($0.name) }
                }
                ForEach(cluster.nodes.filter { node.isEmpty || node == $0.name }, id: \.name) { n in
                    VStack(spacing: 10) {
                        HStack {
                            Text(n.name).bold()
                            Badge(text: n.status, good: n.status == "online")
                            Spacer()
                            Text("CPU \(Format.number(n.cpu_pct))%")
                        }
                        Usage(title: "内存", used: n.mem_used, total: n.mem_total)
                        Usage(title: "系统盘", used: n.disk_used, total: n.disk_total)
                        LabeledContent("运行 " + Format.duration(n.uptime), value: n.load_avg.map(Format.number).joined(separator: " / ")).font(.caption)
                    }.padding(.vertical, 6)
                }
            }
            Section("实例 · \(guests.count)") {
                Picker("类型", selection: $filter) {
                    Text("全部").tag("")
                    Text("VM").tag("qemu")
                    Text("LXC").tag("lxc")
                }.pickerStyle(.segmented)
                ForEach(guests, id: \.vmid) { vm in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("#\(vm.vmid) " + vm.name).bold()
                            Spacer()
                            Badge(text: vm.status, good: vm.status == "running")
                            Menu {
                                ForEach(Power.allCases, id: \.self) { p in
                                    Button(p.label) { pending = PowerRequest(resource: vm, power: p) }
                                }
                            } label: { Image(systemName: "power.circle.fill").font(.title2) }
                        }
                        Text("\(vm.node) · \(vm.type) · CPU \(Format.number(vm.cpu_pct))%").font(.caption)
                        Usage(title: "内存", used: vm.mem_used, total: vm.mem_total)
                    }.padding(.vertical, 5)
                }
            }
            History(id: id, metrics: metrics).id(node)
        }
        .alert(item: $pending) { item in
            let vm = item.resource
            return Alert(title: Text("确认\(item.power.label)？"),
                         message: Text("\(vm.node) · #\(vm.vmid) \(vm.name)"),
                         primaryButton: .destructive(Text(item.power.label)) {
                             model.perform { try await $0.power(id, vm, item.power) }
                         }, secondaryButton: .cancel(Text("取消")))
        }
    }
}
