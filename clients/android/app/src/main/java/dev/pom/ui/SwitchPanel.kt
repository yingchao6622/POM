package dev.pom.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.pom.data.*
import dev.pom.ui.components.*

@Composable internal fun SwitchDetail(id: String, sw: SwitchStatus, name: String) {
    val style = LocalPomStyle.current
    val prefs = portPreferences(id)
    val byName = prefs.orEmpty().associateBy { it.name }
    val ports = sw.interfaces
    var selected by rememberSaveable(id) { mutableStateOf<String?>(null) }
    var editor by remember(id) { mutableStateOf<String?>(null) }
    var all by rememberSaveable(id) { mutableStateOf(false) }
    val shown = if (all) ports else featured(ports, prefs.orEmpty())
    Page {
        item { SwitchPanel(sw, name) { selected = it.name } }
        item {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(if (all) "全部端口" else "精选端口", style = MaterialTheme.typography.titleMedium)
                Spacer(Modifier.weight(1f))
                Text("${shown.size} / ${ports.size}", color = style.muted, style = MaterialTheme.typography.labelMedium)
            }
            PortControls(ports.size, all, prefs != null, { all = !all }) { editor = "" }
            if (shown.isEmpty()) Text(if (all) "暂无接口" else "暂无精选，可展开全部接口", color = style.muted)
        }
        items(shown) { port ->
            Surface(onClick = { selected = port.name }, shape = style.shape, color = style.card, border = style.outline) {
                Column(Modifier.fillMaxWidth().padding(style.padding), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    PortRow(port.withAlias(byName), divider = false)
                }
            }
        }
    }
    ports.find { it.name == selected }?.let { port ->
        PortDialog(port.withAlias(byName), prefs != null, { selected = null }) {
            selected = null
            editor = port.name
        }
    }
    if (editor != null && prefs != null) {
        PreferenceEditor(id, ports, prefs, editor?.ifEmpty { null }) { editor = null }
    }
}

private val live = Color(0xFF38DAA1)
private val idle = Color(0xFF3C4B59)
private val fast = Color(0xFF60CCFF)
private val heavy = Color(0xFFFE9667)
private val amber = Color(0xFFFFCB57)

@OptIn(ExperimentalLayoutApi::class)
@Composable internal fun SwitchPanel(sw: SwitchStatus, fallback: String, pick: (Interface) -> Unit) {
    val s = LocalPomStyle.current
    val banks = remember(sw.interfaces) { portBanks(sw.interfaces) }
    val physical = banks.flatMap { it.ports }
    val powered = physical.count { (it.poe ?: 0.0) > 0 }
    val power = sw.power?.let { number(it) + " W" } ?: "—"
    val module = banks.lastOrNull()?.takeIf { it.fiber && it.ports.size <= 4 && sw.power != null }
    Panel(sw.name.ifBlank { fallback }) {
        if (sw.description.isNotBlank()) Text(sw.description, color = s.muted, style = MaterialTheme.typography.bodySmall)
        if (banks.isNotEmpty()) {
            Column(Modifier.fillMaxWidth().background(
                Brush.verticalGradient(listOf(Color(0xFF152835), Color(0xFF08131F))), s.inner
            ).border(1.dp, Color(0xFF385061), s.inner).padding(8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)) {
                banks.forEachIndexed { i, bank ->
                    if (i > 0) HorizontalDivider(color = idle)
                    if (bank == module) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) { PortGrid(bank, pick) }
                            Column(Modifier.weight(1f).background(amber.copy(.07f), s.inner).padding(10.dp),
                                verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Bolt()
                                    Text(" PoE", color = amber, style = MaterialTheme.typography.labelMedium)
                                }
                                Figure(power, amber, compact = true)
                                if (powered > 0) Text("$powered 口供电", color = Color.White, style = MaterialTheme.typography.labelMedium)
                            }
                        }
                    } else PortGrid(bank, pick)
                }
                HorizontalDivider(color = idle)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Legend("UP ${physical.count { it.up }}", live)
                    Legend("DOWN ${physical.count { !it.up }}", idle)
                    Legend("10G+", fast, true)
                    Legend("高负载", heavy, true)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Bolt()
                        Text(" PoE", style = MaterialTheme.typography.labelSmall, color = Color.White)
                    }
                }
            }
        } else Text("未发现物理端口", color = s.muted)
        FlowRow(horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
            Text("已运行 ${duration(sw.uptime)}", style = MaterialTheme.typography.labelMedium, color = s.muted)
            if (module == null) Text("PoE  $power", style = MaterialTheme.typography.labelMedium, color = s.warning)
            else Text("点按端口查看详情", style = MaterialTheme.typography.labelMedium, color = s.accent)
        }
    }
}

@Composable private fun Legend(label: String, color: Color, outline: Boolean = false) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        val shape = RoundedCornerShape(2.dp)
        Box(Modifier.size(10.dp).then(if (outline) Modifier.border(1.5.dp, color, shape) else Modifier.background(color, shape)))
        Text(label, color = Color(0xFFDBE9F1), style = MaterialTheme.typography.labelSmall)
    }
}

