# POM · HarmonyOS NEXT

Stage 模型，ArkTS + ArkUI，手机和平板。工程只使用系统 Kit 和 DevEco 自带的 Hvigor 插件。接口以 [架构契约](../../docs/architecture.md) 为准。

## 1. 编译和运行

1. 用 DevEco Studio NEXT 打开 `clients/harmony`，工程根目录包含 `AppScope`、`entry` 和 `build-profile.json5`。在 SDK Manager 安装 HarmonyOS SDK 5.0.0（API 12）和对应模拟器镜像。使用 IDE 自带的 Node、ohpm 和 Hvigor，等待工程同步完成。
2. 默认产品为 `default`，模块为 `entry`。使用完整的 HarmonyOS SDK，工程需要 Asset Store Kit 和 Remote Communication Kit。升级工具链时可在 Project Structure 选择已安装的目标 SDK，兼容版本保持 API 12 或更高。
3. 在 File → Project Structure → Signing Configs 登录开发者账号，选择自动生成签名并应用到 default 产品。默认包名为 `com.pom.monitor`，若账号需要自己的包名，先修改 `AppScope/app.json5` 再生成签名。请勿提交自动签名生成的本机路径、口令或证书。
4. 在 Device Manager 启动 API 12+ 手机模拟器，或在真机上打开开发者模式和 USB 调试、连接电脑并授权。选择设备和 entry，运行 Run。也可通过 Build 菜单构建 HAP，在 `entry/build/default/outputs/default/` 查看产物。

## 2. 连接服务

| 场景 | 操作 |
| --- | --- |
| Demo | 按 [后端说明](../../backend/README.md) 启动服务，配置 `demo: true`，监听可从设备访问的地址，例如 `:8080`。在隔离的测试网络使用 `http://192.168.1.10:8080`，将 IP 换成后端主机的实际地址。示例配置的 Token 留空。 |
| 生产 | 使用独立数据库，设置 `demo: false`、设备和 `server.api_token`。使用设备信任的 HTTPS 证书，反向代理转发 `/api/v1/` 和 `/ws/stream`，保留 Authorization、WebSocket Upgrade 和 Connection 请求头。 |
| 应用 | 首次进入设置，填服务根地址，不追加 `/api/v1`。Token 只填原值。选择主题，先测试连接，再保存并连接。测试使用受鉴权的设备列表。告警历史和测试通知使用已保存的服务。 |

1. 模拟器或真机上的 localhost 指向设备自身。若连接失败，先从设备检查后端的 `/healthz`，再检查防火墙、证书和令牌。HTTP 和 WS 会明文传输令牌。
2. Demo 首次采样前曲线可能为空。总览显示最近 60 个 OpenClash 流量样本。历史图按返回点的顺序绘制，avg 为各点 avg 的算术平均，min/max 取各点的极值。统计页可输入 `pve.node.<节点名>.cpu_pct` 等完整指标。
3. 详情页进入时读取快照，操作后自动重新读取，也可手动刷新。PVE 异步任务提交后，稍后刷新确认最终状态。接口开关与 DHCP 租约仅适用于 MikroTik。建议先用 Demo 验证断开连接、停机、禁用接口等操作。
4. 桌面添加 POM 服务卡片，支持 2×2 和 2×4。卡片展示最近一次应用前台同步的快照，点击进入应用。退到后台会关闭实时连接，卡片没有独立后台采集任务。
5. 在总览或设置进入设备管理，使用已保存的服务和 Bearer 令牌。编辑时留空保留对应密钥，停用后仍可测试。测试使用已保存的配置，最长等待 25 秒。

### OpenClash 连接面板

1. 连接页在前台每次请求完成 2 秒后自动刷新。速率按两次采样的流量差与实际间隔计算，首次看到连接时显示零。暂停后仍可手动刷新，断开操作后会自动回读。
2. 来源芯片按当前视图统计，链路可选择任一节点。断开当前筛选结果会锁定弹窗出现时的全部匹配项，包括尚未展开的连接。全部断开会影响执行时该设备的所有活跃连接。
3. 当前设备的 OpenClash 页面在内存中保留最近 200 条已关闭记录，切换设备或离开代理页后清空。记录来自成功快照间消失的连接，流量和时长以最后一次观测为准。两次采样之间建立又关闭的连接无法记录。

## 3. 实现和验证

| 文件位置 | 职责 |
| --- | --- |
| `entry/src/main/ets/core/SettingsStore.ets` | Preferences 保存服务地址、主题和别名，Token 由 Asset Store Kit 保管。SecretStore 可替换为 HUKS 实现。 |
| `core/ApiClient.ets`、`core/WsClient.ets` | REST 使用 NetworkKit.http。API 12 的 RequestMethod 缺少 PATCH，配置更新使用官方 [rcp](https://developer.huawei.com/consumer/en/doc/harmonyos-references/remote-communication-rcp)。WebSocket 通过请求头鉴权，断线后按 1 至 30 秒退避重连。 |
| `models/Models.ets`、`components/` | 类型、Envelope 解包、事件解析、状态徽章、用量条、Canvas 曲线和格式化。 |
| `pages/Index.ets`、`pages/*Page.ets` | Tabs 导航、设备选择、七个主页面、设备管理与前后台连接管理。 |
| `pomformability/`、`widget/pages/` | 卡片注册、快照更新和展示。 |

在工程根目录用 Node.js 22.13+ 执行 `node tests/contract.mjs`。脚本读取仓库中的架构文档，使用模拟网络验证 34 条 REST 路由、关键请求体、鉴权、错误、资源释放、WebSocket 分发和重连，同时检查初始 JSON 配置、颜色引用和部分 ArkTS 禁用写法。脚本还会运行连接面板模拟测试，也可单独执行 `node tests/connections.mjs`。脚本只使用 Node 内置模块。IDE 改写配置为带注释的 JSON5 后，脚本的严格 JSON 检查可能需要调整。

完整验收还需在 DevEco Studio 执行 ArkTS 检查和 HAP 构建，并在设备上验证登录持久化、深浅色切换、卡片添加、控制回读和前后台重连。
