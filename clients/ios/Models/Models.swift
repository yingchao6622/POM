import Foundation

struct Device: Codable, Sendable, Identifiable {
    let id: String
    let name: String
    let type: Kind
    let online: Bool
    let last_seen: String?
    let latency_ms: Int64
    let error: String
}

struct Point: Codable, Sendable {
    let ts: String
    let avg: Double
    let min: Double
    let max: Double
}

struct Series: Codable, Sendable {
    let device_id: String
    let metric: String
    let range: String
    let resolution: String
    let unit: String
    let points: [Point]
}

struct AlertEvent: Codable, Sendable, Identifiable {
    let id: Int64
    let device_id: String
    let rule: String
    let level: String
    let message: String
    let timestamp: String
}

struct Cluster: Codable, Sendable {
    let nodes: [Node]
    let resources: [Resource]
    let storages: [Storage]
}

struct Node: Codable, Sendable {
    let name: String
    let status: String
    let cpu_pct: Double
    let mem_used: Int64
    let mem_total: Int64
    let disk_used: Int64
    let disk_total: Int64
    let uptime: Int64
    let load_avg: [Double]
}

struct Resource: Codable, Sendable {
    let vmid: Int64
    let name: String
    let type: String
    let node: String
    let status: String
    let cpu_pct: Double
    let mem_used: Int64
    let mem_total: Int64
    let net_in: Int64
    let net_out: Int64
    let disk_read: Int64
    let disk_write: Int64
    let uptime: Int64
}

struct NAS: Codable, Sendable {
    let hostname: String
    let version: String
    let uptime_sec: Int64
    let cpu_pct: Double
    let mem_used: Int64
    let mem_total: Int64
    let pools: [Pool]
    let disks: [Disk]
    let alerts: [NASAlert]
}

struct Pool: Codable, Sendable {
    let name: String
    let status: String
    let healthy: Bool
    let used_bytes: Int64
    let total_bytes: Int64
    let used_pct: Double
}

struct Disk: Codable, Sendable {
    let name: String
    let model: String
    let serial: String
    let size_bytes: Int64
    let temp_c: Double
    let smart_status: String
}

struct NASAlert: Codable, Sendable {
    let uuid: String
    let level: String
    let formatted: String
    let datetime: String
    let dismissed: Bool
}

struct Router: Codable, Sendable {
    let identity: String
    let board_name: String
    let version: String
    let uptime: String
    let cpu_load: Double
    let mem_used: Int64
    let mem_total: Int64
    let temp_c: Double
    let interfaces: [NetInterface]
    let dhcp_leases: [Lease]
}

struct NetInterface: Codable, Sendable {
    let name: String
    let type: String
    let running: Bool
    let disabled: Bool
    let rx_bps: Double
    let tx_bps: Double
    let rx_bytes: Int64
    let tx_bytes: Int64
    let link_downs: Int64
}

struct Wrt: Codable, Sendable {
    let hostname: String
    let model: String
    let release: String
    let uptime_sec: Int64
    let load: [Double]
    let mem_used: Int64
    let mem_total: Int64
    let temp_c: Double
    let interfaces: [NetInterface]
}

struct Clash: Codable, Sendable {
    let version: String
    let mode: String
    let allow_lan: Bool
    let log_level: String
    let ipv6: Bool
    let tun_enabled: Bool
    let memory_bytes: Int64
    let up_bps: Double
    let down_bps: Double
    let connections_count: Int
    let upload_total: Int64
    let download_total: Int64
}

enum Kind: String, Codable, CaseIterable, Sendable {
    case pve, truenas, mikrotik, openwrt, openclash
}

struct Storage: Codable, Sendable {
    let node, storage, status: String?
    let disk, maxdisk: Int64?
}

struct Lease: Codable, Sendable {
    let address, host, status, mac: String?
    enum CodingKeys: String, CodingKey {
        case address, status
        case host = "host-name"
        case mac = "mac-address"
    }
}

struct Overview: Codable, Sendable {
    let summary: Summary
    let devices: [Device]
}

struct Summary: Codable, Sendable {
    let devices_online, devices_total, nodes_total, vm_total, lxc_total, alerts_count: Int
    let openclash_up_bps, openclash_down_bps: Double
    let openclash_mode: String
    let truenas_healthy: Bool
}

enum Span: String, Codable, CaseIterable, Sendable {
    case hour = "1h", day = "24h", week = "7d", month = "30d", year = "1y"
}

enum Power: String, Codable, CaseIterable, Sendable {
    case start, stop, shutdown, reboot, suspend, resume
}

struct Traffic: Codable, Sendable {
    let up_bps, down_bps, rx_bps, tx_bps: Double?
}

struct LogEntry: Codable, Sendable {
    let type, payload: String
}

struct Event<T: Codable & Sendable>: Codable, Sendable {
    let channel, device_id, ts: String
    let payload: T
}

