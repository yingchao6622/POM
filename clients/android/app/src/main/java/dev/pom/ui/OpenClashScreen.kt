package dev.pom.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.dp
import dev.pom.core.Sample
import dev.pom.data.*
import dev.pom.ui.components.*
import kotlinx.coroutines.flow.filter

@Composable fun OpenClashScreen(id: String) {
    val tabs = listOf("策略", "连接", "规则", "订阅", "配置", "日志")
    var tab by remember { mutableStateOf(tabs.first()) }
    var logs by remember { mutableStateOf(emptyList<Sample<LogLine>>()) }
    val c = LocalConsole.current
    LaunchedEffect(id) {
        c.ws.logs.filter { it.id == id }.collect { logs = listOf(it) + logs.take(299) }
    }
    Box(Modifier.padding(horizontal = 16.dp)) { Choices(tabs, tab) { tab = it } }
    when (tab) {
        "策略" -> Strategies(id)
        "连接" -> ActiveConnections(id)
        "规则" -> RuleList(id)
        "订阅" -> Subscriptions(id)
        "配置" -> Load(id, live = true, fetch = { clash(id) }) { Configuration(id, it) }
        "日志" -> Page {
            item { TextButton({ logs = emptyList() }) { Text("清空本地日志 · ${logs.size} / 300") } }
            if (logs.isEmpty()) item { Text("等待实时日志…") }
            items(logs) { line ->
                Text("${time(line.ts)}  [${line.value.type}]  ${line.value.payload}", style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

@Composable private fun ClashStatus(id: String) {
    val c = LocalConsole.current
    var traffic by remember(id) { mutableStateOf<Traffic?>(null) }
    LaunchedEffect(id) {
        c.ws.traffic.filter { it.id == id }.collect { traffic = it.value }
    }
    Load(id, live = true, fetch = { clash(id) }) { status ->
        val modes = mapOf("rule" to "规则", "global" to "全局", "direct" to "直连")
        Surface(shape = MaterialTheme.shapes.large, color = MaterialTheme.colorScheme.surfaceContainer,
            border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)) {
            Column(Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)) {
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                    modes.keys.forEachIndexed { i, mode ->
                        SegmentedButton(selected = status.mode.equals(mode, true),
                            onClick = { c.run("模式已切换") { config(id, Config(mode = mode)) } },
                            enabled = !c.busy, shape = SegmentedButtonDefaults.itemShape(i, modes.size)) {
                            Text(modes.getValue(mode))
                        }
                    }
                }
                Row {
                    Text("↓ ${rate(traffic?.down ?: status.downBps)}", Modifier.weight(1f),
                        color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.titleMedium)
                    Text("↑ ${rate(traffic?.up ?: status.upBps)}", Modifier.weight(1f),
                        color = MaterialTheme.colorScheme.tertiary, style = MaterialTheme.typography.titleMedium)
                }
                HorizontalDivider()
                Strip {
                    Text("${status.connectionsCount} 连接", style = MaterialTheme.typography.labelLarge)
                    Text("内存 ${bytes(status.memoryBytes)}", style = MaterialTheme.typography.labelLarge)
                    Text(status.version, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

@Composable private fun Strategies(id: String) {
    val c = LocalConsole.current
    var group by remember { mutableStateOf("") }
    var delays by remember { mutableStateOf(emptyMap<String, Int>()) }
    var testing by remember { mutableStateOf<String?>(null) }
    val feedback = remember { mutableStateMapOf<String, String>() }
    val columns = (LocalConfiguration.current.screenWidthDp / 165).coerceIn(2, 5)
    Load(id, fetch = { proxies(id) }) { proxies ->
        val groups = proxies.filterValues { it.all.isNotEmpty() }
        val name = group.takeIf { it in groups } ?: groups.keys.firstOrNull().orEmpty()
        val current = groups[name]
        val nodes = current?.all ?: proxies.keys.toList()
        Page {
            item { ClashStatus(id) }
            if (current != null) item {
                Panel("策略组  ·  ${nodes.size} 个节点") {
                    Choices(groups.keys.toList(), name) { group = it }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(current.type, style = MaterialTheme.typography.labelMedium)
                            Text(current.now.ifBlank { "未选择" }, style = MaterialTheme.typography.titleSmall)
                        }
                        OutlinedButton({
                            c.run("整组测速完成") {
                                testing = name
                                feedback.remove(name)
                                try {
                                    val result = delayGroup(id, name)
                                    delays = delays + result
                                    feedback[name] = "已测 ${result.size} 个 · 可用 ${result.values.count { it > 0 }} 个"
                                } finally {
                                    testing = null
                                    if (name !in feedback) feedback[name] = "测速失败，请重试"
                                }
                            }
                        }, enabled = !c.busy) { Text(if (testing == name) "测速中…" else "整组测速") }
                    }
                    if (testing == name) LinearProgressIndicator(Modifier.fillMaxWidth())
                    feedback[name]?.let { Text(it, style = MaterialTheme.typography.labelMedium) }
                }
            }
            items(nodes.chunked(columns)) { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    row.forEach { node ->
                        val proxy = proxies[node]
                        val ms = delays[node] ?: proxy?.history?.lastOrNull()?.delay
                        val selected = current?.now == node
                        val colors = MaterialTheme.colorScheme
                        Card(onClick = { c.run { select(id, name, node) } }, modifier = Modifier.weight(1f),
                            enabled = current != null && !c.busy,
                            border = if (selected) BorderStroke(2.dp, colors.primary) else BorderStroke(1.dp, colors.outlineVariant),
                            colors = CardDefaults.cardColors(containerColor = if (selected)
                                MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainer)) {
                            Column(Modifier.padding(12.dp)) {
                                Text(node, style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
                                if (selected) Text("✓ 已选中", color = colors.primary, style = MaterialTheme.typography.labelMedium)
                                Text(proxy?.type.orEmpty(), style = MaterialTheme.typography.labelSmall)
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Box(Modifier.weight(1f)) { Latency(ms?.toLong()) }
                                    TextButton({ c.run("测速完成") { delays = delays + (node to delayNode(id, node)) } },
                                        enabled = !c.busy, contentPadding = PaddingValues(4.dp), modifier = Modifier.width(48.dp)) { Text("测速") }
                                }
                            }
                        }
                    }
                    repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
}

@Composable private fun ActiveConnections(id: String) {
    val c = LocalConsole.current
    var query by remember { mutableStateOf("") }
    var sort by remember { mutableStateOf("默认") }
    Load(id, live = true, fetch = { connections(id) }) { active ->
        val matches = active.connections.filter {
            val m = it.metadata
            "${m.host} ${m.destinationIP} ${m.sourceIP} ${it.rule} ${it.chains}".contains(query, true)
        }
        val shown = when (sort) {
            "下载 ↓" -> matches.sortedByDescending { it.download }
            "上传 ↓" -> matches.sortedByDescending { it.upload }
            "域名" -> matches.sortedBy { it.metadata.host.ifBlank { it.metadata.destinationIP } }
            else -> matches
        }
        Page {
            item {
                Panel("${shown.size} / ${active.connections.size} 连接") {
                    Text("↓ ${bytes(active.downloadTotal)}    ↑ ${bytes(active.uploadTotal)}")
                    OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), label = { Text("域名 / IP / 规则 / 代理") }, singleLine = true)
                    Choices(listOf("默认", "下载 ↓", "上传 ↓", "域名"), sort) { sort = it }
                    Confirm("全部断开", "将断开 $id 所有连接，包括未显示的连接。") { c.run { closeAll(id) } }
                }
            }
            if (shown.isEmpty()) item { Text(if (query.isEmpty()) "暂无活跃连接" else "无匹配连接") }
            items(shown, key = { it.id }) { conn ->
                val m = conn.metadata
                Panel("${m.host.ifBlank { m.destinationIP }}:${m.destinationPort}") {
                    Text("${m.network}  ·  ${m.sourceIP}:${m.sourcePort}   ·   ${conn.rule}")
                    Text(conn.chains.joinToString(" → "))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("↓ ${bytes(conn.download)}", color = MaterialTheme.colorScheme.primary)
                            Text("↑ ${bytes(conn.upload)}", color = MaterialTheme.colorScheme.tertiary)
                        }
                        TextButton({ c.run("连接已断开") { close(id, conn.id) } }, enabled = !c.busy) {
                            Text("断开", color = MaterialTheme.colorScheme.error)
                        }
                    }
                }
            }
        }
    }
}

@Composable private fun RuleList(id: String) {
    var query by remember { mutableStateOf("") }
    Load(id, fetch = { rules(id) }) { rules ->
        Page {
            item { OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), label = { Text("类型 / 内容 / 策略") }, singleLine = true) }
            items(rules.filter { "${it.type} ${it.payload} ${it.proxy}".contains(query, true) }) {
                ListItem(headlineContent = { Text(it.payload.ifEmpty { it.type }) },
                    supportingContent = { Text(it.type) }, trailingContent = { Text(it.proxy) })
            }
        }
    }
}

@Composable private fun Subscriptions(id: String) {
    val c = LocalConsole.current
    var kind by remember { mutableStateOf("代理订阅") }
    val proxy = kind == "代理订阅"
    Choices(listOf("代理订阅", "规则订阅"), kind) { kind = it }
    Load(kind, fetch = { if (proxy) proxyProviders(id) else ruleProviders(id) }) { providers ->
        Page {
            if (providers.isEmpty()) item { Text("暂无订阅") }
            items(providers.keys.toList()) { name ->
                val p = providers.getValue(name)
                Panel("$name   /   ${p.vehicleType}") {
                    Text(if (proxy) "${p.proxies.size} 节点" else "${p.ruleCount} 规则")
                    Text(time(p.updatedAt))
                    Button({ c.run { if (proxy) updateProxy(id, name) else updateRule(id, name) } }) { Text("更新") }
                }
            }
        }
    }
}

@Composable private fun Configuration(id: String, status: Clash) {
    val c = LocalConsole.current
    fun patch(value: Config) = c.run { config(id, value) }
    Page {
        item {
            Panel("运行配置") {
                Toggle("允许局域网访问", status.allowLan) { patch(Config(allowLan = it)) }
                Toggle("IPv6", status.ipv6) { patch(Config(ipv6 = it)) }
                Toggle("TUN", status.tunEnabled) { patch(Config(tun = Tun(it))) }
                Text("日志等级")
                Choices(listOf("silent", "error", "warning", "info", "debug"), status.logLevel) { patch(Config(logLevel = it)) }
            }
        }
        item {
            Panel("维护") {
                Confirm("重载配置", "重载 $id 配置可能中断连接。") { c.run { reload(id) } }
                OutlinedButton({ c.run { flushFakeIp(id) } }) { Text("清空 FakeIP") }
                OutlinedButton({ c.run { flushDns(id) } }) { Text("清空 DNS") }
            }
        }
    }
}

@Composable private fun Toggle(label: String, value: Boolean, change: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.weight(1f))
        Switch(value, change, enabled = !LocalConsole.current.busy)
    }
}
