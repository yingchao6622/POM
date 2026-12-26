package dev.pom.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.pom.data.*
import dev.pom.ui.components.*

@Composable private fun Dot(up: Boolean) {
    val s = LocalPomStyle.current
    Box(Modifier.size(9.dp).background(if (up) s.success else s.danger, CircleShape))
}

@Composable private fun Speeds(rx: Double, tx: Double) {
    val s = LocalPomStyle.current
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Text("↓ ${rate(rx)}", color = s.download, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.labelMedium)
        Text("↑ ${rate(tx)}", color = s.upload, fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.labelMedium)
    }
}

@Composable fun DeviceCard(d: Device, h: Host?, children: Int, click: () -> Unit) {
    val s = LocalPomStyle.current
    val weights = h?.pins.orEmpty().map { it.rxBps + it.txBps }.filter { it > 0 }
    val colors = listOf(s.download, s.upload, Color(0xFFA78BFA), s.warning, Color(0xFFFB7185))
    Surface(onClick = click, shape = s.shape, color = s.card, border = s.outline) {
        Column(Modifier.fillMaxWidth().padding(s.padding), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                Box(Modifier.size(36.dp).background(s.selected, s.inner), contentAlignment = Alignment.Center) {
                    Icon(when (d.type) {
                        "openclash" -> Icons.Default.Star
                        "pve" -> Icons.Default.Home
                        "truenas" -> Icons.Default.Info
                        else -> Icons.Default.Share
                    }, null, tint = s.accent, modifier = Modifier.size(19.dp))
                }
                Column(Modifier.weight(1f)) {
                    Text(d.name.ifBlank { d.id }, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleMedium)
                    Text(h?.model?.ifBlank { null } ?: d.type.uppercase(), color = s.muted,
                        style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                val time = h?.uptime
                Text(when {
                    !d.online -> "离线"
                    time != null -> "已运行 ${time / 86400} 天 ${time / 3600 % 24} 小时"
                    else -> "${d.latencyMs} ms"
                }, color = s.muted, style = MaterialTheme.typography.labelSmall)
                Dot(d.online)
            }
            Strip {
                Text(when {
                    h == null -> d.type.uppercase()
                    h.pins.isNotEmpty() -> "${h.pins.size} 上联"
                    else -> "$children 下联"
                },
                    style = MaterialTheme.typography.labelMedium, color = s.muted)
                if (h != null) Speeds(h.rx, h.tx)
                if (d.online && h?.uptime != null) Latency(d.latencyMs, false)
            }
            if (d.error.isNotBlank()) Text(d.error, color = s.danger, style = MaterialTheme.typography.bodySmall)
            Row(Modifier.fillMaxWidth().height(5.dp).clip(CircleShape)) {
                if (weights.isEmpty()) Box(Modifier.fillMaxSize().background(if (d.online) s.success else s.danger))
                else weights.forEachIndexed { i, value ->
                    Box(Modifier.weight(value.toFloat()).fillMaxHeight().background(colors[i % colors.size]))
                }
            }
        }
    }
}

private val networkTypes = setOf("snmp", "mikrotik", "openwrt")

@Composable fun NetworkHub(devices: List<Device>, topology: Topology?, problem: String, selected: String,
                           clear: () -> Unit, open: (Device) -> Unit) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var edit by remember { mutableStateOf(false) }
    val s = LocalPomStyle.current
    val hosts = topology?.nodes.orEmpty()
    val all = (devices + hosts.map { Device(it.id, it.name, it.type, it.online) }).distinctBy { it.id }
    val current = all.find { it.id == selected && it.type in networkTypes }
    if (current != null) {
        BackHandler { clear() }
        TextButton(clear) { Text("‹  返回网络  /  ${current.name}") }
        CompositionLocalProvider(LocalSampleTime provides current.lastSeen) {
            key(current.id) { NetworkDetail(current) }
        }
        return
    }
    TabRow(tab, containerColor = Color.Transparent, contentColor = s.accent) {
        listOf("网络流", "房间", "设备列表").forEachIndexed { i, title ->
            Tab(tab == i, { tab = i }, text = { Text(title) }, unselectedContentColor = s.muted)
        }
    }
    if (edit && topology != null) LayoutEditor(topology) { edit = false }
    BoxWithConstraints {
        val columns = if (maxWidth >= 510.dp) 3 else 2
        Page {
            item {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(listOf("精选上联", "房间分组", "全部设备")[tab], Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                    FilledTonalButton({ edit = true }, enabled = topology != null) { Text("编排拓扑") }
                }
                if (problem.isNotEmpty()) Text("拓扑暂不可用 · $problem", color = s.warning)
                else if (topology == null) LinearProgressIndicator(Modifier.fillMaxWidth())
            }
            when (tab) {
                0 -> {
                    items(hosts.filter { it.type in networkTypes || it.pins.isNotEmpty() }, key = { "wan/${it.id}" }) { h ->
                        val d = all.first { it.id == h.id }
                        CompositionLocalProvider(LocalSampleTime provides d.lastSeen) {
                            FlowPorts(h, d.latencyMs)
                        }
                    }
                    item { Text("流量路径", style = MaterialTheme.typography.titleMedium) }
                    items(hosts.tree(), key = { "path/${it.first.id}" }) { (h, depth) ->
                        val link = topology?.links?.find { it.to == h.id && it.from == h.parent }
                        val d = all.first { it.id == h.id }
                        Column(Modifier.padding(start = (depth.coerceAtMost(6) * 13).dp)) {
                            if (depth > 0) {
                                val ink = if (link?.online == false) s.danger else s.accent
                                Box(Modifier.drawBehind {
                                    val joint = Offset(3.dp.toPx(), size.height / 2)
                                    drawLine(ink, Offset(joint.x, -s.gap.toPx()), joint, 1.dp.toPx())
                                    drawLine(ink, joint, Offset(14.dp.toPx(), joint.y), 1.dp.toPx())
                                    drawCircle(ink, 2.dp.toPx(), joint)
                                }.padding(start = 19.dp, bottom = 5.dp)) {
                                    Strip {
                                        Text(link?.port?.ifBlank { null } ?: h.port.ifBlank { "上联" },
                                            color = ink, style = MaterialTheme.typography.labelMedium)
                                        Speeds(link?.rx ?: h.rx, link?.tx ?: h.tx)
                                    }
                                }
                            }
                            Tile(h) { open(d) }
                        }
                    }
                }
                1 -> {
                    val rooms = topology?.zones.orEmpty().sortedBy { it.order }
                    val groups = hosts.groupBy { h -> rooms.find { it.id == h.zone }?.id.orEmpty() }
                    for (room in rooms + Zone("", "未分组")) {
                        val members = groups[room.id].orEmpty()
                        if (room.id.isEmpty() && members.isEmpty()) continue
                        item { Text("${room.name}   ·   ${members.size}", style = MaterialTheme.typography.titleMedium) }
                        items(members.chunked(columns)) { row ->
                            Row(horizontalArrangement = Arrangement.spacedBy(s.gap)) {
                                row.forEach { h ->
                                    Box(Modifier.weight(1f)) { Tile(h) { open(all.first { it.id == h.id }) } }
                                }
                                repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                            }
                        }
                    }
                }
                else -> items(all, key = { it.id }) { d ->
                    DeviceCard(d, hosts.find { it.id == d.id }, hosts.count { it.parent == d.id }) { open(d) }
                }
            }
        }
    }
}

