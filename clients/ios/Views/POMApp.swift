import SwiftUI
import WidgetKit

@MainActor @Observable
final class Dashboard {
    var config = Configuration()
    var api: APIClient { APIClient(config) }
    var overview: Overview?
    var alerts: [AlertEvent] = []
    var traffic: [String: Traffic] = [:]
    var logs: [String: [Event<LogEntry>]] = [:]
    var samples: [Speed] = []
    var status = "等待连接"
    var error: String?
    var revision = 0
    var busy = false
    var session = UUID()
    var configured = false

    init() {
        do {
            if let saved = try KeychainStore.load() {
                config = saved
                configured = true
            }
        } catch { self.error = error.localizedDescription }
    }

    func save(_ value: Configuration) throws {
        _ = try APIClient(value).request(["overview"])
        try KeychainStore.save(value)
        config = value
        session = UUID()
        configured = true
        overview = nil
        samples = []
        logs = [:]
        traffic = [:]
        alerts = []
        status = "正在连接"
        SharedSnapshot.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func perform(_ work: @escaping @MainActor (APIClient) async throws -> Void) {
        guard !busy else { return }
        busy = true
        let key = session
        Task {
            defer { busy = false }
            guard key == session else { return }
            do {
                try await work(api)
                guard key == session else { return }
                try await Task.sleep(for: .milliseconds(500))
                revision += 1
            } catch {
                if key == session { self.error = error.localizedDescription }
            }
        }
    }

    func refresh() async {
        guard configured else { return }
        let key = session
        do {
            let value = try await api.overview()
            guard session == key, !Task.isCancelled else { return }
            accept(value)
            await history()
        } catch {
            if key == session && !Task.isCancelled { status = error.localizedDescription }
        }
    }

    func history() async {
        let key = session
        do {
            let events = try await api.alerts()
            if key == session && !Task.isCancelled { alerts = events }
        } catch {
            if key == session && !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    private func accept(_ value: Overview) {
        overview = value
        let s = value.summary
        if SharedSnapshot(online: s.devices_online, total: s.devices_total, alerts: s.alerts_count,
                          up: s.openclash_up_bps, down: s.openclash_down_bps).publish() {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func stream() async {
        guard configured else { return }
        let key = session
        await refresh()
        guard key == session && !Task.isCancelled else { return }
        await WSClient(api: api).run { event in
            guard key == self.session && !Task.isCancelled else { return }
            self.status = "实时连接"
            switch event {
            case .overview(let e):
                let changed = self.overview?.summary.alerts_count != e.payload.summary.alerts_count
                self.accept(e.payload)
                if changed { Task { await self.history() } }
            case .logs(let e):
                self.logs[e.device_id] = [e] + (self.logs[e.device_id] ?? []).prefix(199)
            case .traffic(let e):
                self.traffic[e.device_id] = e.payload
                guard e.payload.up_bps != nil else { return }
                var speed = Speed()
                for device in self.overview?.devices ?? [] where device.online && device.type == .openclash {
                    speed.up += self.traffic[device.id]?.up_bps ?? 0
                    speed.down += self.traffic[device.id]?.down_bps ?? 0
                }
                if let last = self.samples.last, speed.time.timeIntervalSince(last.time) < 0.5 {
                    self.samples.removeLast()
                }
                self.samples.append(speed)
                if self.samples.count > 60 { self.samples.removeFirst() }
            case .disconnected(let reason):
                self.status = "重连中 · " + reason
            }
        }
    }
}

struct Speed {
    let time = Date()
    var up = 0.0
    var down = 0.0
}

@main @MainActor
struct POMApp: App {
    @State private var model = Dashboard()
    @AppStorage("appearance") private var appearance = 0
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            TabView {
                NavigationStack { OverviewView() }
                    .tabItem { Label("总览", systemImage: "square.grid.2x2.fill") }
                NavigationStack { OpenClashView() }
                    .tabItem { Label("代理", systemImage: "bolt.horizontal.fill") }
                NavigationStack { MetricsView() }
                    .tabItem { Label("统计", systemImage: "chart.xyaxis.line") }
                NavigationStack { SettingsView() }
                    .tabItem { Label("设置", systemImage: "gearshape.fill") }
            }
            .id(model.session)
            .environment(model)
            .tint(Theme.download)
            .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
            .overlay(alignment: .top) {
                if model.busy { ProgressView("正在执行").padding().background(.regularMaterial, in: Capsule()) }
            }
            .alert("操作提示", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("好") { model.error = nil }
            } message: { Text(model.error ?? "") }
            .task(id: phase == .active ? model.session : nil) {
                if phase == .active { await model.stream() }
            }
        }
    }
}
