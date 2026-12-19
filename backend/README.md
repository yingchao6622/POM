# POM 后端

Go 1.23+，纯 Go SQLite，单进程运行。以下命令在 backend 目录执行。所有路径和字段见 [架构契约](../docs/architecture.md)。

## 1. 本机试用

```sh
go mod tidy
go build ./cmd/server
go test ./...
POM_LISTEN=127.0.0.1:8080 ./server
```

无 YAML、无初始设备且未设置 POM_DEMO 时，空库自动开启 Demo。已有设备时直接加载真机，首次通过 API 添加设备也会退出自动 Demo。无文件、无令牌且未指定监听地址时只监听 127.0.0.1:8080。五个设备的 ID 分别是 pve、truenas、mikrotik、openwrt、openclash。控制状态保存在内存，重启后重置。历史数据从第一次采样开始写入 SQLite。切换真机时建议使用独立数据库。

```sh
curl -fsS http://127.0.0.1:8080/healthz
curl -fsS http://127.0.0.1:8080/api/v1/overview
curl -fsS -X PUT -H 'Content-Type: application/json' -d '{"name":"SG 03"}' \
  http://127.0.0.1:8080/api/v1/openclash/openclash/proxies/Proxy
curl -fsS -X POST http://127.0.0.1:8080/api/v1/openclash/openclash/groups/Proxy/delay
curl -fsS 'http://127.0.0.1:8080/api/v1/metrics/series?device_id=pve&metric=cpu_pct&range=1h'
```

## 2. Arcane / Docker Compose

1. 将 [docker-compose.yml](docker-compose.yml) 粘贴到 Arcane 的 Compose 编辑区。把下列内容放入项目的 `.env`，用 `openssl rand -hex 32` 的输出替换令牌。Compose 要求令牌非空。
2. 部署后访问 `http://宿主机:8080/healthz`，再用下方 API 添加设备。无需挂载 `config.yaml` 或创建宿主机目录。命令行部署可在同目录保存这两个文件后执行 `docker compose up -d`。
3. 模板使用已发布镜像，请选用包含本功能的版本。自行构建可将 `image` 替换为 `build: .`。更改容器端口时同步修改 `ports` 右侧端口。仅供本机访问时可使用 `127.0.0.1:8080:8080`。

```dotenv
POM_API_TOKEN=替换为随机长令牌
POM_DEMO=false
POM_DB_PATH=/srv/data/pom.db
POM_LISTEN=:8080
POM_INTERVAL=10s
TZ=Asia/Shanghai
```

镜像基于 `scratch`，以 `USER 10001:10001` 运行。Dockerfile 的 `COPY --from=build --chown=10001:10001 /data /srv/data` 使 Docker 首次初始化空命名卷 `pom_data:/srv/data` 时自动继承 `10001:10001` 属主。已有卷或绑定目录需确保该用户能读写目录、数据库、WAL 和 SHM 文件。SQLite 保存明文设备凭据，请限制卷、备份和 `.env` 的访问权限。保留命名卷即可跨容器重建恢复配置。

### 在线管理设备

以下接口都要求 `Authorization: Bearer <POM_API_TOKEN>`。成功返回 HTTP 200，结果位于统一响应的 `data` 中。

| 方法和路径 | 结果 |
| --- | --- |
| GET /api/v1/devices/config | 全部真机配置，含停用设备 |
| POST /api/v1/devices | 新增，默认立即采集，返回脱敏配置 |
| PUT /api/v1/devices/{id} | 更新并重载单台设备，返回脱敏配置 |
| DELETE /api/v1/devices/{id} | 停止采集并删除配置，保留历史指标和告警 |
| POST /api/v1/devices/{id}/test | 独立试采，返回 `online`、`latency_ms`、`error`，支持停用设备 |

POST 传 `id`、`type`、`url` 及所需凭据。PUT 也要传 `type`、`url`，路径 ID 不可变。请一并提交要保留的 `name`、`username`、`insecure_skip_verify`。省略 `enabled` 保留原状态。密钥 `password`、`token`、`api_key` 留空或省略均保留旧值，响应仅给出 `has_password`、`has_token`、`has_api_key`。详见[设备管理契约](../docs/architecture.md#device-config)。

以下示例假设终端已设置 `POM_API_TOKEN`，请替换示例设备地址和凭据。

```sh
base=http://127.0.0.1:8080/api/v1/devices
auth="Authorization: Bearer $POM_API_TOKEN"
curl -fsS -H "$auth" -H 'Content-Type: application/json' \
  -d '{"id":"lab","type":"pve","url":"https://pve.example.net:8006","token":"monitor@pve!pom=replace-me"}' "$base"
curl -fsS -H "$auth" "$base/config"
curl -fsS -H "$auth" -X POST "$base/lab/test"
```

## 3. 配置与访问

可选文件见 [config.example.yaml](config.example.yaml)。后端在解析 YAML 前展开 `${VAR}` 和 `${VAR:-默认值}`，变量未设置或为空时使用默认值。示例为 `interval: ${SAMPLE_PERIOD:-10s}`。这是文本替换，含特殊字符的值需符合 YAML 引号规则。全局环境变量最后覆盖同名配置。Arcane / Compose 读取 `.env` 并通过 `environment` 注入，直接运行二进制时请先导出环境变量。修改环境变量需重建容器，设备 API 操作即时生效。

真机模式下，启动时仅导入 SQLite 尚未收录且未被删除的 ID。此后以 SQLite 为准，修改 YAML 不会覆盖已有设备。已删除的 ID 可通过 POST 重新添加。

| 环境变量 | 配置 | 说明 |
| --- | --- | --- |
| POM_DEMO | demo | 显式 true 只使用模拟设备，禁止写入真机配置，通知渠道仍然有效 |
| POM_LISTEN / POM_API_TOKEN / POM_DB_PATH | server.listen / api_token / database | 监听地址、统一令牌和数据库路径，兼容旧名 POM_DATABASE，POM_DB_PATH 优先 |
| POM_INTERVAL | interval | 默认 10s，支持 Go 时长格式 |
| POM_RETENTION | retention | YAML 对象，如 `{raw: 24h, five: 720h, hour: 8760h}` |
| POM_ALERTING | alerting | YAML 对象，包含阈值、冷却时间和通知渠道 |
| POM_DEVICES | devices | 完整 YAML 或 JSON 数组，替换 YAML 初始设备列表 |

1. 设置令牌后，REST 请求加 `Authorization: Bearer <token>`。只有 /healthz 和 CORS 预检免鉴权。跨域允许任意来源，生产环境应限制网络访问并在反向代理启用 HTTPS/WSS。
2. WebSocket 使用相同请求头，也支持 `/ws/stream?channels=overview,traffic,logs&device_id=openclash&token=...`。避免在访问日志中记录查询令牌。overview 每 3 秒发送全局快照，traffic 每秒发送速率，logs 转发 Mihomo 日志。设备筛选只作用于后两个频道。慢客户端的队列满时会丢帧。
3. 令牌持有者能调用所有控制接口。只读部署请限制上游账号权限，并在反向代理限制写方法。真机部署建议设置 POM_DEMO=false。优先配置信任的证书，insecure_skip_verify 仅用于临时调试。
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