@Composable private fun PortGrid(bank: PortBank, pick: (Interface) -> Unit) {
    val kind = if (bank.fiber) "SFP" else "RJ45"
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("$kind   ·   ${bank.ports.size}", color = Color.White, style = MaterialTheme.typography.labelMedium)
        Spacer(Modifier.width(8.dp))
        Text(bank.prefix.trimEnd('/'), Modifier.weight(1f), color = Color(0xFFA8C1CF),
            style = MaterialTheme.typography.labelSmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val capacity = (maxWidth / 46.dp).toInt().coerceAtLeast(1)
        // 窄屏换排时保留上下相邻的端口对。
        val pairs = (bank.ports.size + 1) / 2
        val groups = (pairs + capacity - 1) / capacity
        val columns = (pairs + groups - 1) / groups
        val width = (maxWidth / columns).coerceAtMost(64.dp)
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            bank.ports.chunked(columns * 2).forEach { block ->
                Row {
                    block.chunked(2).forEach { pair ->
                        Column(Modifier.width(width)) {
                            pair.forEachIndexed { i, port ->
                                val label = port.name.removePrefix(bank.prefix).ifEmpty { port.index.toString() }
                                Socket(port, label, bank.fiber, i == 1) { pick(port) }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable private fun Socket(port: Interface, label: String, fiber: Boolean, lower: Boolean, click: () -> Unit) {
    val state = if (port.up) "UP" else "DOWN"
    val power = (port.poe ?: 0.0) > 0
    val edge = when {
        port.busy -> heavy
        port.fastLink -> fast
        else -> Color.Transparent
    }
    val shape = RoundedCornerShape(7.dp)
    Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).clip(shape).clickable(onClick = click)
        .semantics(mergeDescendants = true) {
            contentDescription = listOfNotNull(port.name, state, if (power) "PoE" else null,
                if (port.busy) "高负载" else null).joinToString(" ")
        }.padding(2.dp).border(1.5.dp, edge, shape).padding(vertical = 4.dp),
        contentAlignment = Alignment.Center) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            if (lower) Jack(port.up, fiber, true)
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(label, color = if (port.up) Color.White else Color(0xFFB1C0CE),
                    style = MaterialTheme.typography.labelSmall, fontFamily = FontFamily.Monospace, maxLines = 1)
                if (power) Bolt()
            }
            if (!lower) Jack(port.up, fiber, false)
        }
    }
}

@Composable private fun Jack(up: Boolean, fiber: Boolean, lower: Boolean) {
    Canvas(Modifier.size(30.dp, 22.dp)) {
        val w = size.width
        val h = size.height
        val color = if (up) live else idle
        drawRoundRect(color, cornerRadius = CornerRadius(3.dp.toPx()))
        val well = Color(0xFF09151D)
        if (fiber) {
            drawRoundRect(well, Offset(w * .08f, h * .18f), Size(w * .84f, h * .64f), CornerRadius(2.dp.toPx()))
            listOf(.32f, .68f).forEach { x ->
                drawCircle(color, h * .17f, Offset(w * x, h / 2), style = Stroke(1.5.dp.toPx()))
            }
        } else {
            drawRect(well, Offset(w * .1f, h * .21f), Size(w * .8f, h * .58f))
            drawRect(well, Offset(w * .34f, if (lower) h * .09f else h * .75f), Size(w * .32f, h * .16f))
            repeat(8) {
                drawRect(color, Offset(w * (.16f + it * .09f), if (lower) h * .57f else h * .21f), Size(w * .045f, h * .22f))
            }
        }
    }
}

@Composable private fun Bolt() {
    Canvas(Modifier.size(11.dp, 13.dp)) {
        val w = size.width
        val h = size.height
        drawPath(Path().apply {
            moveTo(w * .65f, 0f)
            lineTo(w * .08f, h * .57f)
            lineTo(w * .46f, h * .57f)
            lineTo(w * .32f, h)
            lineTo(w * .93f, h * .38f)
            lineTo(w * .55f, h * .38f)
            close()
        }, amber)
    }
}

@Composable private fun PortDialog(port: Interface, ready: Boolean, dismiss: () -> Unit, edit: () -> Unit) {
    val s = LocalPomStyle.current
    AlertDialog(onDismissRequest = dismiss, title = { Text(port.name, style = MaterialTheme.typography.titleLarge) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("别名  ·  ${port.alias.ifBlank { "未设置" }}", color = s.text)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Pill(if (port.up) "UP" else "DOWN", if (port.up) s.success else s.muted)
                    Text(if (port.speed > 0) "${port.speed.toLong()} Mbps" else "速率未知")
                }
                RatePair(port.rxBps, port.txBps)
                Text("累计接收   ${bytes(port.rxBytes)}")
                Text("累计发送   ${bytes(port.txBytes)}")
                Text("PoE 功率   ${port.poe?.let { number(it) + " W" } ?: "—"}", color = s.warning)
            }
        }, confirmButton = { Button(edit, enabled = ready) { Text("编辑别名 / 置顶") } },
        dismissButton = { TextButton(dismiss) { Text("关闭") } })
}
