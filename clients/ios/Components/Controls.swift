import SwiftUI

@MainActor
struct Badge: View {
    let text: String
    var good: Bool
    var body: some View {
        let color: Color = good ? .green : .orange
        Text(text).font(.caption.bold()).foregroundStyle(color)
            .padding(.horizontal, 9).padding(.vertical, 4).background(color.opacity(0.13), in: Capsule())
    }
}

@MainActor
struct Usage: View {
    let title: String
    let used, total: Int64
    var body: some View {
        let fraction = min(1, max(0, Double(used) / Double(max(1, total))))
        VStack {
            LabeledContent(title, value: Format.bytes(used) + " / " + Format.bytes(total)).font(.subheadline)
            ProgressView(value: fraction).tint(fraction > 0.85 ? .orange : .teal)
        }
    }
}

@MainActor
struct Ring: View {
    let fraction: Double
    let text: String
    var body: some View {
        ZStack {
            Circle().stroke(.teal.opacity(0.15), lineWidth: 7)
            Circle().trim(from: 0, to: CGFloat(min(1, max(0, fraction))))
                .stroke(.teal, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
            Text(text).font(.headline.monospacedDigit()).minimumScaleFactor(0.5)
        }.frame(width: 74, height: 74).padding(6)
    }
}

@MainActor
struct DeviceScreen<Content: View>: View {
    @Environment(Dashboard.self) private var model
    let kind: Kind?
    @State private var selected = ""
    @ViewBuilder let content: (Device) -> Content

    var body: some View {
        let devices = (model.overview?.devices ?? []).filter { kind == nil || $0.type == kind }
        if let device = devices.first(where: { $0.id == selected }) ?? devices.first {
            VStack(spacing: 0) {
                HStack {
                    Picker("设备", selection: Binding(get: { device.id }, set: { selected = $0 })) {
                        ForEach(devices) { d in Text(d.name).tag(d.id) }
                    }.labelsHidden()
                    Spacer()
                    Badge(text: device.online ? "在线" : "离线", good: device.online)
                }.padding(.horizontal)
                content(device).id(device.id)
            }
        } else {
            ContentUnavailableView("暂无设备", systemImage: "server.rack",
                                   description: Text(model.configured ? model.status : "请先在设置中连接后端"))
        }
    }
}

@MainActor
struct Remote<Value: Sendable, Content: View>: View {
    @Environment(Dashboard.self) private var model
    @State private var value: Value?
    @State private var problem: String?
    let fetch: @MainActor (APIClient) async throws -> Value
    @ViewBuilder let content: (Value) -> Content

    var body: some View {
        VStack(spacing: 8) {
            if let value { content(value) }
            else if problem == nil { ProgressView() }
            if let problem {
                Button("重试 · " + problem) { Task { await load() } }.padding()
            }
        }.task(id: model.revision) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            let result = try await fetch(model.api)
            try Task.checkCancellation()
            value = result
            problem = nil
        } catch {
            if !Task.isCancelled { problem = error.localizedDescription }
        }
    }
}
