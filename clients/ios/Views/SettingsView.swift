import SwiftUI

@MainActor
struct SettingsView: View {
    @Environment(Dashboard.self) private var model
    @AppStorage("appearance") private var appearance = 0
    @State private var draft = Configuration()
    @State private var feedback = ""
    @State private var testing = false
    var body: some View {
        Form {
            Section {
                TextField("https://pom.example.com", text: $draft.address).keyboardType(.URL)
                SecureField("API Token（可选）", text: $draft.token)
                Button("测试连接") {
                    let config = draft
                    testing = true
                    Task {
                        defer { testing = false }
                        do {
                            let devices = try await APIClient(config).devices()
                            feedback = "连接成功 · \(devices.count) 台设备"
                        } catch { feedback = error.localizedDescription }
                    }
                }.disabled(testing)
                if !feedback.isEmpty { Text(feedback).font(.caption) }
                Button("保存并连接") {
                    do { try model.save(draft) }
                    catch { model.error = error.localizedDescription }
                }.disabled(model.busy)
            } header: { Text("后端") } footer: {
                Text("填写服务根地址，不含 /api/v1。HTTP 会明文传输令牌，生产环境请使用 HTTPS。")
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            Section("当前后端") {
                NavigationLink { DeviceManagement() } label: { Label("设备管理", systemImage: "server.rack") }
                NavigationLink("告警历史") { AlertList() }
                Button("发送测试通知") {
                    model.perform { api in
                        try await api.testAlert()
                        model.error = "已发送测试通知"
                    }
                }
            }.disabled(!model.configured)
            Picker("外观", selection: $appearance) {
                Text("跟随系统").tag(0)
                Text("浅色").tag(1)
                Text("深色").tag(2)
            }
        }.navigationTitle("设置").onAppear { draft = model.config }
    }
}

@MainActor
struct AlertList: View {
    @Environment(Dashboard.self) private var model
    var body: some View {
        List {
            if model.alerts.isEmpty { Text("暂无告警") }
            ForEach(model.alerts) { AlertRow(event: $0) }
        }.navigationTitle("告警历史").task { await model.history() }.refreshable { await model.history() }
    }
}

@MainActor
struct AlertRow: View {
    let event: AlertEvent
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(event.device_id + " · " + event.level).font(.caption.bold()).foregroundStyle(.orange)
            Text(event.message)
            Text(event.timestamp).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
