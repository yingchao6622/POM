# POM 架构与接口契约

> **POM** — 统一监控与控制 **PVE（多节点）+ OpenWrt（含 OpenClash/Mihomo）+ MikroTik（RouterOS v7）+ TrueNAS（SCALE）** 的轻量自建后端与跨端 Flutter 客户端（iOS / Android / HarmonyOS NEXT）。

## 1. 总体架构

- **`backend/`**：Go 聚合后端，Docker 部署，单二进制 + SQLite（WAL 模式，自动降采样）。
  - 统一轮询与采集五类适配器：`pve`、`truenas`、`mikrotik`、`openwrt`、`openclash`。
  - 持久化历史时序指标：
    - `raw`（默认 10s 采样）：保留 24h
    - `5m` 聚合（avg/min/max）：保留 30d
    - `1h` 聚合（avg/min/max）：保留 365d
  - 内置告警引擎：离线检测、CPU/内存/磁盘阈值、ZFS 池降级、TrueNAS 告警转发；推送支持 **Bark / ntfy / Telegram / Generic Webhook**。
  - 提供 **Mock / Demo 模式**（`demo: true`），无需真实设备即可输出逼真的数据与控制响应，便于前后端联调。
- **`app/`**：Flutter 客户端，严格遵循 **纯 Dart / 零重原生插件依赖** 原则，便于同一套代码构建 **iOS / Android / HarmonyOS NEXT (`flutter_flutter`)**。
  - 图表使用纯 Dart `CustomPainter` 绘制。
  - 网络层使用标准 `dart:io` `HttpClient` / `WebSocket`（不依赖重原生插件）。

## 2. 统一鉴权

- 后端配置项 `server.api_token`（若为空则禁用设备管理接口，其他接口关闭鉴权；若非空则所有 `/api/v1/*` 与 `/ws/*` 请求需校验）。
- REST：`Authorization: Bearer <api_token>`
- WebSocket：`Authorization: Bearer <api_token>` 或查询参数 `?token=<api_token>`
- `GET /healthz` 无需鉴权。

## 3. REST API 契约（前缀 `/api/v1`）

所有响应统一 JSON：
```json
{ "ok": true, "data": { ... }, "timestamp": "2026-12-19T12:00:00Z" }
```
错误响应：
```json
{ "ok": false, "error": { "code": "NOT_FOUND", "message": "..." }, "timestamp": "2026-12-19T12:00:00Z" }
```

### 3.1 总览与状态
- `GET /api/v1/overview`
  - 返回汇总摘要：`summary`（设备在线数、总节点数、总 VM/LXC、告警数、OpenClash 当前速率/模式、TrueNAS 池健康状态）、`devices`（所有设备基础状态卡片列表）。
- `GET /api/v1/devices`
  - 返回已启用的设备列表及在线状态：`[{ id, name, type, online, last_seen, latency_ms, error }]`。
  - `type` 枚举：`pve` | `truenas` | `mikrotik` | `openwrt` | `openclash` | `snmp`
- 新增设备管理 API（均需 `Authorization: Bearer <api_token>`）：
  - `GET /api/v1/devices/config` — 返回脱敏配置列表（含 `has_password`/`has_token`/`has_api_key`、`enabled`、`insecure_skip_verify` 以及可选 `snmp` 参数摘要）
  - `POST /api/v1/devices` — 新增设备并热启动采集
  - `PUT /api/v1/devices/{id}` — 更新设备配置（密钥留空/未传则保留旧值）并热重载采集
  - `DELETE /api/v1/devices/{id}` — 删除设备并停止采集
  - `POST /api/v1/devices/{id}/test` — 测试连通性并返回 `{ online, latency_ms, error }`

