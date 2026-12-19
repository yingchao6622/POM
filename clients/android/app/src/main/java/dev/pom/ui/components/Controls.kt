package dev.pom.ui.components

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import dev.pom.core.*
import dev.pom.data.*
import kotlinx.coroutines.*
import java.time.*
import java.time.format.DateTimeFormatter

fun number(n: Number) = "%.1f".format(n.toDouble())
fun bytes(n: Number): String {
    var v = n.toDouble()
    val units = listOf("B", "KiB", "MiB", "GiB", "TiB", "PiB")
    var i = 0
    while (v >= 1024 && i < units.lastIndex) { v /= 1024; i++ }
    return "${number(v)} ${units[i]}"
}
fun rate(n: Number) = bytes(n) + "/s"
fun time(s: String) = runCatching {
    Instant.parse(s).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("MM-dd HH:mm:ss"))
}.getOrDefault(s)
fun duration(s: Long) = "${s / 86400}天 ${s / 3600 % 24}时 ${s / 60 % 60}分"

class Console(val api: ApiClient, val ws: WsClient, val scope: CoroutineScope) {
    internal val connectionHistory = mutableMapOf<String, ConnectionHistory>()
    var refresh by mutableIntStateOf(0)
    var busy by mutableStateOf(false)
    var message by mutableStateOf("")
    fun run(success: String = "操作成功", block: suspend ApiClient.() -> Unit) {
        if (busy) return
        busy = true
        scope.launch {
            try {
                api.block()
                message = success
                refresh++
            } catch (e: CancellationException) { throw e }
            catch (e: Exception) { message = e.message ?: "操作失败" }
            finally { busy = false }
        }
    }
}
val LocalConsole = staticCompositionLocalOf<Console> { error("缺少会话") }

val LocalSampleTime = compositionLocalOf<String?> { null }

@Composable
fun <T : Any> Load(key: Any, live: Boolean = false, fetch: suspend ApiClient.() -> T, content: @Composable (T) -> Unit) {
    val c = LocalConsole.current
    var result by remember(key) { mutableStateOf<T?>(null) }
    var error by remember(key) { mutableStateOf("") }
    LaunchedEffect(key, c.refresh, if (live) LocalSampleTime.current else null) {
        error = ""
        try { result = c.api.fetch() }
        catch (e: CancellationException) { throw e }
        catch (e: Exception) { error = e.message ?: "读取失败" }
    }
    if (error.isNotEmpty()) {
        Text(error, color = MaterialTheme.colorScheme.error)
        TextButton({ c.refresh++ }) { Text("重试") }
    } else result?.let { content(it) } ?: LinearProgressIndicator(Modifier.fillMaxWidth())
}

@Composable fun Page(content: LazyListScope.() -> Unit) {
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp), content = content)
}

@Composable fun Panel(title: String, body: @Composable ColumnScope.() -> Unit) {
    Card(Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.large,
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainer)) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
            body()
        }
    }
}

@Composable fun Strip(body: @Composable RowScope.() -> Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically, content = body)
}

@Composable fun Choices(options: List<String>, value: String, choose: (String) -> Unit) {
    Strip { options.forEach { FilterChip(value == it, { choose(it) }, { Text(it) }) } }
}

@Composable fun Badge(label: String, ok: Boolean) {
    Pill("●  $label", if (ok) successColor() else MaterialTheme.colorScheme.error)
}

@Composable fun Pill(label: String, color: Color) {
    Surface(shape = RoundedCornerShape(50), color = color.copy(alpha = .11f), contentColor = color) {
        Text(label, Modifier.padding(9.dp, 4.dp), style = MaterialTheme.typography.labelMedium)
    }
}

@Composable fun Latency(ms: Long?, zeroIsTimeout: Boolean = true) {
    val color = when {
        ms == null -> MaterialTheme.colorScheme.onSurfaceVariant
        (zeroIsTimeout && ms <= 0) || ms > 300 -> MaterialTheme.colorScheme.error
        ms > 120 -> warningColor()
        else -> successColor()
    }
    Pill(when { ms == null -> "未测"; zeroIsTimeout && ms <= 0 -> "超时"; else -> "$ms ms" }, color = color)
}

@Composable fun Meter(label: String, pct: Double) {
    Text("$label   ${number(pct)}%", style = MaterialTheme.typography.bodyMedium)
    LinearProgressIndicator(progress = { (pct / 100).toFloat().coerceIn(0f, 1f) },
        modifier = Modifier.fillMaxWidth(), color = if (pct > 90) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary)
}
@Composable fun Usage(label: String, used: Long, total: Long) {
    Meter("$label   ${bytes(used)} / ${bytes(total)}", if (total > 0) 100.0 * used / total else 0.0)
}

@Composable fun Confirm(label: String, detail: String, action: () -> Unit) {
    var visible by remember(detail) { mutableStateOf(false) }
    OutlinedButton({ visible = true }) { Text(label) }
    if (visible) AlertDialog(onDismissRequest = { visible = false }, title = { Text("确认$label？") },
        text = { Text(detail) }, confirmButton = {
            TextButton({ visible = false; action() }) { Text("确认") }
        }, dismissButton = { TextButton({ visible = false }) { Text("取消") } })
}