struct Proxies: Codable, Sendable {
    let proxies: [String: Proxy]
}

struct Proxy: Codable, Sendable {
    struct Sample: Codable, Sendable {
        let time: String?
        let delay: Int
    }
    let name, type, now: String?
    let all: [String]?
    let alive, udp: Bool?
    let history: [Sample]?
}

struct Connections: Codable, Sendable {
    let connections: [Connection]?
    let uploadTotal, downloadTotal: Int64
    let memory: Int64?
}

struct Connection: Codable, Identifiable, Sendable {
    struct Metadata: Codable, Sendable {
        let host, network, type, sourceIP, destinationIP, sourcePort, destinationPort, process: String?

        enum CodingKeys: String, CodingKey {
            case host, network, type, sourceIP, destinationIP, sourcePort, destinationPort, process
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func port(_ key: CodingKeys) throws -> String? {
                if let number = try? values.decode(Int.self, forKey: key) { return String(number) }
                return try values.decodeIfPresent(String.self, forKey: key)
            }
            host = try values.decodeIfPresent(String.self, forKey: .host)
            network = try values.decodeIfPresent(String.self, forKey: .network)
            type = try values.decodeIfPresent(String.self, forKey: .type)
            sourceIP = try values.decodeIfPresent(String.self, forKey: .sourceIP)
            destinationIP = try values.decodeIfPresent(String.self, forKey: .destinationIP)
            sourcePort = try port(.sourcePort)
            destinationPort = try port(.destinationPort)
            process = try values.decodeIfPresent(String.self, forKey: .process)
        }
    }
    let id: String
    let metadata: Metadata
    let upload, download: Int64
    let chains: [String]?
    let rule, rulePayload, start: String?
}

struct Rules: Codable, Sendable {
    let rules: [Rule]
}

struct Rule: Codable, Sendable {
    let type, payload, proxy: String
}

enum ProviderKind: String, CaseIterable, Sendable {
    case proxies, rules
}

struct Providers: Codable, Sendable {
    let providers: [String: Provider]
}

struct Provider: Codable, Sendable {
    let name, vehicleType, updatedAt: String?
    let ruleCount: Int?
    let proxies: [Proxy]?
}

struct Patch: Codable, Sendable {
    struct Tunnel: Codable, Sendable { let enable: Bool }
    var mode, logLevel: String?
    var allowLan, ipv6: Bool?
    var tun: Tunnel?
    enum CodingKeys: String, CodingKey {
        case mode, ipv6, tun
        case allowLan = "allow-lan"
        case logLevel = "log-level"
    }
}

enum Maintenance: String, CaseIterable, Sendable {
    case reload, fakeIP = "flush-fakeip", dns = "flush-dns"
}

struct Delay: Codable, Sendable { let delay_ms: Int }
struct Delays: Codable, Sendable { let delays: [String: Int] }

struct DeviceConfig: Decodable, Identifiable, Sendable {
    let id, name, url, username: String
    let type: Kind
    let enabled, insecure_skip_verify, has_password, has_token, has_api_key: Bool
}

struct DeviceTest: Decodable, Sendable {
    let online: Bool
    let latency_ms: Int64
    let error: String
}

struct DeviceDraft: Sendable {
    var id = "", name = "", url = "", username = ""
    var type = Kind.pve
    var enabled = true, insecure_skip_verify = false
    var password = "", token = "", api_key = ""

    init(_ saved: DeviceConfig? = nil) {
        guard let saved else { return }
        id = saved.id
        name = saved.name
        url = saved.url
        username = saved.username
        type = saved.type
        enabled = saved.enabled
        insecure_skip_verify = saved.insecure_skip_verify
    }

    func body() throws -> Data {
        struct Payload: Encodable {
            let id, name, url, username: String
            let type: Kind
            let enabled, insecure_skip_verify: Bool
            let password, token, api_key: String?
        }
        let basic = type == .mikrotik || type == .openwrt
        let bearer = type == .pve || type == .openclash
        return try JSONEncoder().encode(Payload(
            id: id, name: name, url: url, username: bearer ? "" : username,
            type: type, enabled: enabled, insecure_skip_verify: insecure_skip_verify,
            password: basic && !password.isEmpty ? password : nil,
            token: bearer && !token.isEmpty ? token : nil,
            api_key: type == .truenas && !api_key.isEmpty ? api_key : nil))
    }
}

struct ConnectionMeter {
    private var previous: [String: Double] = [:]
    private var timestamp: TimeInterval?
    private(set) var rates: [String: Double] = [:]

    mutating func sample(_ totals: [String: Double], at time: TimeInterval) {
        rates.removeAll(keepingCapacity: true)
        if let timestamp, time > timestamp {
            for (id, total) in totals {
                if let before = previous[id], total >= before {
                    rates[id] = (total - before) / (time - timestamp)
                }
            }
        }
        previous = totals
        timestamp = time
    }
}