### 3.9 SNMP 交换机（华为 / H3C / Cisco / TP-Link / 通用网管交换机）
- `GET /api/v1/switch/{device_id}/status`
  - 同时支持 SNMP `v2c`（community）与 `v3`（username / auth_proto `MD5|SHA|SHA256` / auth_pass / priv_proto `NONE|DES|AES` / priv_pass）。
  - 返回：`{ sys_name, sys_descr, uptime_sec, poe_total_w, interfaces: [...] }`
  - `interface`：`{ index, name, alias, type, running, speed_mbps, rx_bps, tx_bps, rx_bytes, tx_bytes, poe_w }`

### 3.10 拓扑编排、房间分组与精选接口偏好（类 UniFi 网络流）
- `GET /api/v1/topology`
  - 返回：
    ```json
    {
      "zones": [{ "id": "3f-rack", "name": "三楼机房", "sort_order": 1 }],
      "nodes": [{
        "id": "proxy",
        "name": "OpenClash",
        "type": "openclash",
        "model": "Mihomo",
        "zone_id": "3f-rack",
        "parent_id": "pve-1",
        "uplink_port": "eth0",
        "online": true,
        "uptime_sec": 360000,
        "rx_bps": 1250000,
        "tx_bps": 320000,
        "rx_bytes": 53000000000,
        "tx_bytes": 12000000000,
        "poe_w": 0,
        "pinned_interfaces": [{ "name": "ether1", "alias": "WAN1 中国电信", "running": true, "rx_bps": 800000, "tx_bps": 120000, "latency_ms": 12 }]
      }],
      "links": [{ "from_id": "mikrotik", "to_id": "switch", "port": "sfp1", "rx_bps": 1250000, "tx_bps": 320000, "online": true }]
    }
    ```
- `PUT /api/v1/topology`
  - Body：`{ "zones": [...], "placements": [{ "device_id": "...", "zone_id": "...", "parent_id": "...", "uplink_port": "..." }] }`
  - 保存房间列表及设备所属房间、父节点/宿主机嵌套关系（如 `PVE → OpenWrt`）。
- `GET /api/v1/devices/{id}/interface-prefs`
  - 返回：`{ "device_id": "...", "prefs": [{ "name": "ether1", "alias": "WAN1 中国电信", "pinned": true, "hidden": false }] }`
- `PUT /api/v1/devices/{id}/interface-prefs`
  - Body：`{ "prefs": [{ "name": "ether1", "alias": "WAN1 中国电信", "pinned": true, "hidden": false }] }`

<a id="device-config"></a>

### 3.1.1 设备配置与热重载

五个接口都需要 Bearer 令牌。下表为 HTTP 200 响应的 `data`。配置对象只含 `id`、`name`、`type`、`url`、`username`、`insecure_skip_verify`、`enabled` 及三个布尔标识 `has_password`、`has_token`、`has_api_key`。

| 方法 | 路径 | 行为和返回值 |
| --- | --- | --- |
| GET | `/api/v1/devices/config` | 脱敏配置数组，包含停用设备，排除模拟设备 |
| POST | `/api/v1/devices` | 新建设备，返回脱敏配置，启用时立即开始采集 |
| PUT | `/api/v1/devices/{id}` | 替换配置，停止旧任务，按新配置启动，返回脱敏配置 |
| DELETE | `/api/v1/devices/{id}` | 停止采集并删除配置，返回 `{}`，历史指标与告警保留 |
| POST | `/api/v1/devices/{id}/test` | 无需请求体，使用已保存凭据独立试采一次，返回 `{"online":true,"latency_ms":18,"error":""}` |

