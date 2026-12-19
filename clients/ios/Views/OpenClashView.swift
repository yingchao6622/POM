import SwiftUI

@MainActor
struct OpenClashView: View {
    var body: some View {
        DeviceScreen(kind: .openclash) { device in
            ClashPanel(id: device.id)
        }.navigationTitle("OpenClash").navigationBarTitleDisplayMode(.inline)
    }
}

@MainActor
private struct ClashPanel: View {
    @Environment(Dashboard.self) private var model
    let id: String
    @State private var page = "策略"
    @State private var snapshot: Connections?
    private let pages = ["策略", "连接", "规则", "订阅", "配置", "日志"]
    var body: some View {
        VStack {
            Remote(fetch: { try await $0.clash(id) }) { status in
                let speed = model.traffic[id]
                let count = snapshot?.connections?.count ?? status.connections_count
                let memory = snapshot?.memory ?? status.memory_bytes
                VStack(spacing: 10) {
                    ModePicker(id: id, mode: status.mode)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 134))], spacing: 6) {
                        Label(Format.rate(speed?.down_bps ?? status.down_bps), systemImage: "arrow.down").chip(Theme.download)
                        Label(Format.rate(speed?.up_bps ?? status.up_bps), systemImage: "arrow.up").chip(Theme.upload)
                        Label("\(count) 连接", systemImage: "link").chip(Theme.info)
                        Label(Format.bytes(memory), systemImage: "memorychip").chip(.secondary)
                    }
                }.padding(.horizontal)
            }
            Picker("面板", selection: $page) {
                ForEach(pages, id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented).padding(.horizontal)
            switch page {
            case "策略":
                Remote(fetch: { try await $0.proxies(id) }) { response in
                    ProxyGrid(id: id, proxies: response.proxies)
                }
            case "连接":
                ActiveConnections(id: id, data: $snapshot)
                    .onDisappear { snapshot = nil }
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
        ScrollView {
            VStack(spacing: 12) {
                if let proxy {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("策略组", selection: Binding(get: { group }, set: { selected = $0 })) {
                            ForEach(groups, id: \.self) { Text($0).tag($0) }
                        }
                        HStack {
                            Text(proxy.now ?? "未选择").font(.headline)
                            Spacer()
                            Text(proxy.type ?? "策略组").chip(Theme.info)
                        }
                        Divider()
                        HStack {
                            Button("整组测速", systemImage: "speedometer") { measure(group) }
                                .disabled(model.busy)
                            Spacer()
                            if measuring == group { ProgressView() }
                            else if let feedback = results[group] {
                                Text(feedback).font(Theme.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.panel()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 12)], spacing: 12) {
                    ForEach(proxy?.all ?? proxies.keys.sorted(), id: \.self) { name in
                        tile(name, active: proxy?.now == name)
                    }
                }.buttonStyle(.plain)
            }.padding()
        }.background(Theme.canvas)
    }

    @State private var measuring: String?
    @State private var results: [String: String] = [:]

    private func measure(_ target: String) {
        model.perform { api in
            measuring = target
            defer { measuring = nil }
            do {
                let values = try await api.delays(id, target).delays
                delays.merge(values) { _, new in new }
                let valid = values.values.filter { $0 > 0 }.count
                results[target] = "\(valid) / \(values.count) 可用"
            } catch {
                results[target] = "测速失败"
                throw error
            }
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
                let color = ms.map { value in
                    value <= 0 ? Color.secondary : value < 100 ? Theme.good : value < 300 ? Theme.warning : Theme.danger
                } ?? Theme.info
                Label(label, systemImage: "speedometer").chip(color)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            }
        }.panel(accent: active ? Theme.download : nil)
        .overlay(alignment: .topTrailing) {
            if active {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.download)
                    .background(Theme.surface, in: Circle()).offset(x: 4, y: -4).allowsHitTesting(false)
            }
        }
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
    @Binding var data: Connections?
    @State private var meter = ConnectionMeter()
    @State private var byRate = false
    @State private var problem = ""
    @State private var loading = false
    @State private var lastFetch = Date.distantPast
    @State private var trigger = 0

    private func load() async {
        loading = true
        lastFetch = Date()
        defer { loading = false }
        do {
            let snapshot = try await model.api.connections(id)
            try Task.checkCancellation()
            let totals = (snapshot.connections ?? []).reduce(into: [String: Double]()) { $0[$1.id] = $1.total }
            meter.sample(totals, at: ProcessInfo.processInfo.systemUptime)
            data = snapshot
            problem = ""
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    @State private var search = ""
    @State private var confirm = false
    private func detail(_ c: Connection) -> String {
        [c.metadata.host, c.metadata.destinationIP, c.metadata.sourceIP, c.metadata.network, c.rule,
         c.chains?.joined(separator: " → ")].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
    private var filtered: [Connection] {
        (data?.connections ?? []).filter { search.isEmpty || detail($0).localizedCaseInsensitiveContains(search) }
            .sorted { a, b in
                let left = byRate ? meter.rates[a.id] ?? -1 : a.total
                let right = byRate ? meter.rates[b.id] ?? -1 : b.total
                return left == right ? a.id < b.id : left > right
            }
    }
    var body: some View {
        List {
            Picker("降序排列", selection: $byRate) {
                Text("总流量 ↓").tag(false)
                Text("速率 ↓").tag(true)
            }.pickerStyle(.segmented)
            if !problem.isEmpty { Text(problem).foregroundStyle(Theme.danger) }
            if loading && data == nil { ProgressView() }
            let rows = filtered
            Section("匹配 \(rows.count) 条 · ↓ \(Format.bytes(data?.downloadTotal ?? 0)) ↑ \(Format.bytes(data?.uploadTotal ?? 0))") {
                Button("断开全部连接", role: .destructive) { confirm = true }
                ForEach(rows) { c in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(detail(c)).font(.subheadline)
                        if byRate {
                            Text(meter.rates[c.id].map(Format.rate) ?? "等待采样").chip(Theme.info)
                        }
                        HStack {
                            Text("↓ " + Format.bytes(c.download)).foregroundStyle(Theme.download)
                            Text("↑ " + Format.bytes(c.upload)).foregroundStyle(Theme.upload)
                            Spacer()
                            Button("断开", role: .destructive) {
                                model.perform { try await $0.close(id, connection: c.id) }
                            }.buttonStyle(.borderless)
                        }.font(Theme.caption)
                    }
                }
            }
        }.searchable(text: $search, prompt: "域名、IP、策略或规则")
        .task(id: [model.revision, trigger]) { await load() }
        .onChange(of: model.samples.last?.time) {
            if !loading && Date().timeIntervalSince(lastFetch) >= 2 { trigger += 1 }
        }
        .refreshable { if !loading { await load() } }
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
