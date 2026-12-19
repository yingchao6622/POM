import SwiftUI

@MainActor
struct ActiveConnections: View {
    @Environment(Dashboard.self) private var model
    let id: String
    @Binding var data: Connections?
    @Binding var history: ConnectionHistory
    @State private var filter = ConnectionFilter()
    @State private var showClosed = false
    @State private var paused = false
    @State private var selected: ConnectionSample?
    private enum CloseScope {
        case filtered([String])
        case all

        var prompt: String {
            switch self {
            case .filtered(let ids): return "断开选中的 \(ids.count) 条连接？"
            case .all: return "断开全部连接？包括未匹配及新建连接。"
            }
        }
    }

    @State private var scope = CloseScope.filtered([])
    @State private var confirm = false
    @State private var problem = ""
    @State private var requestID: UUID?
    private var loading: Bool { requestID != nil }
    @State private var lastFetch = Date.distantPast
    @State private var trigger = 0

    private func load() async {
        guard !paused else { return }
        let request = UUID()
        requestID = request
        lastFetch = Date()
        defer { if requestID == request { requestID = nil } }
        do {
            let snapshot = try await model.api.connections(id)
            try Task.checkCancellation()
            guard requestID == request, !paused else { return }
            history.update(snapshot.connections ?? [])
            data = snapshot
            problem = ""
        } catch {
            if requestID == request && !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    var body: some View {
        let pool = showClosed ? history.closed : history.active
        let rows = filter.apply(pool)
        VStack(spacing: 0) {
            HStack {
                Picker("状态", selection: $showClosed) {
                    Text("活跃 \(history.active.count)").tag(false)
                    Text("已关闭 \(history.closed.count)").tag(true)
                }.pickerStyle(.segmented)
                Button(paused ? "恢复" : "暂停", systemImage: paused ? "play.fill" : "pause.fill") {
                    requestID = nil
                    paused.toggle()
                    trigger += 1
                }.fixedSize()
            }.padding(.horizontal).padding(.bottom, 6)
            List {
                controls(pool)
                if !problem.isEmpty { Text(problem).foregroundStyle(Theme.danger) }
                if loading && data == nil { ProgressView() }
                if !showClosed { actions(rows) }
                Section {
                    if rows.isEmpty && !loading {
                        Text(showClosed && pool.isEmpty ? "尚未观察到连接关闭" : "没有匹配的连接")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(rows) { row in
                        VStack(alignment: .leading, spacing: 8) {
                            Button { selected = row } label: {
                                ConnectionInfo(row: row).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if !showClosed {
                                Button("断开", role: .destructive) {
                                    model.perform { try await $0.close(id, connection: row.id) }
                                }.buttonStyle(.borderless).disabled(model.busy)
                            }
                        }
                    }
                } header: {
                    Text("匹配 \(rows.count) 条 · ↓ \(Format.bytes(data?.downloadTotal ?? 0)) ↑ \(Format.bytes(data?.uploadTotal ?? 0))")
                }
            }
            .searchable(text: $filter.search, prompt: "域名、IP、端口、规则、链路或进程")
            .refreshable { if !loading { await load() } }
        }
        .task(id: [model.revision, trigger]) { await load() }
        .onChange(of: model.samples.last?.time) {
            if !paused && !loading && Date().timeIntervalSince(lastFetch) >= 2 { trigger += 1 }
        }
        .sheet(item: $selected) { row in ConnectionDetails(row: row) }
    }

    private func controls(_ pool: [ConnectionSample]) -> some View {
        let counts = ConnectionFilter.sources(pool)
        let sources = Set(counts.keys).union([filter.source]).subtracting([""]).sorted()
        let chains = Set(pool.flatMap { $0.connection.chains ?? [] }).union([filter.chain]).subtracting([""]).sorted()
        return Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    sourceChip("", count: pool.count)
                    ForEach(sources, id: \.self) { ip in sourceChip(ip, count: counts[ip] ?? 0) }
                }
            }
            Picker("协议", selection: $filter.network) {
                Text("全部").tag("")
                Text("TCP").tag("TCP")
                Text("UDP").tag("UDP")
            }.pickerStyle(.segmented)
            Picker("代理 / 策略", selection: $filter.chain) {
                Text("全部").tag("")
                ForEach(chains, id: \.self) { name in Text(name).tag(name) }
            }
            Picker("排序", selection: $filter.order) {
                ForEach(ConnectionFilter.Order.allCases, id: \.self) { order in Text(order.rawValue).tag(order) }
            }
        }
    }

    private func sourceChip(_ ip: String, count: Int) -> some View {
        Button { filter.source = ip } label: {
            Text("\(ip.isEmpty ? "全部" : ip) · \(count)").chip(filter.source == ip ? Theme.info : .secondary)
        }.buttonStyle(.plain).accessibilityAddTraits(filter.source == ip ? .isSelected : [])
    }

    private func actions(_ rows: [ConnectionSample]) -> some View {
        HStack {
            Button("断开筛选结果 (\(rows.count))", role: .destructive) {
                scope = .filtered(rows.map(\.id))
                confirm = true
            }.disabled(rows.isEmpty)
            Spacer()
            Button("全部断开", role: .destructive) {
                scope = .all
                confirm = true
            }.disabled(history.active.isEmpty)
        }
        .font(.subheadline).buttonStyle(.borderless).disabled(model.busy)
        .confirmationDialog(scope.prompt, isPresented: $confirm, titleVisibility: .visible) {
            Button("确认断开", role: .destructive) {
                let confirmed = scope
                model.perform { api in
                    guard case .filtered(let ids) = confirmed else {
                        try await api.close(id)
                        return
                    }
                    var failures = 0
                    for target in ids {
                        try Task.checkCancellation()
                        do { try await api.close(id, connection: target) }
                        catch { failures += 1 }
                    }
                    if failures > 0 {
                        throw Failure(code: "断开连接", message: "\(failures) 条操作失败，连接可能已关闭")
                    }
                }
            }
        }
    }
}

private struct ConnectionInfo: View {
    let row: ConnectionSample
    var expanded = false

