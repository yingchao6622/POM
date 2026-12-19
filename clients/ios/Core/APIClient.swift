import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct Configuration: Codable, Equatable, Sendable {
    var address = "http://127.0.0.1:8080"
    var token = ""
}

struct Failure: Codable, LocalizedError, Sendable {
    let code, message: String
    var errorDescription: String? { "\(code) · \(message)" }
}

struct Envelope<T: Decodable>: Decodable {
    let ok: Bool
    let data: T?
    let error: Failure?
    let timestamp: String
}

// 控制接口可能返回空对象、UPID 字符串或上游响应。
private struct Ack: Decodable {
    init() {}
    init(from decoder: Decoder) {}
}

struct APIClient: Sendable {
    let config: Configuration
    private let session: URLSession

    init(_ config: Configuration, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    func request(_ path: [String], query: [String: String] = [:], socket: Bool = false) throws -> URLRequest {
        guard var url = URLComponents(string: config.address),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              url.host?.isEmpty == false, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil,
              config.token.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw Failure(code: "配置错误", message: "请检查 HTTP(S) 地址和令牌")
        }
        if socket { url.scheme = scheme == "https" ? "wss" : "ws" }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let segments = try path.map { value -> String in
            guard !["", ".", ".."].contains(value),
                  let part = value.addingPercentEncoding(withAllowedCharacters: allowed) else {
                throw URLError(.badURL)
            }
            return part
        }
        while url.percentEncodedPath.hasSuffix("/") { url.percentEncodedPath.removeLast() }
        url.percentEncodedPath += (socket ? "/" : "/api/v1/") + segments.joined(separator: "/")
        if !query.isEmpty {
            url.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let endpoint = url.url else { throw URLError(.badURL) }
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 40)
        if !config.token.isEmpty {
            request.setValue("Bearer " + config.token, forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private func call<T: Decodable>(_ path: [String], _ method: String = "GET",
                                    _ body: Data? = nil, query: [String: String] = [:]) async throws -> T {
        var req = try request(path, query: query)
        req.httpMethod = method
        req.httpBody = body
        if body != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return try Self.unpack(data, http.statusCode)
    }

    static func unpack<T: Decodable>(_ data: Data, _ status: Int) throws -> T {
        let envelope: Envelope<T>
        do {
            envelope = try JSONDecoder().decode(Envelope<T>.self, from: data)
        } catch {
            throw Failure(code: "HTTP \(status)", message: "响应格式异常 · \(error)")
        }
        if let problem = envelope.error { throw problem }
        guard (200..<300).contains(status), envelope.ok else {
            throw Failure(code: "HTTP \(status)", message: "请求失败")
        }
        if let value = envelope.data { return value }
        if let empty = Ack() as? T { return empty }
        throw URLError(.cannotParseResponse)
    }

    private func send(_ path: [String], _ method: String = "POST", _ body: Data? = nil) async throws {
        let _: Ack = try await call(path, method, body)
    }

    func overview() async throws -> Overview { try await call(["overview"]) }
    func devices() async throws -> [Device] { try await call(["devices"]) }
    func series(_ id: String, _ metric: String, _ span: Span) async throws -> Series {
        try await call(["metrics", "series"], query: ["device_id": id, "metric": metric, "range": span.rawValue])
    }
    func alerts(_ limit: Int = 50) async throws -> [AlertEvent] {
        try await call(["alerts"], query: ["limit": String(limit)])
    }
    func testAlert() async throws { try await send(["alerts", "test"]) }
    func cluster(_ id: String) async throws -> Cluster { try await call(["pve", id, "cluster"]) }
    func power(_ id: String, _ vm: Resource, _ action: Power) async throws {
        try await send(["pve", id, "nodes", vm.node, vm.type, String(vm.vmid), "action"],
                       "POST", JSONEncoder().encode(["action": action.rawValue]))
    }
    func nas(_ id: String) async throws -> NAS { try await call(["truenas", id, "status"]) }
    func dismiss(_ id: String, _ uuid: String) async throws {
        try await send(["truenas", id, "alerts", uuid, "dismiss"])
    }
    func router(_ id: String) async throws -> Router { try await call(["mikrotik", id, "status"]) }
    func toggle(_ id: String, _ name: String, disabled: Bool) async throws {
        try await send(["mikrotik", id, "interfaces", name, "toggle"], "POST", JSONEncoder().encode(["disabled": disabled]))
    }
    func wrt(_ id: String) async throws -> Wrt { try await call(["openwrt", id, "status"]) }
    func clash(_ id: String) async throws -> Clash { try await call(["openclash", id, "status"]) }
    func proxies(_ id: String) async throws -> Proxies { try await call(["openclash", id, "proxies"]) }
    func select(_ id: String, _ group: String, _ name: String) async throws {
        try await send(["openclash", id, "proxies", group], "PUT", JSONEncoder().encode(["name": name]))
    }
    func delay(_ id: String, _ name: String, url: String = "https://www.gstatic.com/generate_204",
               timeout: Int = 5000) async throws -> Delay {
        try await call(["openclash", id, "proxies", name, "delay"], "POST", query: ["url": url, "timeout": String(timeout)])
    }
    func delays(_ id: String, _ group: String, url: String = "https://www.gstatic.com/generate_204",
                timeout: Int = 5000) async throws -> Delays {
        try await call(["openclash", id, "groups", group, "delay"], "POST", query: ["url": url, "timeout": String(timeout)])
    }
    func connections(_ id: String) async throws -> Connections { try await call(["openclash", id, "connections"]) }
    func close(_ id: String, connection: String? = nil) async throws {
        try await send(["openclash", id, "connections"] + (connection.map { [$0] } ?? []), "DELETE")
    }
    func rules(_ id: String) async throws -> Rules { try await call(["openclash", id, "rules"]) }
    func providers(_ id: String, _ kind: ProviderKind) async throws -> Providers {
        try await call(["openclash", id, "providers", kind.rawValue])
    }
    func update(_ id: String, _ kind: ProviderKind, _ name: String) async throws {
        try await send(["openclash", id, "providers", kind.rawValue, name], "PUT")
    }
    func patch(_ id: String, _ patch: Patch) async throws {
        try await send(["openclash", id, "config"], "PATCH", JSONEncoder().encode(patch))
    }
    func maintain(_ id: String, _ action: Maintenance) async throws {
        try await send(["openclash", id, action.rawValue])
    }
}

extension APIClient {
    func deviceConfigs() async throws -> [DeviceConfig] {
        try await call(["devices", "config"])
    }

    func createDevice(_ draft: DeviceDraft) async throws -> DeviceConfig {
        try await call(["devices"], "POST", draft.body())
    }

    func updateDevice(_ draft: DeviceDraft) async throws -> DeviceConfig {
        try await call(["devices", draft.id], "PUT", draft.body())
    }

    func deleteDevice(_ id: String) async throws {
        try await send(["devices", id], "DELETE")
    }

    func testDevice(_ id: String) async throws -> DeviceTest {
        try await call(["devices", id, "test"], "POST")
    }
}
