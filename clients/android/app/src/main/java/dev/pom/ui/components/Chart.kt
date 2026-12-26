package dev.pom.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.dp
import dev.pom.data.Point
import kotlin.math.roundToInt

@Composable fun Chart(points: List<Point>, unit: String, second: List<Double> = emptyList()) {
    if (points.isEmpty()) { Text("暂无采样"); return }
    val colors = LocalPomStyle.current
    val high = maxOf(points.maxOf { it.max }, second.maxOrNull() ?: 0.0)
    val low = minOf(0.0, points.minOf { it.min })
    val span = (high - low).coerceAtLeast(0.001)
    var selected by remember { mutableStateOf<String?>(null) }
    val index = points.indexOfFirst { it.ts == selected }.takeIf { it >= 0 } ?: points.lastIndex
    val point = points[index]
    val latest by rememberUpdatedState(points)
    val density = androidx.compose.ui.platform.LocalDensity.current
    fun pick(x: Float, width: Int) {
        val inset = with(density) { 6.dp.toPx() }
        val position = ((x - inset) / (width - 2 * inset).coerceAtLeast(1f)).coerceIn(0f, 1f)
        val i = (position * latest.lastIndex).roundToInt()
        selected = if (i == latest.lastIndex) null else latest[i].ts
    }
    fun fmt(n: Double) = when (unit) {
        "B/s", "bytes/s" -> rate(n)
        "B", "bytes" -> bytes(n)
        else -> "${number(n)} $unit"
    }
    Row(Modifier.fillMaxWidth().height(36.dp), horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
        Pill(if (index == points.lastIndex) "当前 · ${time(point.ts)}" else time(point.ts), colors.muted)
        if (index != points.lastIndex) TextButton({ selected = null }, Modifier.height(32.dp),
            contentPadding = PaddingValues(0.dp)) { Text("回到最新") }
    }
    if (second.isEmpty()) Text("均 ${fmt(point.avg)}   低 ${fmt(point.min)}   高 ${fmt(point.max)}")
    else Strip {
        Pill("↓ ${rate(point.avg)}", colors.download)
        Pill("↑ ${rate(second[index])}", colors.upload)
    }
    if (second.isNotEmpty()) Strip {
        Text("↓ 峰值 ${rate(points.maxOf { it.max })}", color = colors.download, style = MaterialTheme.typography.labelMedium)
        Text("↑ 峰值 ${rate(second.max())}", color = colors.upload, style = MaterialTheme.typography.labelMedium)
    }
    Canvas(Modifier.fillMaxWidth().height(150.dp)
        .pointerInput(density) { detectTapGestures { pick(it.x, size.width) } }
        .pointerInput(density) { detectHorizontalDragGestures { change, _ -> pick(change.position.x, size.width) } }) {
        val inset = 6.dp.toPx()
        fun x(i: Int) = inset + (size.width - 2 * inset) * i / points.lastIndex.coerceAtLeast(1)
        fun y(v: Double) = size.height - inset - (size.height - 2 * inset) * ((v - low) / span).toFloat()
        for (n in 0..4) {
            val top = n * size.height / 4
            drawLine(colors.border, Offset(0f, top), Offset(size.width, top), colors.stroke.toPx())
        }
        fun line(color: Color, value: (Int) -> Double) {
            val path = Path().apply {
                moveTo(x(0), y(value(0)))
                for (i in 1..points.lastIndex) lineTo(x(i), y(value(i)))
            }
            drawPath(path, color, style = androidx.compose.ui.graphics.drawscope.Stroke(2.dp.toPx(), join = StrokeJoin.Round))
            path.lineTo(x(points.lastIndex), size.height)
            path.lineTo(x(0), size.height)
            path.close()
            if (points.size > 1) drawPath(path, Brush.verticalGradient(listOf(color.copy(alpha = if (colors.vivid) .42f else .27f),
                color.copy(alpha = .1f), color.copy(alpha = 0f))))
            val cursor = Offset(x(index), y(value(index)))
            drawCircle(color.copy(alpha = .2f), 8.dp.toPx(), cursor)
            drawCircle(colors.card, 5.dp.toPx(), cursor)
            drawCircle(color, 3.dp.toPx(), cursor)
        }
        drawLine(colors.muted, Offset(x(index), 0f), Offset(x(index), size.height), 1.dp.toPx())
        val level = y(point.avg)
        drawLine(colors.download.copy(alpha = .65f), Offset(0f, level), Offset(size.width, level),
            1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(8.dp.toPx(), 4.dp.toPx())))
        line(colors.download) { points[it].avg }
        if (second.isNotEmpty()) line(colors.upload) { second[it] }
    }
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(time(points.first().ts), style = MaterialTheme.typography.labelSmall, color = colors.muted)
        Text(time(points.last().ts), style = MaterialTheme.typography.labelSmall, color = colors.muted)
    }
}

@Composable fun HistoryPanel(id: String, metrics: List<String>) {
    var metric by remember(id, metrics) { mutableStateOf(metrics.first()) }
    var range by remember { mutableStateOf("1h") }
    Panel("历史统计") {
        Choices(metrics, metric) { metric = it }
        Choices(listOf("1h", "24h", "7d", "30d", "1y"), range) { range = it }
        Load(Triple(id, metric, range), fetch = { series(id, metric, range) }) { data ->
            val p = data.points
            Text("${data.resolution} · ${p.size} 个采样点 · ${data.unit}")
            if (p.isNotEmpty()) {
                Text("均值 ${number(p.map { it.avg }.average())}   最低 ${number(p.minOf { it.min })}   最高 ${number(p.maxOf { it.max })}")
                key(data.metric, range) { Chart(p, data.unit) }
            } else Text("此时段暂无数据")
        }
    }
}
