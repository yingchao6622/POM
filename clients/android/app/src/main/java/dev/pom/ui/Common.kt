package dev.pom.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import dev.pom.core.*
import dev.pom.data.*
import dev.pom.ui.components.*
import kotlinx.coroutines.flow.filter

@Composable fun DevicePicker(devices: List<Device>, initial: String, screen: @Composable (String) -> Unit) {
    var choice by remember(initial) { mutableStateOf(initial) }
    val device = devices.find { it.id == choice } ?: devices.firstOrNull()
    if (device == null) { Text("暂无设备", Modifier.padding(16.dp)); return }
    Box(Modifier.padding(horizontal = 16.dp)) {
        Choices(devices.map { it.id }, device.id) { choice = it }
    }
    key(device.id) {
        CompositionLocalProvider(LocalSampleTime provides device.lastSeen) { screen(device.id) }
    }
}

@Composable fun OverviewScreen(data: Overview, open: (Device) -> Unit) {
    val s = data.summary
    val c = LocalConsole.current
    val ids = data.devices.filter { it.type == "openclash" }.map { it.id }
    var id by remember(ids) { mutableStateOf(ids.firstOrNull()) }
    var samples by remember(id) { mutableStateOf(emptyList<Sample<Traffic>>()) }
    LaunchedEffect(id) {
        c.ws.traffic.filter { it.id == id }.collect { samples = (samples + it).takeLast(90) }
    }
    Page {
        item {
            Panel("基础设施  /  在线") {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    CircularProgressIndicator(progress = { s.devicesOnline.toFloat() / s.devicesTotal.coerceAtLeast(1) })
                    Text("${s.devicesOnline} / ${s.devicesTotal}", style = MaterialTheme.typography.headlineMedium)
                    Badge("${s.alertsCount} 告警", s.alertsCount == 0)
                }
                Text("PVE   ${s.nodesTotal} 节点   ·   ${s.vmTotal} VM   ·   ${s.lxcTotal} LXC")
                if (data.devices.any { it.type == "truenas" }) Badge(if (s.truenasHealthy) "TrueNAS 健康" else "TrueNAS 异常", s.truenasHealthy)
            }
        }
        item {
            Panel("OpenClash   /   ${s.openclashMode}") {
                Text("合计 ↓ ${rate(s.openclashDownBps)}    ↑ ${rate(s.openclashUpBps)}")
                if (ids.size > 1) Choices(ids, id.orEmpty()) { id = it }
                val series = samples
                Chart(series.map { val v = it.value.down ?: 0.0; Point(it.ts, v, v, v) }, "B/s", series.map { it.value.up ?: 0.0 })
            }
        }
        items(data.devices, key = { it.id }) { d ->
            FilledTonalButton({ open(d) }, Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large) {
                Column(Modifier.weight(1f)) {
                    Text(d.name)
                    Text(d.type, style = MaterialTheme.typography.labelSmall)
                    if (d.error.isNotBlank()) Text(d.error)
                }
                if (d.online) Latency(d.latencyMs, zeroIsTimeout = false)
                Badge(if (d.online) "在线" else "离线", d.online)
            }
        }
        item { AlertHistory(4, s.alertsCount) }
    }
}

@Composable private fun AlertHistory(limit: Int, count: Int = 0) {
    Panel(if (limit == 4) "最近告警" else "告警历史") {
        Load(count, fetch = { alerts(limit) }) { events ->
            if (events.isEmpty()) Text("暂无告警")
            events.forEach {
                Text("${time(it.timestamp)}  ·  ${it.deviceId}  ·  ${it.level}", style = MaterialTheme.typography.labelMedium)
                Text(it.message)
                HorizontalDivider()
            }
        }
    }
}

@Composable fun SettingsScreen(config: Settings, saved: Boolean, warning: String, theme: String,
                               change: (String) -> Unit, save: suspend (Settings) -> Unit) {
    val c = LocalConsole.current
    var address by remember { mutableStateOf(config.address) }
    var token by remember { mutableStateOf(config.token) }
    Page {
        item {
            Panel("后端连接") {
                if (warning.isNotEmpty()) Text(warning)
                OutlinedTextField(address, { if (address != it) token = ""; address = it },
                    Modifier.fillMaxWidth(), label = { Text("服务根地址") }, singleLine = true)
                OutlinedTextField(token, { token = it }, Modifier.fillMaxWidth(), label = { Text("API Token（可选）") },
                    singleLine = true, visualTransformation = PasswordVisualTransformation())
                if (address.startsWith("http:", true)) Text("HTTP 仅限可信内网调试，生产请用 HTTPS", color = MaterialTheme.colorScheme.error)
                Strip {
                    OutlinedButton({ c.run("鉴权与连接正常") { ApiClient(address.trim(), token.trim()).overview() } }) { Text("测试连接") }
                    Button({ c.run {
                        val value = Settings(address.trim(), token.trim())
                        ApiClient(value.address, value.token).request(listOf("api"))
                        save(value)
                    } }) { Text("加密保存") }
                }
            }
        }
        item { Panel("外观") { Choices(listOf("跟随系统", "深色", "浅色"), theme, change) } }
        if (saved) {
            item { OutlinedButton({ c.run("测试通知已提交") { notifyTest() } }) { Text("向已保存的后端发送测试通知") } }
            item { AlertHistory(50) }
        }
    }
}

@Composable fun MetricsScreen(devices: List<Device>) {
    DevicePicker(devices, "") { id ->
        val type = devices.first { it.id == id }.type
        val common = listOf("mem_pct", "mem_used_bytes", "mem_total_bytes")
        val metrics = when (type) {
            "openclash" -> listOf("openclash.down_bps", "openclash.up_bps", "openclash.connections", "mem_used_bytes")
            "mikrotik" -> listOf("net_rx_bps", "net_tx_bps", "cpu_pct", "temp_c") + common
            "openwrt" -> listOf("net_rx_bps", "net_tx_bps", "load_1m", "uptime_sec", "temp_c") + common
            else -> listOf("cpu_pct", "disk_pct", "uptime_sec") + common + if (type == "pve") listOf("load_1m") else emptyList()
        }
        var extra by remember { mutableStateOf("") }
        var input by remember { mutableStateOf("") }
        Page {
            item { HistoryPanel(id, if (extra.isBlank()) metrics else listOf(extra) + metrics) }
            item { Panel("自定义指标") {
                OutlinedTextField(input, { input = it }, label = { Text("节点、池或接口指标名") }, singleLine = true)
                Button({ extra = input.trim() }) { Text("查询") }
            } }
        }
    }
}
