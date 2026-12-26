package dev.pom.ui

import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.foundation.background
import androidx.compose.ui.graphics.Color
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
    Box(Modifier.padding(horizontal = LocalPomStyle.current.padding)) {
        Choices(devices.map { it.id }, device.id) { choice = it }
    }
    key(device.id) {
        CompositionLocalProvider(LocalSampleTime provides device.lastSeen) { screen(device.id) }
    }
}

@Composable private fun RowScope.Kpi(title: String, value: String, color: Color, icon: ImageVector, detail: String) {
    val s = LocalPomStyle.current
    Surface(Modifier.weight(1f), shape = s.shape, color = s.card, border = s.outline) {
        Column(Modifier.padding(s.padding), verticalArrangement = Arrangement.spacedBy(s.gap * .5f)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(icon, null, Modifier.size(24.dp).background(s.inset, s.inner).padding(4.dp), tint = color)
                Spacer(Modifier.width(6.dp))
                Text(title, style = MaterialTheme.typography.labelLarge, color = s.muted)
            }
            Figure(value, color)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(6.dp).background(color, androidx.compose.foundation.shape.CircleShape))
                Spacer(Modifier.width(6.dp))
                Text(detail, style = MaterialTheme.typography.labelMedium, color = s.muted)
            }
        }
    }
}

@Composable fun OverviewScreen(data: Overview, open: (Device) -> Unit) {
    val s = data.summary
    val style = LocalPomStyle.current
    val c = LocalConsole.current
    val ids = data.devices.filter { it.type == "openclash" }.map { it.id }
    var id by remember(ids) { mutableStateOf(ids.firstOrNull()) }
    var samples by remember(id) { mutableStateOf(emptyList<Sample<Traffic>>()) }
    LaunchedEffect(id) {
        c.ws.traffic.filter { it.id == id }.collect { samples = (samples + it).takeLast(90) }
    }
    Page {
        item {
            Row(horizontalArrangement = Arrangement.spacedBy(style.gap)) {
                Kpi("在线设备", "${s.devicesOnline}/${s.devicesTotal}",
                    if (s.devicesOnline == s.devicesTotal) successColor() else warningColor(),
                    Icons.Default.CheckCircle, "共 ${s.devicesTotal} 台设备")
                Kpi("活跃告警", s.alertsCount.toString(), if (s.alertsCount == 0) successColor() else style.danger,
                    Icons.Default.Warning, if (s.alertsCount == 0) "暂无告警" else "待处理")
            }
        }
        item {
            Row(horizontalArrangement = Arrangement.spacedBy(style.gap)) {
                Kpi("PVE 节点", s.nodesTotal.toString(), style.accent, Icons.Default.Home, "集群节点总数")
                Kpi("VM / LXC", "${s.vmTotal}/${s.lxcTotal}", style.upload,
                    Icons.Default.Share, "虚拟机 / 容器")
            }
        }
        if (data.devices.any { it.type == "truenas" }) item {
            Badge(if (s.truenasHealthy) "TrueNAS 健康" else "TrueNAS 异常", s.truenasHealthy)
        }
        if (ids.isNotEmpty()) item {
            Panel("OpenClash   ·   ${s.openclashMode.uppercase()}") {
                RatePair(s.openclashDownBps, s.openclashUpBps)
                if (ids.size > 1) Choices(ids, id.orEmpty()) { id = it }
                val series = samples
                key(id) { Chart(series.map { val v = it.value.down ?: 0.0; Point(it.ts, v, v, v) }, "B/s", series.map { it.value.up ?: 0.0 }) }
            }
        }
        item { Text("设备一览  ·  ${data.devices.size}", style = MaterialTheme.typography.titleMedium) }
        items(data.devices, key = { it.id }) { d ->
            Surface(onClick = { open(d) }, modifier = Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
                color = MaterialTheme.colorScheme.surfaceContainer, border = style.outline) {
                Row(Modifier.padding(style.padding), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Column(Modifier.weight(1f)) {
                        Text(d.name, style = MaterialTheme.typography.titleSmall)
                        Pill(d.type.uppercase(), style.muted)
                        if (d.error.isNotBlank()) Text(d.error, color = style.danger, style = MaterialTheme.typography.bodySmall)
                    }
                    if (d.online) Latency(d.latencyMs, zeroIsTimeout = false)
                    Badge(if (d.online) "在线" else "离线", d.online)
                }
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

@Composable fun SettingsScreen(config: Settings, saved: Boolean, warning: String, appearance: Appearance, choose: (StylePreset) -> Unit,
                               change: (Appearance) -> Unit, save: suspend (Settings) -> Unit) {
    val c = LocalConsole.current
    var address by remember { mutableStateOf(config.address) }
    var token by remember { mutableStateOf(config.token) }
    Page {
        item { StylePicker(appearance, choose, change) }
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