1. 新建请求示例如下。必填 `id`、`type`、`url`。ID 唯一且为单个路径段。类型同上，URL 使用 HTTP(S) 服务根地址，不带账号密码、查询串或片段。默认 `name=id`、`username=""`、`insecure_skip_verify=false`、`enabled=true`。按设备类型填写 `password`、`token` 或 `api_key`。
2. PUT 必填 `type` 和 `url`。请求体可省略 ID，提供时须与路径一致。三个密钥字段省略或传空字符串时分别沿用旧值，省略 `enabled` 沿用旧状态。其他省略字段恢复默认值。不要回传只读的 `has_*` 字段。
3. 停用设备不参加周期采集，仍可测试连接。测试最长 25 秒，不写指标或触发告警。上游失败仍返回 HTTP 200，`online=false` 且 `error` 包含原因。
4. 请求无效返回 400，令牌错误或缺失返回 401，服务未配置令牌返回 403，设备不存在返回 404，ID 重复或显式 Demo 下尝试保存返回 409，存储失败返回 500。

```json
{"id":"edge","name":"主路由","type":"mikrotik","url":"https://router.example.net","username":"pom","password":"replace-me","enabled":true}
```

#### Arcane 部署与数据来源

将 [Compose 模板](../backend/docker-compose.yml) 和以下 `.env` 放入 Arcane 项目，替换令牌后部署。无需挂载 YAML。容器使用命名卷 `pom_data:/srv/data`，重新部署时保留该卷。凭据以明文存储在 SQLite 中，须限制数据库与备份访问权限。

```dotenv
POM_API_TOKEN=替换为随机长令牌
POM_DEMO=false
POM_DB_PATH=/srv/data/pom.db
POM_LISTEN=:8080
POM_INTERVAL=10s
TZ=Asia/Shanghai
```

真机模式下，YAML 或 `POM_DEVICES` 仅用于导入新 ID。SQLite 保存后续变更，已删除的 ID 不自动重新导入。无 YAML、无初始设备且未指定 `POM_DEMO` 时优先使用数据库设备，空库进入自动 Demo，首次新增设备即切换为真机。显式 `POM_DEMO=true` 只运行模拟设备。

### 3.2 历史时序统计
- `GET /api/v1/metrics/series?device_id=<id>&metric=<name>&range=<1h|24h|7d|30d|1y>`
  - 返回：`{ device_id, metric, range, resolution, unit, points: [{ ts, avg, min, max }] }`
  - 常用 `metric` 命名：
    - 通用：`cpu_pct`, `mem_pct`, `mem_used_bytes`, `mem_total_bytes`, `load_1m`, `uptime_sec`, `temp_c`, `net_rx_bps`, `net_tx_bps`
    - PVE 节点：`pve.node.<node>.cpu_pct`, `pve.node.<node>.mem_pct`
    - TrueNAS 池：`truenas.pool.<pool>.used_pct`
    - MikroTik 接口：`mikrotik.iface.<name>.rx_bps`, `mikrotik.iface.<name>.tx_bps`
    - OpenClash：`openclash.up_bps`, `openclash.down_bps`, `openclash.connections`

### 3.3 PVE（多节点 + VM/LXC 控制）
- `GET /api/v1/pve/{device_id}/cluster`
  - 返回：`{ nodes: [...], resources: [...], storages: [...] }`
  - `node`：`{ name, status, cpu_pct, mem_used, mem_total, disk_used, disk_total, uptime, load_avg }`
  - `resource`：`{ vmid, name, type ("qemu"|"lxc"), node, status, cpu_pct, mem_used, mem_total, net_in, net_out, disk_read, disk_write, uptime }`
- `POST /api/v1/pve/{device_id}/nodes/{node}/{type}/{vmid}/action`
  - Body：`{ "action": "start|stop|shutdown|reboot|suspend|resume" }`

### 3.4 TrueNAS SCALE
- `GET /api/v1/truenas/{device_id}/status`
  - 返回：`{ hostname, version, uptime_sec, cpu_pct, mem_used, mem_total, pools: [...], disks: [...], alerts: [...] }`
  - `pool`：`{ name, status, healthy, used_bytes, total_bytes, used_pct }`
  - `disk`：`{ name, model, serial, size_bytes, temp_c, smart_status }`
  - `alert`：`{ uuid, level, formatted, datetime, dismissed }`
- `POST /api/v1/truenas/{device_id}/alerts/{uuid}/dismiss`

