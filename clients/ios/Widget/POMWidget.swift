import SwiftUI
import WidgetKit

private struct SnapshotEntry: TimelineEntry {
    let date = Date()
    let snapshot: SharedSnapshot?
}

private struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(snapshot: .init(online: 4, total: 5, alerts: 1, up: 302000, down: 2300000))
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : SnapshotEntry(snapshot: SharedSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        completion(Timeline(entries: [SnapshotEntry(snapshot: SharedSnapshot.load())], policy: .after(Date().addingTimeInterval(900))))
    }
}

@main
struct POMWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "POMWidget", provider: SnapshotProvider()) { entry in
            VStack(alignment: .leading, spacing: 8) {
                if let s = entry.snapshot {
                    HStack {
                        Label("POM", systemImage: "waveform.path.ecg").bold().foregroundStyle(.teal)
                        Spacer()
                        Text(s.timestamp, style: .relative).font(.caption2)
                    }
                    Text("在线 \(s.online)/\(s.total) · 告警 \(s.alerts)").bold()
                    Text("↓ \(Format.rate(s.down))").foregroundStyle(.teal)
                    Text("↑ \(Format.rate(s.up))").foregroundStyle(.indigo)
                } else {
                    Text("打开 POM 获取总览")
                }
            }.font(.caption.monospacedDigit()).minimumScaleFactor(0.75)
            .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("POM 总览")
        .description("在线设备、OpenClash 速率与告警快照")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
