import Foundation
import XCTest
@testable import POMCore

final class ConnectionTests: XCTestCase {
    private func connection(_ id: String, ip: String = "10.0.0.1", network: String = "tcp",
                            chain: String = "Tokyo", download: Int = 10, upload: Int = 20,
                            start: String = "2026-01-01T00:00:00.123456789Z") throws -> Connection {
        let json = """
        {"id":"\(id)","start":"\(start)","download":\(download),"upload":\(upload),
         "rule":"DomainSuffix","rulePayload":"example.org","chains":["\(chain)","Auto"],
         "metadata":{"sourceIP":"\(ip)","network":"\(network)","sourcePort":54321,
         "destinationPort":"443","destinationIP":"203.0.113.7","host":"\(id).test","process":"Safari"}}
        """
        return try JSONDecoder().decode(Connection.self, from: Data(json.utf8))
    }

    func testSourcesAndFilters() throws {
        var history = ConnectionHistory()
        history.update(try [connection("web"), connection("dns", network: "udp"),
                            connection("other", ip: "::1"), connection("empty", ip: ""),
                            connection("direct", chain: "DIRECT")])
        XCTAssertEqual(ConnectionFilter.sources(history.active), ["10.0.0.1": 3, "::1": 1])
        var filter = ConnectionFilter(source: "10.0.0.1", network: "TCP", chain: "Tokyo")
        for term in ["WEB.test", "203.0.113", "10.0.0", "54321", "443", "suffix", "example.org", "auto", "safari"] {
            filter.search = term
            XCTAssertEqual(filter.apply(history.active).map(\.id), ["web"], term)
        }
        filter.search = "other.test"
        XCTAssertTrue(filter.apply(history.active).isEmpty)
        filter = ConnectionFilter(network: "UDP", chain: "Auto")
        XCTAssertEqual(filter.apply(history.active).map(\.id), ["dns"])
    }

    func testRatesAndSort() throws {
        var history = ConnectionHistory()
        history.update(try [connection("a", download: 200), connection("b", upload: 200)], uptime: 1)
        history.update(try [connection("a", download: 202, upload: 60),
                            connection("b", download: 70, upload: 202, start: "2026-01-01T10:00:01+09:00")], uptime: 3)
        XCTAssertTrue(history.active.allSatisfy { $0.started != nil })
        XCTAssertEqual(history.active.first { $0.id == "a" }?.up, 20)
        XCTAssertEqual(history.active.first { $0.id == "b" }?.down, 30)
        let first: [ConnectionFilter.Order: String] = [.down: "b", .up: "a", .download: "a",
                                                      .upload: "b", .domain: "a", .newest: "b"]
        for order in ConnectionFilter.Order.allCases {
            XCTAssertEqual(ConnectionFilter(order: order).apply(history.active).first?.id, first[order])
        }
    }

    func testClosedHistory() throws {
        var history = ConnectionHistory()
        let now = Date()
        history.update(try [connection("a"), connection("b")])
        history.update(try [connection("b")], now: now)
        history.update(try [connection("b")])
        XCTAssertEqual(history.closed.map(\.id), ["a"])
        XCTAssertEqual(history.closed.first?.closed, now)
        history.update(try [connection("a")])
        XCTAssertEqual(history.closed.map(\.id), ["b"])
        for i in 0...201 { history.update([try connection(String(i))]) }
        history.update([])
        XCTAssertEqual(history.closed.map(\.id), (2...201).reversed().map(String.init))
        XCTAssertTrue(history.active.isEmpty)
    }
}
