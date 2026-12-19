import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum StreamUpdate: Sendable {
    case overview(Event<Overview>)
    case traffic(Event<Traffic>)
    case logs(Event<LogEntry>)
    case disconnected(String)
}

struct WSClient: Sendable {
    let api: APIClient

    static func decode(_ bytes: Data) throws -> StreamUpdate? {
        struct Header: Decodable { let channel: String }
        let decoder = JSONDecoder()
        switch try decoder.decode(Header.self, from: bytes).channel {
        case "overview": return .overview(try decoder.decode(Event<Overview>.self, from: bytes))
        case "traffic": return .traffic(try decoder.decode(Event<Traffic>.self, from: bytes))
        case "logs": return .logs(try decoder.decode(Event<LogEntry>.self, from: bytes))
        default: return nil
        }
    }

    func run(device: String? = nil, receive: @MainActor @Sendable (StreamUpdate) -> Void) async {
        var query = ["channels": "overview,traffic,logs"]
        query["device_id"] = device
        var delay = 1
        while !Task.isCancelled {
            do {
                let req = try api.request(["ws", "stream"], query: query, socket: true)
                let socket = URLSession.shared.webSocketTask(with: req)
                defer { socket.cancel(with: .goingAway, reason: nil) }
                socket.resume()
                try await withTaskCancellationHandler {
                    while !Task.isCancelled {
                        let bytes: Data
                        switch try await socket.receive() {
                        case .data(let data): bytes = data
                        case .string(let string): bytes = Data(string.utf8)
                        @unknown default: continue
                        }
                        guard let event = try? Self.decode(bytes) else { continue }
                        try Task.checkCancellation()
                        delay = 1
                        await receive(event)
                    }
                } onCancel: {
                    socket.cancel(with: .goingAway, reason: nil)
                }
            } catch {
                guard !Task.isCancelled else { return }
                await receive(.disconnected(error.localizedDescription))
                try? await Task.sleep(for: .seconds(delay))
                delay = min(30, delay * 2)
            }
        }
    }
}
