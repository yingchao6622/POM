package dev.pom.ui.components

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.unit.*
import dev.pom.core.StylePreset

@Immutable
data class PomStyle(
    val preset: StylePreset, val dark: Boolean,
    val background: Color, val card: Color, val inset: Color, val border: Color,
    val text: Color, val muted: Color, val accent: Color, val download: Color, val upload: Color,
    val success: Color, val warning: Color, val danger: Color,
    val radius: Dp, val stroke: Dp, val padding: Dp, val gap: Dp, val kpi: TextUnit
) {
    val shape = RoundedCornerShape(radius)
    val inner = RoundedCornerShape(radius * .6f)
    val outline = BorderStroke(stroke, border)
    val selected = accent.copy(alpha = if (dark) .16f else .09f).compositeOver(card)
    val industrial = preset == StylePreset.INDUSTRIAL
    val vivid = preset == StylePreset.ZASHBOARD
}

fun pomStyle(preset: StylePreset, dark: Boolean): PomStyle {
    fun tone(night: Int, day: Int) = Color((if (dark) night else day) or 0xff000000.toInt())
    val green = tone(0x34D399, 0x006B4E)
    val amber = tone(0xFFD166, 0x824900)
    val red = tone(0xFF858F, 0xB51E34)
    return when (preset) {
        StylePreset.UNIFI -> PomStyle(preset, dark, tone(0x0B141A, 0xEAF5F7),
            if (dark) Color(0xB817303C) else Color(0xDBFFFFFF), tone(0x1E3A46, 0xDDEEF3),
            if (dark) Color(0x26FFFFFF) else Color(0x241E3A46), tone(0xEFFAFF, 0x102933),
            tone(0xAAC4CF, 0x44616C), tone(0x59DFDB, 0x006B71), green, tone(0x38BDF8, 0x006799),
            green, amber, red, 18.dp, .7.dp, 14.dp, 12.dp, 28.sp)
        StylePreset.LINEAR -> {
            val cyan = tone(0x22D3EE, 0x006A80)
            PomStyle(preset, dark, tone(0x0B0D10, 0xF4F6F8), tone(0x12151B, 0xFFFFFF),
                tone(0x1A1F27, 0xEDF2F5), tone(0x222732, 0xD8DFE6),
                tone(0xF2F6FA, 0x131922), tone(0xA4B0C1, 0x506074),
                cyan, cyan, green, green, amber, red, 12.dp, .75.dp, 14.dp, 10.dp, 29.sp)
        }
        StylePreset.BENTO -> PomStyle(preset, dark, tone(0x101328, 0xF0F1FA), tone(0x1C2140, 0xFFFFFF),
            tone(0x282E52, 0xEEF0FE), tone(0x33395A, 0xE3E6F5),
            tone(0xF5F6FF, 0x202340), tone(0xBDC5E4, 0x565E7B),
            tone(0x818CF8, 0x4F46E5), tone(0x72BEFF, 0x175CC6), tone(0x63E6BF, 0x007159),
            green, amber, red, 22.dp, .75.dp, 18.dp, 14.dp, 30.sp)
        StylePreset.ZASHBOARD -> {
            val sky = tone(0x38BDF8, 0x00699D)
            PomStyle(preset, dark, tone(0x0B1120, 0xEAF2FC), tone(0x131C2E, 0xFFFFFF),
                tone(0x1D2B45, 0xE1EEFF), tone(0x2A405F, 0xC2D6EF),
                tone(0xF4FAFF, 0x0D1E39), tone(0xACBFDA, 0x415677),
                sky, sky, tone(0xA78BFA, 0x7037BD), tone(0x4ADE80, 0x006731), amber, red,
                16.dp, 1.dp, 15.dp, 12.dp, 32.sp)
        }
        StylePreset.INDUSTRIAL -> {
            val orange = tone(0xFF5722, 0xB53808)
            val ink = tone(0xFAFAFA, 0x101010)
            PomStyle(preset, dark, tone(0x050505, 0xEAEAEA), tone(0x141414, 0xFFFFFF),
                tone(0x262626, 0xF1F1F1), tone(0x636363, 0x717171), ink, tone(0xC6C6C6, 0x454545),
                orange, orange, ink, green, amber, tone(0xEF4444, 0xB91C1C),
                6.dp, 1.dp, 11.dp, 8.dp, 36.sp)
        }
    }
}

val LocalPomStyle = staticCompositionLocalOf<PomStyle> { error("缺少 PomTheme") }
@Composable fun successColor() = LocalPomStyle.current.success
@Composable fun warningColor() = LocalPomStyle.current.warning

private val type = Typography().run {
    copy(
        headlineSmall = headlineSmall.copy(fontWeight = FontWeight.Bold, fontFeatureSettings = "tnum"),
        headlineMedium = headlineMedium.copy(fontWeight = FontWeight.Bold, fontFeatureSettings = "tnum"),
        titleMedium = titleMedium.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"),
        titleSmall = titleSmall.copy(fontFeatureSettings = "tnum"),
        bodyLarge = bodyLarge.copy(fontFeatureSettings = "tnum"),
        bodyMedium = bodyMedium.copy(fontFeatureSettings = "tnum"),
        bodySmall = bodySmall.copy(fontFeatureSettings = "tnum"),
        labelMedium = labelMedium.copy(fontFeatureSettings = "tnum"),
        labelLarge = labelLarge.copy(fontFeatureSettings = "tnum"),
        labelSmall = labelSmall.copy(fontFeatureSettings = "tnum")
    )
}

private fun Color.foreground() = if (luminance() > .179f) Color.Black else Color.White

@Composable fun PomTheme(preset: StylePreset, dark: Boolean, content: @Composable () -> Unit) {
    val s = remember(preset, dark) { pomStyle(preset, dark) }
    val palette = remember(s) {
        (if (dark) darkColorScheme() else lightColorScheme()).copy(
            background = s.background, onBackground = s.text, surface = s.card, onSurface = s.text,
            surfaceContainerLowest = s.background, surfaceContainerLow = s.card, surfaceContainer = s.card,
            surfaceContainerHigh = s.inset, surfaceContainerHighest = s.inset, surfaceVariant = s.inset,
            onSurfaceVariant = s.muted, outline = s.muted, outlineVariant = s.border, surfaceTint = Color.Transparent,
            primary = s.accent, onPrimary = s.accent.foreground(), primaryContainer = s.selected,
            onPrimaryContainer = s.text, secondary = s.accent, onSecondary = s.accent.foreground(),
            secondaryContainer = s.selected, onSecondaryContainer = s.text, tertiary = s.upload,
            onTertiary = s.upload.foreground(), error = s.danger, onError = s.danger.foreground(),
            inverseSurface = s.text, inverseOnSurface = s.background, inversePrimary = pomStyle(preset, !dark).accent
        )
    }
    val figures = type.headlineMedium.copy(fontSize = s.kpi, lineHeight = s.kpi * 1.2f,
        fontFamily = FontFamily.Monospace, fontWeight = if (s.industrial) FontWeight.Black else FontWeight.Bold)
    CompositionLocalProvider(LocalPomStyle provides s) {
        MaterialTheme(colorScheme = palette, typography = type.copy(headlineMedium = figures,
            headlineSmall = figures.copy(fontSize = s.kpi * .8f, lineHeight = s.kpi)),
            shapes = Shapes(s.inner, s.inner, s.shape, s.shape, s.shape), content = content)
    }
}
