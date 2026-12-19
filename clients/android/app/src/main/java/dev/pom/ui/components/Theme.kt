package dev.pom.ui.components

import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

private val LocalNight = staticCompositionLocalOf { false }
@Composable fun successColor() = if (LocalNight.current) Color(0xff61dfac) else Color(0xff087044)
@Composable fun warningColor() = if (LocalNight.current) Color(0xffffcf65) else Color(0xff875300)

private val darkPalette = darkColorScheme(
    background = Color(0xff0c121b), surface = Color(0xff101824),
    surfaceContainer = Color(0xff16212e), surfaceContainerHigh = Color(0xff202e3d),
    surfaceVariant = Color(0xff263646), outlineVariant = Color(0xff324153),
    onSurface = Color(0xffedf4ff), onBackground = Color(0xffedf4ff), onSurfaceVariant = Color(0xffb2c2d5),
    primary = Color(0xff5bdcef), onPrimary = Color(0xff003640),
    primaryContainer = Color(0xff103f4d), onPrimaryContainer = Color(0xffa2f3ff),
    secondaryContainer = Color(0xff1d4557), onSecondaryContainer = Color(0xffbdefff),
    tertiary = Color(0xffc6abff), error = Color(0xffff9399)
)
private val lightPalette = lightColorScheme(
    background = Color(0xfff2f6fa), surface = Color.White,
    surfaceContainer = Color.White, surfaceContainerHigh = Color(0xffe9f0f7),
    surfaceVariant = Color(0xffe5edf6), outlineVariant = Color(0xffd8e2ec),
    onSurface = Color(0xff112339), onBackground = Color(0xff112339), onSurfaceVariant = Color(0xff485b70),
    primary = Color(0xff006779), onPrimary = Color.White,
    primaryContainer = Color(0xffd3f5fb), onPrimaryContainer = Color(0xff004753),
    secondaryContainer = Color(0xffd8eff8), onSecondaryContainer = Color(0xff074657),
    tertiary = Color(0xff693bb6), error = Color(0xffb52137)
)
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

@Composable fun PomTheme(dark: Boolean, content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalNight provides dark) {
        MaterialTheme(colorScheme = if (dark) darkPalette else lightPalette, typography = type,
            shapes = Shapes(medium = RoundedCornerShape(14.dp), large = RoundedCornerShape(20.dp)),
            content = content)
    }
}
