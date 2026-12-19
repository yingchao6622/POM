import Foundation

extension Connection {
    var destination: String {
        [metadata.host, metadata.destinationIP].compactMap { $0 }.first { !$0.isEmpty } ?? "—"
    }

    var source: String { metadata.sourceIP?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }

    var started: Date? {
        guard let start else { return nil }
        return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(start))
            ?? (try? Date.ISO8601FormatStyle().parse(start))
    }
}

struct ConnectionSample: Identifiable, Sendable {
    let connection: Connection
    let started: Date?
    let sampled: Date
    let down, up: Double?
    var closed: Date?
    var id: String { connection.id }
}

struct ConnectionHistory: Sendable {
    private(set) var active: [ConnectionSample] = []
    private(set) var closed: [ConnectionSample] = []
    private var download = ConnectionMeter()
    private var upload = ConnectionMeter()

    mutating func update(_ connections: [Connection], now: Date = Date(),
                         uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        var byID: [String: Connection] = [:]
        for c in connections { byID[c.id] = c }
        // 只在成功采样后判断消失，保留最后一次观测的流量。
        var ended = active.filter { byID[$0.id] == nil }
        for index in ended.indices { ended[index].closed = now }
        closed = Array((ended + closed.filter { byID[$0.id] == nil }).prefix(200))

        download.sample(byID.mapValues { Double($0.download) }, at: uptime)
        upload.sample(byID.mapValues { Double($0.upload) }, at: uptime)
        let previous = Dictionary(uniqueKeysWithValues: active.map { ($0.id, $0) })
        active = byID.values.map { c in
            let old = previous[c.id]
            return ConnectionSample(connection: c, started: old?.connection.start == c.start ? old?.started : c.started,
                                    sampled: now, down: download.rates[c.id], up: upload.rates[c.id])
        }
    }
}

struct ConnectionFilter: Sendable {
    enum Order: String, CaseIterable, Sendable {
        case down = "下载速率", up = "上传速率", download = "总下载", upload = "总上传", newest = "最新", domain = "域名"
    }

    var source = ""
    var network = ""
    var chain = ""
    var search = ""
    var order = Order.down

    static func sources(_ rows: [ConnectionSample]) -> [String: Int] {
        rows.reduce(into: [:]) { result, row in
            let ip = row.connection.source
            if !ip.isEmpty { result[ip, default: 0] += 1 }
        }
    }

    func apply(_ rows: [ConnectionSample]) -> [ConnectionSample] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return rows.filter { row in
            let c = row.connection
            let m = c.metadata
            guard source.isEmpty || c.source == source,
                  network.isEmpty || m.network?.uppercased() == network,
                  chain.isEmpty || c.chains?.contains(chain) == true else { return false }
            if query.isEmpty { return true }
            let fields = [m.host, m.destinationIP, m.sourceIP, m.sourcePort, m.destinationPort,
                          m.network, m.type, c.rule, c.rulePayload, c.chains?.joined(separator: " → "), m.process]
            return fields.contains { $0?.localizedCaseInsensitiveContains(query) == true }
        }.sorted { a, b in
            func descending<T: Comparable>(_ x: T, _ y: T) -> Bool { x == y ? a.id < b.id : x > y }
            switch order {
            case .down: return descending(a.down ?? -1, b.down ?? -1)
            case .up: return descending(a.up ?? -1, b.up ?? -1)
            case .download: return descending(a.connection.download, b.connection.download)
            case .upload: return descending(a.connection.upload, b.connection.upload)
            case .newest: return descending(a.closed ?? a.started ?? .distantPast, b.closed ?? b.started ?? .distantPast)
            case .domain:
                let result = a.connection.destination.localizedStandardCompare(b.connection.destination)
                return result == .orderedSame ? a.id < b.id : result == .orderedAscending
            }
        }
    }
}
