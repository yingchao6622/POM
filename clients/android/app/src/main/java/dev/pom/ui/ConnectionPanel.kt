package dev.pom.ui

import android.os.SystemClock
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.pom.core.*
import dev.pom.ui.components.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.conflate

private val sorts = listOf("下载速率", "上传速率", "总下载", "总上传", "最新", "域名")

@Composable internal fun ActiveConnections(id: String) {
    val c = LocalConsole.current
    var history by remember(id) { mutableStateOf(c.connectionHistory[id] ?: ConnectionHistory()) }
    var paused by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    var lastRefresh by remember(id) { mutableIntStateOf(-1) }
    val sample by rememberUpdatedState(LocalSampleTime.current)
    LaunchedEffect(id, c.refresh, paused) {
        if (paused && c.connectionHistory[id] === history && c.refresh == lastRefresh) return@LaunchedEffect
        lastRefresh = c.refresh
        snapshotFlow { if (paused) null else sample }.conflate().collect {
            try {
                val next = withContext(Dispatchers.Default) {
                    history.update(c.api.connections(id), System.currentTimeMillis(), SystemClock.elapsedRealtime())
                }
                history = next
                c.connectionHistory[id] = next
                error = ""
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { error = e.message ?: "读取连接失败" }
        }
    }

    var closed by remember { mutableStateOf(false) }
    var filter by remember { mutableStateOf(ConnectionFilter()) }
    var sort by remember { mutableStateOf(sorts.first()) }
    var pending by remember { mutableStateOf<List<String>?>(null) }
    val rows = if (closed) history.closed else history.active
    val sources = remember(rows, filter.source) {
        sourceCounts(rows).apply { if (filter.source.isNotEmpty()) putIfAbsent(filter.source, 0) }
    }
    val chains = remember(rows, filter.chain) {
        (rows.flatMap { it.connection.chains } + filter.chain).filter { it.isNotBlank() }.distinct().sorted()
    }
    val shown = remember(rows, filter, sort) {
        val matches = rows.filter { filter.matches(it.connection) }
        when (sort) {
            "下载速率" -> matches.sortedByDescending { it.down }
            "上传速率" -> matches.sortedByDescending { it.up }
            "总下载" -> matches.sortedByDescending { it.connection.download }
            "总上传" -> matches.sortedByDescending { it.connection.upload }
            "最新" -> matches.sortedByDescending { it.started }
            else -> matches.sortedBy { it.target.lowercase() }
        }
    }
    Page {
        item {
            Panel("${shown.size} / ${rows.size} 连接") {
                Strip {
                    ChoiceChip(!closed, { closed = false }, { Text("活跃 ${history.active.size}") })
                    ChoiceChip(closed, { closed = true }, { Text("已关闭 ${history.closed.size}") })
                    TextButton({ paused = !paused }) { Text(if (paused) "恢复刷新" else "暂停刷新") }
                }
                if (error.isNotEmpty()) Text(error, color = MaterialTheme.colorScheme.error)
                if (closed) Text("最近 200 条 · 速率和时长取最后一次采样")
                else Text("总下载 ${bytes(history.totals.downloadTotal)}   总上传 ${bytes(history.totals.uploadTotal)}")
                OutlinedTextField(filter.query, { filter = filter.copy(query = it) }, Modifier.fillMaxWidth(),
                    label = { Text("域名、IP、端口、规则、链路或进程") }, singleLine = true)
                FilterRow("来源", sources.keys.toList(), filter.source, { "$it (${sources[it]})" }) {
                    filter = filter.copy(source = it)
                }
                FilterRow("协议", listOf("TCP", "UDP"), filter.network) { filter = filter.copy(network = it) }
                FilterRow("链路", chains, filter.chain) { filter = filter.copy(chain = it) }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("排序", Modifier.padding(end = 8.dp))
                    Choices(sorts, sort) { sort = it }
                }
                if (!closed) Strip {
                    OutlinedButton({ pending = shown.map { it.connection.id } }, enabled = shown.isNotEmpty() && !c.busy) {
                        Text("断开筛选结果")
                    }
                    OutlinedButton({ pending = emptyList() }, enabled = history.active.isNotEmpty() && !c.busy) {
                        Text("全部断开", color = MaterialTheme.colorScheme.error)
                    }
                }
            }
        }
        if (shown.isEmpty()) item { Text(if (rows.isEmpty()) "暂无连接" else "无匹配连接") }
        items(shown, key = { it.connection.id }) { row ->
            ConnectionCard(row, closed) { c.run("连接已断开") { close(id, row.connection.id) } }
        }
    }
    pending?.let { ids ->
        val all = ids.isEmpty()
        AlertDialog(onDismissRequest = { pending = null },
            title = { Text(if (all) "确认全部断开？" else "确认断开筛选结果？") },
            text = { Text(if (all) "将断开 $id 的所有连接，包括未显示和新建的连接。"
                else "仅断开 $id 打开弹窗时匹配的 ${ids.size} 条连接。") },
            dismissButton = { TextButton({ pending = null }) { Text("取消") } },
            confirmButton = {
                TextButton({
                    pending = null
                    c.run("断开操作完成") {
                        if (all) closeAll(id) else {
                            var failed = 0
                            for (key in ids) {
                                try { close(id, key) }
                                catch (e: CancellationException) { throw e }
                                catch (_: Exception) { failed++ }
                            }
                            if (failed > 0) {
                                c.refresh++
                                error("共 ${ids.size} 条，断开失败 $failed 条")
                            }
                        }
                    }
                }, enabled = !c.busy) { Text("确认断开", color = MaterialTheme.colorScheme.error) }
            })
    }
}

