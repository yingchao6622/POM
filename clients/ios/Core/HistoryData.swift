import Foundation

struct Reading: Identifiable, Sendable {
    let id: Date
    let point: Point
}

struct HistoryData: Sendable {
    let series: Series
    let readings: [Reading]
    let plotted: [Reading]
    let avg, low, high: Double

    init(_ series: Series) {
        self.series = series
        let iso = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let rows: [Reading] = series.points.compactMap { p in
            guard let date = fractional.date(from: p.ts) ?? iso.date(from: p.ts) else { return nil }
            return Reading(id: date, point: p)
        }
        readings = rows
        avg = rows.reduce(0.0) { $0 + $1.point.avg } / Double(max(1, rows.count))
        low = rows.map(\.point.min).min() ?? 0
        high = rows.map(\.point.max).max() ?? 0

        // 长序列保留每段的峰谷，选点和统计仍使用原始数据。
        if rows.count <= 900 {
            plotted = rows
        } else {
            let size = (rows.count + 399) / 400
            var result = [rows[0]]
            for start in stride(from: 1, to: rows.count - 1, by: size) {
                let slice = rows[start..<min(start + size, rows.count - 1)]
                if let a = slice.min(by: { $0.point.avg < $1.point.avg }),
                   let b = slice.max(by: { $0.point.avg < $1.point.avg }) {
                    if a.id == b.id { result.append(a) }
                    else { result += a.id < b.id ? [a, b] : [b, a] }
                }
            }
            result.append(rows[rows.count - 1])
            plotted = result
        }
    }
}

extension APIClient {
    func history(_ id: String, _ metric: String, _ span: Span) async throws -> HistoryData {
        let response = try await series(id, metric, span)
        try Task.checkCancellation()
        return HistoryData(response)
    }
}