### 3.5 MikroTik（RouterOS v7 REST）
- `GET /api/v1/mikrotik/{device_id}/status`
  - 返回：`{ identity, board_name, version, uptime, cpu_load, mem_used, mem_total, temp_c, interfaces: [...], dhcp_leases: [...] }`
  - `interface`：`{ name, type, running, disabled, rx_bps, tx_bps, rx_bytes, tx_bytes, link_downs }`
- `POST /api/v1/mikrotik/{device_id}/interfaces/{name}/toggle`
  - Body：`{ "disabled": true }`

### 3.6 OpenWrt（`ubus`）
- `GET /api/v1/openwrt/{device_id}/status`
  - 返回：`{ hostname, model, release, uptime_sec, load: [1,5,15], mem_used, mem_total, temp_c, interfaces: [...] }`

### 3.7 OpenClash / Mihomo 控制面板（参考 yacd / metacubexd / zashboard）
- `GET /api/v1/openclash/{device_id}/status`
  - 返回：`{ version, mode, allow_lan, log_level, ipv6, tun_enabled, memory_bytes, up_bps, down_bps, connections_count, upload_total, download_total }`
- `GET /api/v1/openclash/{device_id}/proxies`
  - 返回代理与策略组字典（对齐 Mihomo `/proxies` 结构）
- `PUT /api/v1/openclash/{device_id}/proxies/{group}`
  - Body：`{ "name": "<selected_node>" }` — 切换策略组当前节点
- `POST /api/v1/openclash/{device_id}/proxies/{name}/delay?url=<test_url>&timeout=<ms>`
  - 对单个节点测速并返回 `{ delay_ms }`
- `POST /api/v1/openclash/{device_id}/groups/{group}/delay?url=<test_url>&timeout=<ms>`
  - 对整个策略组批量测速并返回 `{ delays: { node: ms } }`
- `GET /api/v1/openclash/{device_id}/connections`
  - 返回活跃连接列表与上下行总流量（对齐 Mihomo `/connections` 结构）
- `DELETE /api/v1/openclash/{device_id}/connections` — 关闭全部连接
- `DELETE /api/v1/openclash/{device_id}/connections/{id}` — 关闭指定连接
- `GET /api/v1/openclash/{device_id}/rules` — 规则列表
- `GET /api/v1/openclash/{device_id}/providers/proxies` — 订阅 Provider 列表
- `PUT /api/v1/openclash/{device_id}/providers/proxies/{name}` — 更新订阅 Provider
- `GET /api/v1/openclash/{device_id}/providers/rules` — 规则 Provider 列表
- `PUT /api/v1/openclash/{device_id}/providers/rules/{name}` — 更新规则 Provider
- `PATCH /api/v1/openclash/{device_id}/config`
  - Body：支持 `{ mode, log-level, allow-lan, ipv6, tun }` — 对齐 Mihomo `PATCH /configs`
- `POST /api/v1/openclash/{device_id}/reload` — 重载配置
- `POST /api/v1/openclash/{device_id}/flush-fakeip` — 清空 FakeIP 缓存
- `POST /api/v1/openclash/{device_id}/flush-dns` — 清空 DNS 缓存

### 3.8 告警
- `GET /api/v1/alerts?limit=50` — 历史告警事件列表
- `POST /api/v1/alerts/test` — 发送一条测试通知验证推送通道

## 4. WebSocket 实时通道

- `GET /ws/stream`（支持 `?channels=overview,traffic,logs&device_id=<id>`）
- 服务端推送 JSON 事件：
  ```json
  { "channel": "overview|traffic|logs", "device_id": "...", "ts": "...", "payload": { ... } }
  ```
  - `overview`：每 3s 推送一次轻量总览快照
  - `traffic`：每秒推送 OpenClash / 网卡实时上下行速率
  - `logs`：透传 OpenClash 实时日志流（`type`, `payload`）
