# POM · iOS 17+

原生 SwiftUI 客户端，使用 Observation、Swift Charts、URLSession、Security 和 WidgetKit。主应用和小组件不依赖第三方库。XcodeGen 仅用于生成工程。

## 1. 生成、签名与构建

1. 在 macOS 上安装 Xcode 15 或更新版本，打开一次 Xcode，安装 iOS 17 或更新版本的模拟器运行时。确保开发工具指向完整的 Xcode。在仓库根目录执行以下命令。

   ```sh
   brew install xcodegen
   cd clients/ios
   xcodegen generate
   open POM.xcodeproj
   ```

2. 选择 **POM** scheme 和 iOS 模拟器运行。主应用会嵌入 POMWidget 扩展。两个目标各有一个入口，勿把 Widget/POMWidget.swift 添加到主应用。
3. 真机运行前，在 project.yml 中把 POM_BUNDLE 改为自己的唯一 ID，例如 com.yourteam.pom。扩展自动使用后缀 .widget。默认 POM_GROUP 为 group.$(POM_BUNDLE)，如使用已有组可直接改为该组 ID。重新执行 `xcodegen generate`。
4. 在 Apple Developer 中注册对应的两个 App ID 和一个 App Group，将两个 App ID 关联到同一组。在两个 target 的 Signing & Capabilities 中选择同一个支持 App Groups 的 Team，启用自动签名并核对 App Groups。两个目标共用 POM.entitlements，Info.plist 中的 POMAppGroup 也取同一构建变量。若要在重新生成时保留 Team，在 project.yml 的 settings.base 下加入 DEVELOPMENT_TEAM。
5. 首次解锁并运行主应用，保存配置后在主屏幕添加 POM 总览。小组件只读取共享摘要，不读取令牌。在线数或告警数变化会请求刷新，纯速率变化最多每 5 分钟写一次快照。时间线约 15 分钟后请求更新，实际显示由系统调度。主应用在后台时快照可能过期，请看组件上的相对时间。

无需签名的模拟器编译检查可在本目录执行。

```sh
xcodebuild -project POM.xcodeproj -scheme POM -configuration Debug \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

## 2. 连接 Demo

1. Mac 需安装 Go 1.23+。在仓库根目录运行以下命令，使用临时配置和独立数据库，仅监听本机。

   ```sh
   demo_dir=$(mktemp -d)
   (cd backend && go build -o "$demo_dir/pom" ./cmd/server) &&
   sed 's/listen: ":8080"/listen: "127.0.0.1:8080"/' backend/config.example.yaml > "$demo_dir/config.yaml" &&
   (cd "$demo_dir" && ./pom -config config.yaml)
   ```

2. 在另一个终端用 `curl http://127.0.0.1:8080/healthz` 检查服务。在模拟器的「设置」中填写 `http://127.0.0.1:8080`，示例令牌留空。先点「测试连接」，再点「保存并连接」。测试会请求需鉴权的设备列表。只有保存后才会切换后端。
3. 总览应显示五台 Demo 设备。进入代理页切换策略、测速或查看日志，在总览进入 PVE、TrueNAS 和网络页。详情下拉刷新。历史图按后端采样间隔累积数据。拖动查看单点，松开查看区间内各采样桶均值的算术平均、最低及最高值。
4. 示例的 alerting.channels 为空，发送测试通知会收到未配置通道的错误。按示例配置 Bark、ntfy、Telegram 或 webhook 并重启后再验证。测试会向已配置的通道发送真实通知。

## 3. 真机与生产环境

1. 真机上的 127.0.0.1 指向手机自身。使用手机可达的主机名和端口，并允许局域网访问。真机测试 Demo 时需修改临时配置的监听地址，设置 server.api_token，并限制网络访问范围。
2. 生产后端设 demo 为 false，按 backend/config.example.yaml 配置设备和随机长令牌。使用系统信任的 HTTPS 证书，反向代理需转发 Authorization 和 WebSocket Upgrade，保留 /api/v1 与 /ws/stream 路径。客户端填写服务根地址，例如 `https://pom.example.com`，不附加 API 路径。Token 栏只填令牌本身。更换服务器时请同时更换令牌。
3. 工程仅设置 NSAllowsLocalNetworking。若明文 HTTP 被 ATS 阻止，请使用受信任的 HTTPS 或本地 .local 主机名。不要全局关闭 ATS。地址和令牌作为同一条 Keychain 记录保存，仅在本机解锁时可用。外观偏好由 AppStorage 保存。
4. 进入前台时先获取总览和告警，再订阅 overview、traffic、logs。断开后按 1 至 30 秒指数退避重连，离开活跃状态时取消连接。日志仅在内存中保留每台设备最近 200 条。
5. MikroTik 支持开关接口和 DHCP 租约，OpenWrt 按契约只读。修改管理接口可能导致失联。真实设备操作后，后端采集可能延迟，必要时下拉刷新核对状态。
6. 从总览右上角或「设置 → 设备管理」进入。管理接口要求后端配置令牌，列表不含模拟设备。编辑时密钥留空会沿用旧值。测试连接使用已保存的配置，停用设备也能测试，最长等待 25 秒。删除设备会保留历史指标和告警。
7. 「代理 → 连接」默认按累计流量降序排列。速率取相邻快照的上下行总字节差除以经过的秒数。首次采样或计数器重置时显示等待采样。收到实时流量事件后，页面最多每两秒自动刷新一次，也可下拉刷新。

## 4. 工程和测试

| 目录 | 用途 |
| --- | --- |
| Core、Models | REST、WS、Keychain、历史采样处理及 Codable 模型 |
| Views、Components | Dashboard 状态管理、页面、图表与格式化 |
| Widget | WidgetKit 时间线与 App Group 快照 |
| Tests | 路径编码、鉴权、错误、空值、配置键、事件、曲线、设备管理接口与连接速率测试 |

在本目录执行 `swift test -Xswiftc -strict-concurrency=complete`。Package.swift 独立检查核心层。Linux 使用 FoundationNetworking，跳过依赖 Security 的 Keychain 实现。应用、扩展、签名、系统网络权限和真机 Keychain 仍需在 Xcode 中验证。重新生成工程会覆盖手改的工程配置，请将持久修改写入 project.yml。
