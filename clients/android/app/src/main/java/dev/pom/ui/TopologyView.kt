package dev.pom.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import dev.pom.data.*
import dev.pom.ui.components.*

@Composable internal fun DeviceGlyph(type: String, online: Boolean) {
    val s = LocalPomStyle.current
    val color = s.accent
    val status = if (online) s.success else s.danger
    Box(Modifier.size(36.dp).background(s.selected, s.inner).semantics {
        contentDescription = "${type.uppercase()} ${if (online) "在线" else "离线"}"
    }, contentAlignment = Alignment.Center) {
        when (type) {
            "openclash" -> Icon(Icons.AutoMirrored.Filled.Send, null, Modifier.size(19.dp), tint = color)
            "snmp", "pve", "truenas", "mikrotik", "openwrt" -> Canvas(Modifier.size(20.dp)) {
                val u = size.width / 20
                val stroke = Stroke(1.5f * u)
                fun chassis(y: Int, count: Int) {
                    drawRoundRect(color, Offset(u, y * u), Size(18 * u, 6 * u), CornerRadius(1.6f * u), style = stroke)
                    repeat(count) { drawCircle(color, u, Offset((4 + it * 4) * u, (y + 3) * u)) }
                }
                when (type) {
                    "snmp" -> {
                        chassis(7, 4)
                        drawLine(color, Offset(4 * u, 4 * u), Offset(16 * u, 4 * u), u * 1.5f)
                    }
                    "pve", "truenas" -> {
                        chassis(2, 1)
                        chassis(12, if (type == "pve") 1 else 3)
                    }
                    else -> {
                        chassis(11, 2)
                        for (x in listOf(4, 16)) drawLine(color, Offset(x * u, 3 * u), Offset(x * u, 11 * u), 1.6f * u)
                    }
                }
            }
            else -> Icon(Icons.Default.Share, null, Modifier.size(19.dp), tint = color)
        }
        Box(Modifier.align(Alignment.BottomEnd).offset(2.dp, 2.dp).size(12.dp)
            .background(status, CircleShape).border(2.dp, s.background, CircleShape))
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable internal fun PathNode(branch: Branch, link: Link?, click: () -> Unit) {
    val h = branch.host
    val s = LocalPomStyle.current
    val depth = branch.depth.coerceAtMost(5)
    val step = 18.dp
    val ink = if (link?.online ?: h.online) s.accent else s.danger
    val rail = s.accent.copy(alpha = .37f)
    Column(Modifier.fillMaxWidth().drawBehind {
        val top = -s.gap.toPx() - 1f
        for (level in branch.guides) if (level <= 5) {
            val x = (step * level - 6.dp).toPx()
            drawLine(rail, Offset(x, top), Offset(x, size.height), 1.5.dp.toPx())
        }
    }.padding(start = step * depth)) {
        if (depth > 0) {
            FlowRow(Modifier.fillMaxWidth().padding(bottom = 7.dp).drawBehind {
                val x = -6.dp.toPx()
                val y = size.height / 2
                val end = 9.dp.toPx()
                drawPath(Path().apply {
                    moveTo(x, -s.gap.toPx())
                    lineTo(x, y - end)
                    quadraticTo(x, y, x + end, y)
                    lineTo(end, y)
                }, ink.copy(alpha = .72f), style = Stroke(1.5.dp.toPx(), cap = StrokeCap.Round))
            }.padding(start = 9.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalArrangement = Arrangement.spacedBy(3.dp)) {
                val port = link?.port?.ifBlank { null } ?: h.port.ifBlank { "上联" }
                Text(port, Modifier.background(ink.copy(.12f), s.inner).padding(7.dp, 4.dp), color = ink,
                    style = MaterialTheme.typography.labelMedium)
                Text("↓ ${rate(link?.rx ?: h.rx)}", Modifier.padding(vertical = 4.dp), color = s.download,
                    style = MaterialTheme.typography.labelMedium)
                Text("↑ ${rate(link?.tx ?: h.tx)}", Modifier.padding(vertical = 4.dp), color = s.upload,
                    style = MaterialTheme.typography.labelMedium)
            }
        }
        Surface(onClick = click, shape = s.shape, border = s.outline, color = s.card) {
            Row(Modifier.fillMaxWidth().padding(12.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                DeviceGlyph(h.type, h.online)
                Column(Modifier.weight(1f)) {
                    HostName(h)
                    HostInfo(h)
                    HostTraffic(h)
                }
                if (branch.children > 0) Pill("下联 ${branch.children}", s.accent)
            }
        }
    }
}

@Composable internal fun RoomTile(h: Host, click: () -> Unit) {
    val s = LocalPomStyle.current
    Surface(onClick = click, shape = s.shape, border = s.outline, color = s.card) {
        Column(Modifier.fillMaxSize().padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                DeviceGlyph(h.type, h.online)
                Text(if (h.online) "在线" else "离线", color = if (h.online) s.success else s.danger, style = MaterialTheme.typography.labelSmall,
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Spacer(Modifier.height(1.dp))
            HostName(h)
            HostInfo(h)
            HostTraffic(h)
        }
    }
}

@Composable private fun HostName(h: Host) {
    Text(h.name.ifBlank { h.id }, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.titleSmall)
}

@Composable private fun HostInfo(h: Host) {
    Text(listOf(h.ip, h.model.ifBlank { h.type.uppercase() }).filter { it.isNotBlank() }.joinToString(" · "),
        color = LocalPomStyle.current.muted, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodySmall)
}

@Composable private fun HostTraffic(h: Host) {
    val s = LocalPomStyle.current
    Text(if (h.poe > 0) "PoE  ${number(h.poe)} W" else "累计 ${bytes(h.received + h.sent)}",
        color = if (h.poe > 0) s.warning else s.accent, style = MaterialTheme.typography.labelMedium,
        maxLines = 1, overflow = TextOverflow.Ellipsis)
}
