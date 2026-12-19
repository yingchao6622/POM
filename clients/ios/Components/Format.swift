import SwiftUI

enum Format {
    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .binary)
    }
    static func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }
    static func rate(_ value: Double) -> String {
        var speed = value
        var index = 0
        while speed >= 1024 && index < 4 { speed /= 1024; index += 1 }
        return number(speed) + [" B/s", " KiB/s", " MiB/s", " GiB/s", " TiB/s"][index]
    }
    static func latency(_ ms: Int) -> Color { ms <= 0 || ms >= 300 ? .red : ms < 100 ? .green : .orange }
    static func duration(_ seconds: Int64) -> String { "\(seconds / 86400) 天 \(seconds / 3600 % 24) 小时" }
}

