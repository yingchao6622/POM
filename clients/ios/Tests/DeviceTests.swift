import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import POMCore

private final class DeviceProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let config = #"{"id":"a+b","type":"truenas","name":"NAS","username":"pom","url":"https://nas","enabled":false,"insecure_skip_verify":true,"has_password":false,"has_token":false,"has_api_key":true}"#
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test")
        let result: String
        let url = request.url!
        let route = request.httpMethod! + " " + url.absoluteString
        switch route {
        case "GET https://pom/api/v1/devices/config":
            result = "[\(config)]"
        case "POST https://pom/api/v1/devices", "PUT https://pom/api/v1/devices/a%2Bb":
            var expected = try! JSONSerialization.jsonObject(with: Data(config.utf8)) as! [String: Any]
            expected = expected.filter { !$0.key.hasPrefix("has_") }
            if request.httpMethod == "POST" { expected["api_key"] = "key" }
            var bytes = request.httpBody ?? Data()
            if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var buffer = [UInt8](repeating: 0, count: 1024)
                while true {
                    let n = stream.read(&buffer, maxLength: 1024)
                    if n <= 0 { break }
                    bytes.append(contentsOf: buffer.prefix(n))
                }
            }
            XCTAssertEqual(try JSONSerialization.jsonObject(with: bytes) as? NSDictionary, expected as NSDictionary)
            result = config
        case "POST https://pom/api/v1/devices/a%2Bb/test":
            result = #"{"online":false,"latency_ms":18,"error":"offline"}"#
        case "DELETE https://pom/api/v1/devices/a%2Bb":
            result = "{}"
        default:
            XCTFail(route)
            result = "{}"
        }
        if result != config {
            XCTAssertNil(request.httpBody)
            XCTAssertNil(request.httpBodyStream)
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"ok":true,"timestamp":"now","data":\#(result)}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

final class DeviceTests: XCTestCase {
    func testConnectionRates() {
        var meter = ConnectionMeter()
        meter.sample(["a": 100, "b": 80], at: 1)
        XCTAssertTrue(meter.rates.isEmpty)
        meter.sample(["a": 400, "b": 10, "c": 50], at: 3)
        XCTAssertEqual(meter.rates, ["a": 150])
        meter.sample([:], at: 4)
        XCTAssertTrue(meter.rates.isEmpty)
    }

    func testLifecycle() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [DeviceProtocol.self]
        let api = APIClient(.init(address: "https://pom", token: "test"), session: URLSession(configuration: config))
        let list = try await api.deviceConfigs()
        let saved = try XCTUnwrap(list.first)
        XCTAssertTrue(saved.has_api_key && saved.insecure_skip_verify)
        XCTAssertFalse(saved.enabled || saved.has_token || saved.has_password)
        var draft = DeviceDraft(saved)
        draft.api_key = "key"
        let created = try await api.createDevice(draft)
        let updated = try await api.updateDevice(DeviceDraft(created))
        let test = try await api.testDevice(updated.id)
        XCTAssertFalse(test.online)
        XCTAssertEqual(test.latency_ms, 18)
        XCTAssertEqual(test.error, "offline")
        try await api.deleteDevice(updated.id)
    }

    func testSecretSelection() throws {
        for kind in Kind.allCases {
            var draft = DeviceDraft()
            draft.type = kind
            let keys = ["password", "token", "api_key"]
            let empty = try JSONSerialization.jsonObject(with: draft.body()) as! [String: Any]
            XCTAssertTrue(keys.allSatisfy { empty[$0] == nil })
            draft.password = "p"
            draft.token = "t"
            draft.api_key = "k"
            let json = try JSONSerialization.jsonObject(with: draft.body()) as! [String: Any]
            let key = kind == .truenas ? "api_key" : [.pve, .openclash].contains(kind) ? "token" : "password"
            XCTAssertEqual(keys.filter { json[$0] != nil }, [key])
        }
    }
}