    private func endpoint(_ ip: String?, _ port: String?) -> String {
        let address = ip.flatMap { $0.isEmpty ? nil : $0 } ?? "—"
        return (address.contains(":") ? "[\(address)]" : address) + ":" + (port ?? "—")
    }

    private var duration: String {
        guard let start = row.started else { return "时长未知" }
        let seconds = max(0, Int((row.closed ?? row.sampled).timeIntervalSince(start)))
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    private func traffic(_ arrow: String, _ rate: Double?, _ total: Int64, _ color: Color) -> some View {
        Text("\(arrow) \(rate.map(Format.rate) ?? "—") · \(Format.bytes(total))").foregroundStyle(color)
    }

    var body: some View {
        let c = row.connection
        let m = c.metadata
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(c.destination).font(.headline).lineLimit(expanded ? nil : 2)
                Spacer()
                if !expanded { Image(systemName: "chevron.right").foregroundStyle(.secondary) }
            }
            Text("\(endpoint(m.sourceIP, m.sourcePort)) → \(endpoint(m.destinationIP, m.destinationPort))")
                .font(.caption.monospaced()).foregroundStyle(.secondary)
            HStack {
                if let network = m.network { Text(network.uppercased()).chip(Theme.info) }
                if let type = m.type { Text(type).chip(.secondary) }
                Spacer()
                Text(duration).monospacedDigit()
            }
            Label((c.rule ?? "—") + (c.rulePayload.flatMap { $0.isEmpty ? nil : " (\($0))" } ?? ""), systemImage: "list.bullet")
            Label(c.chains?.joined(separator: " → ") ?? "—", systemImage: "point.3.connected.trianglepath.dotted")
            if let process = m.process, !process.isEmpty { Label(process, systemImage: "app") }
            if row.closed != nil { Text("最后采样速率与累计流量").foregroundStyle(.secondary) }
            traffic("↓", row.down, c.download, Theme.download)
            traffic("↑", row.up, c.upload, Theme.upload)
        }.font(.caption).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ConnectionDetails: View {
    @Environment(\.dismiss) private var dismiss
    let row: ConnectionSample

    var body: some View {
        NavigationStack {
            List {
                ConnectionInfo(row: row, expanded: true)
                LabeledContent("连接 ID", value: row.id)
                LabeledContent("开始", value: row.connection.start ?? "—")
                LabeledContent("最后采样", value: row.sampled.formatted(date: .numeric, time: .standard))
                if let closed = row.closed {
                    LabeledContent("发现关闭", value: closed.formatted(date: .numeric, time: .standard))
                }
            }.textSelection(.enabled)
            .navigationTitle("连接详情").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("完成") { dismiss() } }
        }
    }
}
