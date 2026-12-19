import SwiftUI
import Charts

@MainActor
struct History: View {
    @Environment(Dashboard.self) private var model
    let id: String
    let metrics: [String]
    @State private var metric = ""
    @State private var span = Span.hour
    @State private var custom = ""
    private var current: String { metric.isEmpty ? metrics.first ?? "cpu_pct" : metric }

    var body: some View {
        Section("历史统计") {
            Picker("指标", selection: Binding(get: { current }, set: { metric = $0 })) {
                ForEach(metrics, id: \.self) { Text($0).tag($0) }
                if !metrics.contains(current) { Text(current).tag(current) }
            }
            TextField("自定义指标名，回车查询", text: $custom)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .onSubmit { metric = custom.trimmingCharacters(in: .whitespacesAndNewlines) }
            Picker("范围", selection: $span) {
                ForEach(Span.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Remote(fetch: { try await $0.history(id, current, span) }) { series in
                SeriesChart(data: series)
            }.id([id, current, span.rawValue, String(model.revision)])
            Button("刷新统计", systemImage: "arrow.clockwise") { model.revision += 1 }
        }
    }
}

@MainActor
private struct SeriesChart: View {
    let data: HistoryData
    @State private var selected: Date?
    private var series: Series { data.series }

    private func formatted(_ n: Double) -> String {
        if series.unit == "B/s" { return Format.rate(n) }
        if series.unit == "bytes" { return Format.bytes(Int64(exactly: n.rounded()) ?? 0) }
        return Format.number(n) + (series.unit == "count" ? "" : series.unit)
    }

    var body: some View {
        let rows = data.readings
        let color = series.metric.contains("up_bps") || series.metric.contains("tx_bps") ? Theme.upload : Theme.download
        if rows.isEmpty {
            Text("该范围暂无采样").foregroundStyle(.secondary)
        } else {
            let nearest = selected.flatMap { date in
                rows.min { abs($0.id.timeIntervalSince(date)) < abs($1.id.timeIntervalSince(date)) }
            }
            let avg = nearest?.point.avg ?? data.avg
            let low = nearest?.point.min ?? data.low
            let high = nearest?.point.max ?? data.high
            VStack(alignment: .leading, spacing: 14) {
                Text(nearest?.id.formatted() ?? "区间统计 · " + series.resolution).foregroundStyle(.secondary)
                HStack {
                    if nearest == nil, let last = rows.last { statistic("最新", last.point.avg) }
                    statistic("平均", avg)
                    statistic("最低", low)
                    statistic("最高", high)
                }
                Chart {
                    ForEach(data.plotted) { r in
                        AreaMark(x: .value("时间", r.id), y: .value("均值", r.point.avg))
                            .foregroundStyle(Theme.fill(color))
                        LineMark(x: .value("时间", r.id), y: .value("均值", r.point.avg)).foregroundStyle(color)
                    }
                    if let r = nearest ?? (rows.count == 1 ? rows.first : nil) {
                        RuleMark(x: .value("时间", r.id)).foregroundStyle(.secondary)
                        PointMark(x: .value("时间", r.id), y: .value("均值", r.point.avg))
                    }
                }.metricAxis(formatted).chartXSelection(value: $selected).frame(height: 190)
            }.font(.caption.monospacedDigit())
        }
    }

    private func statistic(_ title: String, _ n: Double) -> some View {
        VStack(alignment: .leading) {
            Text(title).foregroundStyle(.secondary)
            Text(formatted(n)).bold()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func metricAxis(_ format: @escaping (Double) -> String) -> some View {
        chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { tick in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Color.secondary.opacity(0.25))
                AxisValueLabel {
                    if let value = tick.as(Double.self) {
                        Text(format(value)).font(.caption2.monospacedDigit())
                    }
                }
            }
        }
    }
}
