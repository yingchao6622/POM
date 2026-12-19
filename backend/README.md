# POM 后端

Go 1.23+，纯 Go SQLite，单进程运行。以下命令在 backend 目录执行。所有路径和字段见 [架构契约](../docs/architecture.md)。

## 1. 本机试用

```sh
cp config.example.yaml config.yaml
go mod tidy
go build ./cmd/server
go test ./...
POM_LISTEN=127.0.0.1:8080 ./server -config config.yaml
```

示例默认开启 Demo，关闭鉴权。五个设备的 ID 分别是 pve、truenas、mikrotik、openwrt、openclash。控制状态保存在内存，重启后重置。历史数据从第一次采样开始写入 SQLite。切换真机时建议使用独立数据库。

```sh
curl -fsS http://127.0.0.1:8080/healthz
curl -fsS http://127.0.0.1:8080/api/v1/overview
curl -fsS -X PUT -H 'Content-Type: application/json' -d '{"name":"SG 03"}' \
  http://127.0.0.1:8080/api/v1/openclash/openclash/proxies/Proxy
curl -fsS -X POST http://127.0.0.1:8080/api/v1/openclash/openclash/groups/Proxy/delay
curl -fsS 'http://127.0.0.1:8080/api/v1/metrics/series?device_id=pve&metric=cpu_pct&range=1h'
```

## 2. Docker Compose

先复制并编辑 config.yaml，设置 server.api_token，保持容器监听 :8080。镜像使用 scratch、系统 CA 和静态二进制，进程 UID/GID 为 10001。Linux 上首次创建挂载目录可用以下命令。

```sh
sudo install -d -o 10001 -g 10001 -m 750 data
sudo chgrp 10001 config.yaml
chmod 640 config.yaml
docker compose up -d --build
docker compose logs -f pom
```

已有数据库及其 WAL 和 SHM 文件也须允许 UID 10001 读写。使用 rootless Docker 时按宿主机用户映射调整权限。修改配置后重建容器。Compose 默认发布宿主机 8080 端口，仅本机使用时将映射改为 127.0.0.1:8080:8080。

## 3. 配置与访问

配置见 [config.example.yaml](config.example.yaml)。环境变量优先于 YAML。Compose 部署时需要通过服务的 environment 显式传入容器。

| 环境变量 | 配置 | 说明 |
| --- | --- | --- |
| POM_DEMO | demo | true 时忽略真机设备列表，通知渠道仍然有效 |
| POM_LISTEN / POM_API_TOKEN / POM_DATABASE | server.listen / api_token / database | 监听地址、统一令牌和数据库路径 |
| POM_INTERVAL | interval | 默认 10s，支持 Go 时长格式 |
| POM_RETENTION | retention | YAML 对象，如 `{raw: 24h, five: 720h, hour: 8760h}` |
| POM_ALERTING | alerting | YAML 对象，包含阈值、冷却时间和通知渠道 |
| POM_DEVICES | devices | 完整 YAML 或 JSON 数组，替换设备列表 |

1. 设置令牌后，REST 请求加 `Authorization: Bearer <token>`。只有 /healthz 和 CORS 预检免鉴权。跨域允许任意来源，生产环境应限制网络访问并在反向代理启用 HTTPS/WSS。
2. WebSocket 使用相同请求头，也支持 `/ws/stream?channels=overview,traffic,logs&device_id=openclash&token=...`。避免在访问日志中记录查询令牌。overview 每 3 秒发送全局快照，traffic 每秒发送速率，logs 转发 Mihomo 日志。设备筛选只作用于后两个频道。慢客户端的队列满时会丢帧。
3. 令牌持有者能调用所有控制接口。只读部署请限制上游账号权限，并在反向代理限制写方法。真机设备设 demo 为 false，保留实际设备条目，填写唯一 ID 和服务根 URL。优先配置信任的证书，insecure_skip_verify 仅用于临时调试。
4. 默认每分钟合并和清理历史点。1h、24h 使用 raw，7d、30d 使用 5m，1y 使用 1h。所有时间戳为 UTC，速率沿用 Mihomo 字节每秒（B/s），路由器总速率累加各接口，桥和物理口可能重复统计。首次采样及计数器重置时速率为 0。
5. CPU、内存、磁盘阈值按百分比填写，0 关闭该项。持续异常按 cooldown 重报，恢复时单独记录。告警历史保留在 alerts 表，当前告警和冷却状态在内存中。推送支持 Bark、ntfy、Telegram 和 Webhook。启用渠道后调用 POST /api/v1/alerts/test 验证，未配置或发送失败返回 502。Webhook 接收告警 JSON，ntfy 接收纯文本。

## 4. 真机权限

| 设备 | 只读采集 | 控制权限 |
| --- | --- | --- |
| PVE | 创建独立用户和 API Token，在所需范围赋予 PVEAuditor，覆盖节点、来宾及存储。启用权限分离时也给 Token 授权 | 仅在目标 VM/LXC 范围添加 VM.PowerMgmt。任务提交后等待 PVE 更新状态 |
| TrueNAS SCALE | 为专用用户创建 API Key，允许读取 system.info、pool.query、disk.query、alert.list 和订阅 reporting.realtime | 解除提醒需额外允许 alert.dismiss |
| RouterOS v7 | 启用 www-ssl，专用组给 read 和 rest-api，限制来源 IP | 接口开关需要 write，避免禁用管理链路 |
| OpenWrt | 启用 uhttpd ubus，rpcd 为专用用户分配 system 的 board、info 及 network.device 的 status 读取 ACL | 无写操作 |
| OpenClash | 配置 external-controller 和 secret，仅向后端开放。只读时用反代限制写方法 | 同一 secret 可执行切换、测速、连接管理、订阅更新、配置修改、重载和清缓存 |

TrueNAS 依次尝试 /api/current、/websocket 的 JSON-RPC 2.0 和 REST v2.0。配置 username 时使用 [auth.login_ex](https://api.truenas.com/v25.04/api_methods_auth.login_ex.html) 的 API_KEY_PLAIN，省略时尝试旧的 auth.login_with_api_key。实时 CPU 和内存依赖 [reporting.realtime](https://api.truenas.com/v25.04/api_events_reporting.realtime.html)。部分固件或 REST 返回的数据缺少实时指标、温度或 SMART 状态，缺失字段显示为 0 或空字符串。

## 5. 开发验证

```sh
go vet ./...
go test -race ./...
CGO_ENABLED=0 go build -trimpath -o server ./cmd/server
```

竞态检测需要支持该功能的架构及 C 工具链。正常构建和运行无需 CGO。SIGINT 或 SIGTERM 会停止采集、关闭 WebSocket 和 HTTP 服务并释放数据库连接。
