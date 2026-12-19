# POM

统一监控与控制 **PVE（多节点）+ OpenWrt（含 OpenClash / Mihomo）+ MikroTik（RouterOS v7）+ TrueNAS（SCALE）** 的轻量自建聚合后端与多端客户端。

## 目录结构

| 目录 | 说明 | 技术栈 |
| :--- | :--- | :--- |
| [`backend/`](backend/) | 轻量聚合监控与控制后端（含 Docker 与 Demo 模式） | Go 1.23 + SQLite（WAL，自动降采样 `10s → 5m → 1h`） |
| [`clients/ios/`](clients/ios/) | iOS 17+ 原生客户端 + WidgetKit 骨架 | SwiftUI + Swift Charts + Keychain（零三方依赖） |
| [`clients/android/`](clients/android/) | Android 原生客户端 + AppWidget 骨架 | Kotlin + Jetpack Compose + Material 3 + Keystore |
| [`clients/harmony/`](clients/harmony/) | 纯血鸿蒙原生客户端 + 服务卡片骨架 | ArkTS + ArkUI（API 12+，零三方依赖） |
| [`app/`](app/) | Flutter 三端参考实现 | Flutter 3.22+（纯 Dart，零三方运行时插件） |
| [`docs/architecture.md`](docs/architecture.md) | 统一 REST / WebSocket 接口契约 | 29 个 REST API + `/ws/stream` 三频道推送 |

## 核心功能

- **总览看板**：设备在线数、OpenClash 实时速率曲线、PVE / TrueNAS 摘要与最近告警
- **OpenClash / Mihomo 控制**（参考 yacd / metacubexd / zashboard）：模式切换、策略组与节点切换、单节点与整组测速、活跃连接搜索/断开、规则筛选、Provider 更新、配置开关、重载与清缓存、实时日志流
- **PVE 多节点**：集群汇总、节点切换、VM/LXC 筛选与启停/关机/重启/挂起/恢复控制
- **TrueNAS SCALE**：ZFS 存储池健康与容量、磁盘温度与 SMART、告警忽略
- **MikroTik v7 & OpenWrt**：接口速率、MikroTik 接口开关与 DHCP 租约、OpenWrt 系统负载与网卡状态
- **长期历史统计**：`1h / 24h / 7d / 30d / 1y` 五档查询（avg/min/max）
- **告警推送**：支持 Bark、ntfy、Telegram、Generic Webhook

## 快速启动后端（Docker）

无需克隆仓库或本地编译，直接拉取 GHCR 多架构镜像（`linux/amd64` / `linux/arm64`）：

```bash
mkdir -p pom/data && cd pom
curl -fsSL https://raw.githubusercontent.com/yingchao6622/POM/main/backend/docker-compose.yml -o docker-compose.yml
curl -fsSL https://raw.githubusercontent.com/yingchao6622/POM/main/backend/config.example.yaml -o config.yaml
# 按需修改 config.yaml，生产环境请关闭 demo 并配置 server.api_token
sudo chown -R 10001:10001 data
docker compose up -d
```

如需本地自建，把 `docker-compose.yml` 中的 `image:` 替换为 `build: .` 后执行 `docker compose up -d --build`。

默认开启 `demo: true`，启动后可访问：
- 健康检查：`http://localhost:8080/healthz`
- 监控总览：`http://localhost:8080/api/v1/overview`
- 实时流：`ws://localhost:8080/ws/stream`

## 安全提醒

- `backend/config.yaml` 和数据库文件已在 `.gitignore` 中排除，请勿提交真实设备凭证。
- 接入真实设备或暴露到外网前，请务必设置 `server.api_token` 并使用 HTTPS/WSS。
- 各端编译与运行细节请查看对应目录的 `README.md`。
