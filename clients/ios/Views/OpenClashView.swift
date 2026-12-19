import SwiftUI

@MainActor
struct OpenClashView: View {
    var body: some View {
        DeviceScreen(kind: .openclash) { device in
            ClashPanel(id: device.id)
        }.navigationTitle("OpenClash")
    }
}

@MainActor
private struct ClashPanel: View {
    @Environment(Dashboard.self) private var model
    let id: String
    @State private var page = "策略"
    private let pages = ["策略", "连接", "规则", "订阅", "配置", "日志"]
    var body: some View {
        VStack {
            Picker("面板", selection: $page) {
                ForEach(pages, id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented).padding(.horizontal)
            switch page {
            case "策略":
                Remote(fetch: { try await $0.proxies(id) }) { response in
                    ProxyGrid(id: id, proxies: response.proxies)
                }
            case "连接":
                Remote(fetch: { try await $0.connections(id) }) { response in
                    ActiveConnections(id: id, data: response)
                }
            case "规则":
                Remote(fetch: { try await $0.rules(id) }) { response in
                    RuleList(rules: response.rules)
                }
            case "订阅": ProviderList(id: id)
            case "配置":
                Remote(fetch: { try await $0.clash(id) }) { status in
                    ClashSettings(id: id, status: status)
                }
            default:
                let logs = model.logs[id] ?? []
                List {
                    if logs.isEmpty { Text("等待日志 · " + model.status) }
                    ForEach(logs.indices, id: \.self) { i in
                        let event = logs[i]
                        VStack(alignment: .leading, spacing: 5) {
                            Text(event.ts + " · " + event.payload.type).foregroundStyle(.secondary)
                            Text(event.payload.payload).textSelection(.enabled)
                        }.font(.caption.monospaced())
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

@MainActor
private struct ProxyGrid: View {
    @Environment(Dashboard.self) private var model
    let id: String
    let proxies: [String: Proxy]
    @State private var selected = ""
    @State private var delays: [String: Int] = [:]
    private var groups: [String] { proxies.keys.filter { proxies[$0]?.all != nil }.sorted() }
    private var group: String { groups.contains(selected) ? selected : groups.first ?? "" }

    var body: some View {
        let proxy = proxies[group]
        let speed = model.traffic[id]
        List {
            Section {
                HStack {
                    Label(Format.rate(speed?.down_bps ?? 0), systemImage: "arrow.down").foregroundStyle(.teal)
                    Spacer()
                    Label(Format.rate(speed?.up_bps ?? 0), systemImage: "arrow.up").foregroundStyle(.indigo)
                }.font(.headline.monospacedDigit())
                Remote(fetch: { try await $0.clash(id) }) { status in
                    ModePicker(id: id, mode: status.mode)
                }
            }
            if let proxy {
                Section {
                    Picker("策略组", selection: Binding(get: { group }, set: { selected = $0 })) {
                        ForEach(groups, id: \.self) { Text($0).tag($0) }
                    }
                    LabeledContent(proxy.type ?? "", value: proxy.now ?? "未选择")
                    Button("整组测速", systemImage: "speedometer") {
                        let target = group
                        model.perform { api in
                            let result = try await api.delays(id, target)
                            delays.merge(result.delays) { _, new in new }
                        }
                    }
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 12)], spacing: 12) {
                ForEach(proxy?.all ?? proxies.keys.sorted(), id: \.self) { name in
                    tile(name, active: proxy?.now == name)
                }
            }.buttonStyle(.plain).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
    }

    private func tile(_ name: String, active: Bool) -> some View {
        let ms = delays[name] ?? proxies[name]?.history?.last?.delay
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                let target = group
                model.perform { try await $0.select(id, target, name) }
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(name).font(.subheadline.bold()).lineLimit(2)
                    Text(proxies[name]?.type ?? "代理").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.disabled(group.isEmpty)
            Button {
                model.perform { api in
                    let result = try await api.delay(id, name)
                    delays[name] = result.delay_ms
                }
            } label: {
                let label = ms.map { $0 > 0 ? "\($0) ms" : "超时" } ?? "测速"
                Label(label, systemImage: "speedometer").font(.caption.bold())
                    .foregroundStyle(ms.map(Format.latency) ?? Color.secondary)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            }
        }.padding(12)
        .background(active ? Color.teal.opacity(0.15) : Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(active ? Color.teal : Color.clear, lineWidth: 2))
    }
}

@MainActor
private struct ModePicker: View {
    @Environment(Dashboard.self) private var model
    let id, mode: String
    var body: some View {
        Picker("模式", selection: Binding(get: { mode.lowercased() }, set: { choice in
            model.perform { try await $0.patch(id, Patch(mode: choice)) }
        })) {
            Text("规则").tag("rule")
            Text("全局").tag("global")
            Text("直连").tag("direct")
        }.pickerStyle(.segmented)
    }
}

@MainActor
private struct ActiveConnections: View {
    @Environment(Dashboard.self) private var model
    let id: String
    let data: Connections
    @State private var search = ""
    @State private var confirm = false
    private func detail(_ c: Connection) -> String {
        [c.metadata.host, c.metadata.destinationIP, c.metadata.sourceIP, c.metadata.network, c.rule,
         c.chains?.joined(separator: " → ")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private var filtered: [Connection] {
        (data.connections ?? []).filter { search.isEmpty || detail($0).localizedCaseInsensitiveContains(search) }
    }
    var body: some View {
        List {
            Section("匹配 \(filtered.count) 条 · ↓ \(Format.bytes(data.downloadTotal)) ↑ \(Format.bytes(data.uploadTotal))") {
                Button("断开全部连接", role: .destructive) { confirm = true }
                ForEach(filtered) { c in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(detail(c)).font(.subheadline)
                        HStack {
                            Text("↓ \(Format.bytes(c.download)) ↑ \(Format.bytes(c.upload))").font(.caption)
                            Spacer()
                            Button("断开", role: .destructive) {
                                model.perform { try await $0.close(id, connection: c.id) }
                            }.buttonStyle(.borderless)
                        }
                    }
                }
            }
        }.searchable(text: $search, prompt: "域名、IP、策略或规则")
        .confirmationDialog("包括未匹配的连接，确认全部断开？", isPresented: $confirm, titleVisibility: .visible) {
            Button("全部断开", role: .destructive) { model.perform { try await $0.close(id) } }
        }
    }
}

@MainActor
private struct RuleList: View {
    let rules: [Rule]
    @State private var search = ""
    private var matches: [Int] {
        rules.indices.filter { i in
            let r = rules[i]
            return search.isEmpty || [r.type, r.payload, r.proxy].joined(separator: " ").localizedCaseInsensitiveContains(search)
        }
    }
    var body: some View {
        List(matches, id: \.self) { index in
            let rule = rules[index]
            LabeledContent(rule.payload.isEmpty ? rule.type : rule.payload, value: rule.proxy)
                .font(.subheadline)
        }.searchable(text: $search, prompt: "规则类型、内容或目标")
    }
}

@MainActor
private struct ProviderList: View {
    @Environment(Dashboard.self) private var model
    let id: String
    @State private var kind = ProviderKind.proxies
    var body: some View {
        Picker("类型", selection: $kind) {
            Text("代理订阅").tag(ProviderKind.proxies)
            Text("规则订阅").tag(ProviderKind.rules)
        }.pickerStyle(.segmented).padding(.horizontal)
        Remote(fetch: { try await $0.providers(id, kind) }) { response in
            List(response.providers.keys.sorted(), id: \.self) { name in
                let item = response.providers[name]
                HStack {
                    VStack(alignment: .leading) {
                        Text(name).bold()
                        Text(item?.updatedAt ?? "暂无更新时间").font(.caption)
                    }
                    Spacer()
                    Button("更新") {
                        let target = kind
                        model.perform { try await $0.update(id, target, name) }
                    }
                }
            }
        }.id(kind)
    }
}

@MainActor
private struct ClashSettings: View {
    @Environment(Dashboard.self) private var model
    let id: String
    let status: Clash
    private func binding<T>(_ value: T, patch: @escaping (T) -> Patch) -> Binding<T> {
        Binding(get: { value }, set: { newValue in
            model.perform { try await $0.patch(id, patch(newValue)) }
        })
    }
    var body: some View {
        List {
            Section("Mihomo · " + status.version) {
                LabeledContent("内存", value: Format.bytes(status.memory_bytes))
                LabeledContent("连接数", value: String(status.connections_count))
                ModePicker(id: id, mode: status.mode)
                Toggle("允许局域网", isOn: binding(status.allow_lan) { Patch(allowLan: $0) })
                Toggle("IPv6", isOn: binding(status.ipv6) { Patch(ipv6: $0) })
                Toggle("TUN", isOn: binding(status.tun_enabled) { Patch(tun: Patch.Tunnel(enable: $0)) })
                Picker("日志等级", selection: binding(status.log_level) { Patch(logLevel: $0) }) {
                    ForEach(["silent", "error", "warning", "info", "debug"], id: \.self) { Text($0).tag($0) }
                }
            }
            Section("维护") {
                Button("重载配置") { model.perform { try await $0.maintain(id, .reload) } }
                Button("清空 FakeIP") { model.perform { try await $0.maintain(id, .fakeIP) } }
                Button("清空 DNS") { model.perform { try await $0.maintain(id, .dns) } }
            }
        }
    }
}
