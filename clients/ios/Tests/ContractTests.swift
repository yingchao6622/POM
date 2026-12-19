import Foundation
import XCTest
@testable import POMCore

final class ContractTests: XCTestCase {
    func testRouting() throws {
        let api = APIClient(Configuration(address: "https://example.org/root/", token: "secret"))
        let req = try api.request(["proxies", "港 /+?#"], query: ["url": "https://example.org/?q=a+b&b=2"])
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer secret")
        let url = try XCTUnwrap(req.url?.absoluteString)
        XCTAssertTrue(url.contains("/root/api/v1/proxies/%E6%B8%AF%20%2F%2B%3F%23"))
        XCTAssertTrue(url.contains("a%2Bb%26b%3D2"))
        let socket = try api.request(["ws", "stream"], socket: true)
        XCTAssertEqual(socket.url?.absoluteString, "wss://example.org/root/ws/stream")
        XCTAssertThrowsError(try api.request([".."]))
    }

    func testPatchKeys() throws {
        let bytes = try JSONEncoder().encode(Patch(logLevel: "warning", allowLan: false, tun: .init(enable: true)))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        XCTAssertEqual(json["allow-lan"] as? Bool, false)
        XCTAssertEqual(json["log-level"] as? String, "warning")
        XCTAssertEqual((json["tun"] as? [String: Bool])?["enable"], true)
        XCTAssertNil(json["mode"])
    }

    func testFailureAndNullableSeen() throws {
        let json = #"{"ok":false,"error":{"code":"NOT_FOUND","message":"missing"},"timestamp":"2026-12-19T12:00:00Z"}"#
        XCTAssertThrowsError(try APIClient.unpack(Data(json.utf8), 404) as Device) {
            XCTAssertEqual(($0 as? Failure)?.code, "NOT_FOUND")
        }
        let device = #"{"id":"x","name":"lab","type":"pve","online":false,"last_seen":null,"latency_ms":0,"error":"offline"}"#
        XCTAssertNil(try JSONDecoder().decode(Device.self, from: Data(device.utf8)).last_seen)
    }

    func testChannels() throws {
        func decode(_ name: String, _ payload: String) throws -> StreamUpdate? {
            try WSClient.decode(Data(#"{"channel":"\#(name)","device_id":"x","ts":"2026-12-19T12:00:00Z","payload":\#(payload)}"#.utf8))
        }
        guard case .traffic(let t) = try decode("traffic", #"{"rx_bps":99,"tx_bps":2}"#),
              case .logs(let l) = try decode("logs", #"{"type":"info","payload":"test"}"#),
              case .overview(let o) = try decode("overview", #"{"devices":[],"summary":{"alerts_count":0,"devices_online":0,"devices_total":0,"lxc_total":0,"nodes_total":0,"openclash_down_bps":0,"openclash_mode":"","openclash_up_bps":0,"truenas_healthy":true,"vm_total":0}}"#)
        else { return XCTFail("频道分发失败") }
        XCTAssertEqual(t.payload.rx_bps, 99)
        XCTAssertEqual(l.payload.payload, "test")
        XCTAssertEqual(o.payload.summary.devices_total, 0)
        XCTAssertNil(try decode("other", "{}"))
    }

    func testLongHistory() {
        let formatter = ISO8601DateFormatter()
        let points = (0..<2000).map { i in
            Point(ts: formatter.string(from: Date(timeIntervalSince1970: Double(i))),
                  avg: i == 55 ? 100 : 0, min: -1, max: 110)
        }
        let history = HistoryData(Series(device_id: "test", metric: "cpu_pct", range: "24h",
                                         resolution: "raw", unit: "%", points: points))
        XCTAssertEqual(history.readings.count, 2000)
        XCTAssertLessThan(history.plotted.count, 900)
        XCTAssertTrue(history.plotted.contains { $0.point.avg == 100 })
        XCTAssertEqual(history.avg, 0.05)
        XCTAssertEqual(history.low, -1)
        XCTAssertEqual(history.high, 110)
    }
}
