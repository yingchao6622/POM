package dev.pom.ui

import androidx.compose.foundation.layout.*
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

@Composable private fun Strategies(id: String) {
    val c = LocalConsole.current
    var group by remember { mutableStateOf("") }
    var delays by remember { mutableStateOf(emptyMap<String, Int>()) }
    val columns = (LocalConfiguration.current.screenWidthDp / 165).coerceIn(2, 5)
    Load(id, fetch = { proxies(id) }) { proxies ->
        val groups = proxies.filterValues { it.all.isNotEmpty() }
        val name = group.takeIf { it in groups } ?: groups.keys.firstOrNull().orEmpty()
        val current = groups[name]
        val nodes = current?.all ?: proxies.keys.toList()
        Page {
            item {
                Load(id, live = true, fetch = { clash(id) }) { status ->
                    Panel("${status.version}   ·   ${status.connectionsCount} 连接   ·   ${bytes(status.memoryBytes)}") {
                        Text("↓ ${rate(status.downBps)}    ↑ ${rate(status.upBps)}")
                        Choices(listOf("rule", "global", "direct"), status.mode.lowercase()) {
                            c.run { config(id, Config(mode = it)) }
                        }
                    }
                }
            }
            if (current != null) item {
                Column {
                    Choices(groups.keys.toList(), name) { group = it }
                    Text("${current.type}   ·   已选 ${current.now}")
                    OutlinedButton({ c.run("整组测速完成") { delays = delays + delayGroup(id, name) } }) { Text("整组测速") }
                }
            }
            items(nodes.chunked(columns)) { row ->
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    row.forEach { node ->
                        val proxy = proxies[node]
                        val ms = delays[node] ?: proxy?.history?.lastOrNull()?.delay
                        Card(onClick = { c.run { select(id, name, node) } }, modifier = Modifier.weight(1f),
                            enabled = current != null && !c.busy,
                            colors = CardDefaults.cardColors(containerColor = if (current?.now == node)
                                MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surfaceContainer)) {
                            Column(Modifier.padding(12.dp)) {
                                Text(node, style = MaterialTheme.typography.titleSmall)
                                Text(proxy?.type.orEmpty(), style = MaterialTheme.typography.labelSmall)
                                Latency(ms?.toLong())
                                TextButton({ c.run("测速完成") { delays = delays + (node to delayNode(id, node)) } }) { Text("测速") }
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
    Load(id, live = true, fetch = { connections(id) }) { active ->
        val shown = active.connections.filter {
            val m = it.metadata
            "${m.host} ${m.destinationIP} ${m.sourceIP} ${it.rule} ${it.chains}".contains(query, true)
        }
        Page {
            item {
                Panel("${shown.size} / ${active.connections.size} 连接") {
                    Text("↓ ${bytes(active.downloadTotal)}    ↑ ${bytes(active.uploadTotal)}")
                    OutlinedTextField(query, { query = it }, label = { Text("域名 / IP / 规则 / 代理") }, singleLine = true)
                    Confirm("全部断开", "将断开 $id 所有连接，包括未显示的连接。") { c.run { closeAll(id) } }
                }
            }
            items(shown, key = { it.id }) { conn ->
                val m = conn.metadata
                Panel("${m.host.ifBlank { m.destinationIP }}:${m.destinationPort}") {
                    Text("${m.network}  ·  ${m.sourceIP}:${m.sourcePort}   ·   ${conn.rule}")
                    Text(conn.chains.joinToString(" → "))
                    Text("↓ ${bytes(conn.download)}    ↑ ${bytes(conn.upload)}")
                    OutlinedButton({ c.run { close(id, conn.id) } }) { Text("断开") }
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
