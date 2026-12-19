import Foundation

struct SharedSnapshot: Codable {
    let online, total, alerts: Int
    let up, down: Double
    var timestamp = Date()

    private static var defaults: UserDefaults? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "POMAppGroup") as? String,
              !group.isEmpty else { return nil }
        return UserDefaults(suiteName: group)
    }

    static func load() -> SharedSnapshot? {
        guard let data = defaults?.data(forKey: "overview") else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    static func clear() { defaults?.removeObject(forKey: "overview") }

    func publish() -> Bool {
        guard let store = Self.defaults else { return false }
        if let old = Self.load(), old.online == online, old.alerts == alerts, old.total == total,
           timestamp.timeIntervalSince(old.timestamp) < 300 { return false }
        guard let data = try? JSONEncoder().encode(self) else { return false }
        store.set(data, forKey: "overview")
        return true
    }
}