@Composable private fun Tile(h: Host, click: () -> Unit) {
    val s = LocalPomStyle.current
    Surface(onClick = click, shape = s.shape, border = s.outline, color = s.card) {
        Column(Modifier.fillMaxWidth().padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(h.name.ifBlank { h.id }, Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis,
                    style = MaterialTheme.typography.titleSmall)
                Dot(h.online)
            }
            Text(listOf(h.ip, h.model.ifBlank { h.type.uppercase() }).filter { it.isNotBlank() }.joinToString(" · "),
                color = s.muted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
            Text(if (h.poe > 0) "⚡ ${number(h.poe)} W" else "累计 ${bytes(h.received + h.sent)}",
                color = s.accent, style = MaterialTheme.typography.labelMedium)
        }
    }
}

@Composable private fun FlowPorts(h: Host, latency: Long) {
    var expand by remember(h.id) { mutableStateOf(false) }
    var editing by remember(h.id) { mutableStateOf(false) }
    if (!expand && !editing && h.pins.isNotEmpty()) {
        Panel(h.name) {
            h.pins.forEach { PortRow(it, compact = true) }
            Strip {
                TextButton({ expand = true }) { Text("全部接口") }
                TextButton({ editing = true }) { Text("接口精选/别名") }
            }
        }
    } else Load(h.id, live = true, fetch = {
        when (h.type) {
            "mikrotik" -> router(h.id).interfaces
            "openwrt" -> wrt(h.id).interfaces
            "snmp" -> switchStatus(h.id).interfaces
            else -> h.pins
        }
    }) { ports ->
        Ports(h.id, h.name, ports.map { port ->
            val pin = h.pins.find { it.name == port.name }
            port.copy(latency = pin?.latency ?: port.latency ?: latency.toDouble())
        }, h.port, expand, editing) { expand = false; editing = false }
    }
}