@Composable private fun FilterRow(label: String, options: List<String>, selected: String,
                                  display: (String) -> String = { it }, select: (String) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, Modifier.padding(end = 8.dp))
        LazyRow(horizontalArrangement = Arrangement.spacedBy(LocalPomStyle.current.gap)) {
            item { ChoiceChip(selected.isEmpty(), { select("") }, { Text("全部") }) }
            items(options, key = { it }) { value ->
                ChoiceChip(selected == value, { select(value) }, { Text(display(value)) })
            }
        }
    }
}

private fun endpoint(ip: String, port: String) =
    (if (':' in ip) "[$ip]" else ip.ifBlank { "—" }) + ":" + port.ifBlank { "—" }

@Composable private fun ConnectionCard(row: ConnectionRow, closed: Boolean, disconnect: () -> Unit) {
    val conn = row.connection
    val m = conn.metadata
    val age = row.started?.let { (row.sampled - it).coerceAtLeast(0) / 1000 }
    Panel(row.target.ifBlank { "未知目标" }) {
        Strip {
            Pill(m.network.uppercase().ifBlank { "—" }, MaterialTheme.colorScheme.primary)
            if (m.type.isNotBlank()) Pill(m.type, MaterialTheme.colorScheme.tertiary)
            if (age != null) Text("${age / 3600}时 ${age / 60 % 60}分 ${age % 60}秒")
        }
        Text("${endpoint(m.sourceIP, m.sourcePort)} → ${endpoint(m.destinationIP, m.destinationPort)}",
            style = MaterialTheme.typography.bodySmall)
        Text(conn.rule.ifBlank { "—" } + if (conn.rulePayload.isBlank()) "" else " (${conn.rulePayload})")
        if (conn.chains.isNotEmpty()) Text(conn.chains.joinToString(" → "))
        if (m.process.isNotBlank()) Text("进程  ${m.process}")
        HorizontalDivider()
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("↓ ${rate(row.down)} · 累计 ${bytes(conn.download)}", color = LocalPomStyle.current.download, style = MaterialTheme.typography.bodySmall)
                Text("↑ ${rate(row.up)} · 累计 ${bytes(conn.upload)}", color = LocalPomStyle.current.upload, style = MaterialTheme.typography.bodySmall)
            }
            if (!closed) TextButton(disconnect, enabled = !LocalConsole.current.busy) {
                Text("断开", color = MaterialTheme.colorScheme.error)
            }
        }
    }
}
