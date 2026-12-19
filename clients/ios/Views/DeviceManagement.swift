import SwiftUI

@MainActor
struct DeviceManagement: View {
    @Environment(Dashboard.self) private var model
    @State private var editing: DeviceConfig?
    @State private var presenting = false
    @State private var removing: DeviceConfig?
    @State private var revision = 0

    var body: some View {
        Remote(fetch: { try await $0.deviceConfigs() }) { devices in
            List {
                if devices.isEmpty {
                    ContentUnavailableView("暂无设备", systemImage: "server.rack",
                                           description: Text("点击右上角添加设备"))
                }
                ForEach(devices) { device in
                    DeviceCard(device: device) {
                        editing = device
                        presenting = true
                    } remove: {
                        removing = device
                    }.listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
            }.listStyle(.plain).background(Theme.canvas)
        }.id(revision)
        .navigationTitle("设备管理")
        .toolbar {
            Button("添加设备", systemImage: "plus") {
                editing = nil
                presenting = true
            }
        }
        .sheet(isPresented: $presenting) {
            DeviceEditor(saved: editing) {
                revision += 1
                Task { await model.refresh() }
            }
        }
        .alert("删除「\(removing?.name ?? "")」？", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { device in
            Button("删除", role: .destructive) {
                model.perform { api in
                    try await api.deleteDevice(device.id)
                    revision += 1
                    await model.refresh()
                }
            }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("将停止采集并删除配置，历史指标和告警会保留。") }
    }
}

@MainActor
private struct DeviceCard: View {
    @Environment(Dashboard.self) private var model
    let device: DeviceConfig
    let edit, remove: () -> Void
    @State private var testing = false
    @State private var result: DeviceTest?
    @State private var problem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(device.name).font(.headline)
                Spacer()
                Badge(text: device.enabled ? "已启用" : "已停用", good: device.enabled)
                Menu {
                    Button("编辑", systemImage: "pencil", action: edit)
                    Button("删除", systemImage: "trash", role: .destructive, action: remove)
                } label: { Image(systemName: "ellipsis.circle").padding(6) }
            }
            Text(device.type.rawValue.uppercased() + " · " + device.id).font(Theme.caption)
            Text(device.url).font(.caption).foregroundStyle(.secondary)
            Divider()
            HStack {
                Button(testing ? "测试中…" : "测试连接", systemImage: "waveform.path.ecg") {
                    testing = true
                    result = nil
                    problem = ""
                    Task {
                        defer { testing = false }
                        do { result = try await model.api.testDevice(device.id) }
                        catch { problem = error.localizedDescription }
                    }
                }.disabled(testing)
                Spacer()
                if testing { ProgressView() }
                if let result {
                    Text((result.online ? "在线" : "失败") + " · \(result.latency_ms) ms")
                        .chip(result.online ? Theme.good : Theme.danger)
                }
                if !problem.isEmpty { Text("请求失败").chip(Theme.danger) }
            }.font(.subheadline)
            let reason = result?.error ?? problem
            if !reason.isEmpty { Text(reason).font(.caption).foregroundStyle(Theme.danger) }
        }.buttonStyle(.borderless).panel()
    }
}

@MainActor
private struct DeviceEditor: View {
    @Environment(Dashboard.self) private var model
    @Environment(\.dismiss) private var dismiss
    let saved: DeviceConfig?
    let completed: () -> Void
    @State private var draft: DeviceDraft
    @State private var saving = false
    @State private var problem = ""

    init(saved: DeviceConfig?, completed: @escaping () -> Void) {
        self.saved = saved
        self.completed = completed
        _draft = State(initialValue: DeviceDraft(saved))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("设备") {
                    Picker("类型", selection: $draft.type) {
                        ForEach(Kind.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag($0) }
                    }.onChange(of: draft.type) {
                        draft.password = ""
                        draft.token = ""
                        draft.api_key = ""
                        draft.username = ""
                    }
                    TextField("设备 ID", text: $draft.id).disabled(saved != nil)
                    TextField("名称（默认使用 ID）", text: $draft.name)
                    TextField("https://服务根地址", text: $draft.url).keyboardType(.URL)
                }
                Section {
                    switch draft.type {
                    case .pve, .openclash:
                        secret("Token", $draft.token, saved?.has_token)
                    case .truenas:
                        TextField("用户名（可选）", text: $draft.username)
                        secret("API Key", $draft.api_key, saved?.has_api_key)
                    case .mikrotik, .openwrt:
                        TextField("用户名", text: $draft.username)
                        secret("密码", $draft.password, saved?.has_password)
                    }
                } header: { Text("认证") } footer: {
                    if saved != nil { Text("密钥留空会沿用已保存的值。更换地址前请确认目标可信。") }
                }
                Section {
                    Toggle("启用采集", isOn: $draft.enabled)
                    Toggle("跳过 TLS 证书验证", isOn: $draft.insecure_skip_verify)
                    if draft.insecure_skip_verify {
                        Text("无法验证设备身份，请仅在可信网络使用。").foregroundStyle(Theme.warning)
                    }
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(Theme.danger) }
            }.textInputAutocapitalization(.never).autocorrectionDisabled()
            .navigationTitle(saved == nil ? "添加设备" : "编辑设备")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "保存中…" : "保存") { save() }
                }
            }
        }.disabled(saving).interactiveDismissDisabled(saving)
    }

    private func secret(_ title: String, _ value: Binding<String>, _ exists: Bool?) -> some View {
        SecureField(title + (exists == true ? "（已设置）" : ""), text: value)
    }

    private func save() {
        if saved == nil { draft.id = draft.id.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !["", ".", ".."].contains(draft.id), !draft.id.contains("/") else {
            problem = "请输入有效的单段设备 ID"
            return
        }
        guard let url = URLComponents(string: draft.url), ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host?.isEmpty == false, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else {
            problem = "请填写 HTTP(S) 服务地址，去掉账号、密码、查询参数和片段"
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                if saved == nil { _ = try await model.api.createDevice(draft) }
                else { _ = try await model.api.updateDevice(draft) }
                completed()
                dismiss()
            } catch { problem = error.localizedDescription }
        }
    }
}

@MainActor
struct DeviceManagementLink: View {
    @Environment(Dashboard.self) private var model

    var body: some View {
        NavigationLink { DeviceManagement() } label: {
            Label("设备管理", systemImage: "server.rack").font(.headline)
        }.disabled(!model.configured)
    }
}