@Composable fun Ports(id: String, title: String, ports: List<Interface>, uplink: String = "", expanded: Boolean = false,
                      startEditing: Boolean = false, collapse: () -> Unit = {}) {
    val c = LocalConsole.current
    var prefs by remember(id) { mutableStateOf<List<Pref>?>(null) }
    var error by remember(id) { mutableStateOf("") }
    var showAll by remember(id) { mutableStateOf(expanded) }
    var edit by remember(id) { mutableStateOf(startEditing) }
    LaunchedEffect(id, c.refresh) {
        try {
            prefs = c.api.preferences(id)
            error = ""
        } catch (e: kotlinx.coroutines.CancellationException) { throw e }
        catch (e: Exception) { error = e.message ?: "无法读取接口偏好" }
    }
    val prefsByName = prefs.orEmpty().associateBy { it.name }
    val shown = if (showAll) ports else featured(ports, prefs.orEmpty(), uplink)
    Panel(title) {
        Strip {
            TextButton({ showAll = !showAll; if (!showAll) collapse() }) { Text(if (showAll) "收起 · 精选" else "全部接口 (${ports.size})") }
            TextButton({ edit = true }, enabled = prefs != null) { Text("接口精选/别名") }
        }
        if (error.isNotEmpty()) Text(error, color = LocalPomStyle.current.warning)
        if (shown.isEmpty()) Text("暂无接口", style = MaterialTheme.typography.bodySmall)
        shown.forEach { port ->
            val alias = prefsByName[port.name]?.alias.orEmpty()
            PortRow(port.copy(alias = alias.ifBlank { port.alias }))
        }
    }
    if (edit && prefs != null) PreferenceEditor(id, ports, prefs.orEmpty()) {
        edit = false
        if (!showAll) collapse()
    }
}

@Composable private fun PortRow(port: Interface, compact: Boolean = false) {
    val s = LocalPomStyle.current
    val up = port.running && !port.disabled
    HorizontalDivider(color = s.border)
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
        Dot(up)
        Text(if (port.alias.isBlank()) port.name else "${port.alias} · ${port.name}", Modifier.weight(1f),
            style = MaterialTheme.typography.titleSmall)
        Text(if (up) "UP" else "DOWN", color = if (up) s.success else s.muted, style = MaterialTheme.typography.labelSmall)
        port.latency?.let { Text("${number(it)} ms", style = MaterialTheme.typography.labelSmall) }
    }
    Strip {
        Speeds(port.rxBps, port.txBps)
        port.poe?.let { Text("⚡ ${number(it)} W", color = s.accent, style = MaterialTheme.typography.labelMedium) }
    }
    if (!compact) Strip {
        val detail = buildList {
            if (port.speed > 0) add("${port.speed.toLong()} Mbps")
            if (port.type.isNotBlank()) add(port.type)
            add("收 ${bytes(port.rxBytes)}  发 ${bytes(port.txBytes)}")
            if (port.linkDowns > 0) add("断链 ${port.linkDowns}")
        }
        Text(detail.joinToString(" · "), color = s.muted, style = MaterialTheme.typography.bodySmall)
    }
}
