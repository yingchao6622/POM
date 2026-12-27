package dev.pom.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.pom.data.*
import dev.pom.ui.components.*

@OptIn(ExperimentalLayoutApi::class)
@Composable fun DeviceCard(d: Device, h: Host?, children: Int, click: () -> Unit) {
    val s = LocalPomStyle.current
    val weights = h?.pins.orEmpty().map { it.rxBps + it.txBps }.filter { it > 0 }
    val colors = listOf(s.download, s.upload, Color(0xFFA78BFA), s.warning, Color(0xFFFB7185))
    Surface(onClick = click, shape = s.shape, color = s.card, border = s.outline) {
        Column(Modifier.fillMaxWidth().padding(s.padding), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                DeviceGlyph(d.type, d.online)
                Column(Modifier.weight(1f)) {
                    Text(d.name.ifBlank { d.id }, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleMedium)
                    Text(h?.model?.ifBlank { null } ?: d.type.uppercase(), color = s.muted,
                        style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Column(horizontalAlignment = Alignment.End) {
                    if (d.online) {
                        Latency(d.latencyMs, false)
                        h?.uptime?.let { time ->
                            Text("${time / 86400} 天 ${time / 3600 % 24} 时", color = s.muted, style = MaterialTheme.typography.labelSmall)
                        }
                    } else Text("离线", color = s.danger, style = MaterialTheme.typography.labelMedium)
                }
            }
            if (h != null) FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(if (h.pins.isNotEmpty()) "${h.pins.size} 上联" else "$children 下联",
                    style = MaterialTheme.typography.labelMedium, color = s.muted)
                Text("↓ ${rate(h.rx)}", color = s.download, style = MaterialTheme.typography.labelMedium)
                Text("↑ ${rate(h.tx)}", color = s.upload, style = MaterialTheme.typography.labelMedium)
            }
            if (d.error.isNotBlank()) Text(d.error, color = s.danger, style = MaterialTheme.typography.bodySmall)
            if (weights.isNotEmpty()) Row(Modifier.fillMaxWidth().height(4.dp).clip(CircleShape)) {
                weights.forEachIndexed { i, value ->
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
    val devicesById = all.associateBy { it.id }
    val current = all.find { it.id == selected && it.type in networkTypes }
    if (current != null) {
        BackHandler { clear() }
        TextButton(clear) { Text("‹  返回网络  /  ${current.name}", maxLines = 1, overflow = TextOverflow.Ellipsis) }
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
                    val links = topology?.links.orEmpty().associateBy { it.from to it.to }
                    items(hosts.branches(), key = { "path/${it.host.id}" }) { branch ->
                        val h = branch.host
                        PathNode(branch, links[h.parent to h.id]) { open(devicesById.getValue(h.id)) }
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
                            Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(s.gap)) {
                                row.forEach { h ->
                                    Box(Modifier.weight(1f)) { RoomTile(h) { open(devicesById.getValue(h.id)) } }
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
    var showAll by remember(id) { mutableStateOf(expanded) }
    var edit by remember(id) { mutableStateOf(startEditing) }
    val prefs = portPreferences(id)
    val prefsByName = prefs.orEmpty().associateBy { it.name }
    val shown = if (showAll) ports else featured(ports, prefs.orEmpty(), uplink)
    Panel(title) {
        PortControls(ports.size, showAll, prefs != null, {
            showAll = !showAll
            if (!showAll) collapse()
        }) { edit = true }
        if (shown.isEmpty()) Text("暂无接口", style = MaterialTheme.typography.bodySmall)
        shown.forEach { PortRow(it.withAlias(prefsByName)) }
    }
    if (edit && prefs != null) PreferenceEditor(id, ports, prefs) {
        edit = false
        if (!showAll) collapse()
    }
}

@Composable internal fun PortControls(count: Int, all: Boolean, ready: Boolean, toggle: () -> Unit, edit: () -> Unit) {
    val s = LocalPomStyle.current
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween) {
        TextButton(toggle, contentPadding = PaddingValues(horizontal = 6.dp)) {
            Text(if (all) "收起 · 精选" else "全部接口 ($count)")
        }
        TextButton(edit, enabled = ready, contentPadding = PaddingValues(horizontal = 6.dp)) {
            Text("精选 / 别名", color = if (ready) s.accent else s.muted)
        }
    }
}

@Composable internal fun portPreferences(id: String): List<Pref>? {
    val c = LocalConsole.current
    var prefs by remember(id) { mutableStateOf<List<Pref>?>(null) }
    var error by remember(id) { mutableStateOf("") }
    LaunchedEffect(id, c.refresh) {
        try {
            prefs = c.api.preferences(id)
            error = ""
        } catch (e: kotlinx.coroutines.CancellationException) { throw e }
        catch (e: Exception) { error = e.message ?: "无法读取接口偏好" }
    }
    if (error.isNotEmpty()) Text(error, color = LocalPomStyle.current.warning, modifier = Modifier.padding(horizontal = 14.dp))
    return prefs
}

@OptIn(ExperimentalLayoutApi::class)
@Composable internal fun PortRow(port: Interface, compact: Boolean = false, divider: Boolean = true) {
    val s = LocalPomStyle.current
    val up = port.up
    if (divider) HorizontalDivider(color = s.border)
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
        Box(Modifier.size(8.dp).background(if (up) s.success else s.muted.copy(.48f), CircleShape))
        Text(if (port.alias.isBlank()) port.name else "${port.alias} · ${port.name}", Modifier.weight(1f),
            style = MaterialTheme.typography.titleSmall)
        Text(if (up) "UP" else "DOWN", color = if (up) s.success else s.muted, style = MaterialTheme.typography.labelSmall)
        port.latency?.let { Text("${number(it)} ms", style = MaterialTheme.typography.labelSmall) }
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text("↓ ${rate(port.rxBps)}", color = s.download, style = MaterialTheme.typography.labelMedium)
        Text("↑ ${rate(port.txBps)}", color = s.upload, style = MaterialTheme.typography.labelMedium)
        port.poe?.let { Text("PoE  ${number(it)} W", color = s.warning, style = MaterialTheme.typography.labelMedium) }
    }
    if (!compact) {
        val detail = buildList {
            if (port.speed > 0) add("${port.speed.toLong()} Mbps")
            if (port.type.isNotBlank() && port.type.toIntOrNull() == null) add(port.type)
            add("收 ${bytes(port.rxBytes)}  发 ${bytes(port.txBytes)}")
            if (port.linkDowns > 0) add("断链 ${port.linkDowns}")
        }
        Text(detail.joinToString(" · "), color = s.muted, style = MaterialTheme.typography.bodySmall)
    }
}
