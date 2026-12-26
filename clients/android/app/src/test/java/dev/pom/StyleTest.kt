package dev.pom

import android.content.SharedPreferences
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.unit.dp
import dev.pom.core.*
import dev.pom.ui.components.pomStyle
import java.lang.reflect.Proxy
import org.junit.Assert.*
import org.junit.Test

class StyleTest {
    @Test fun presetsHaveDistinctGeometryAndReadablePalettes() {
        val keys = listOf("linear", "bento", "zashboard", "industrial", "unifi")
        assertEquals(keys.toSet(), StylePreset.entries.map { it.key }.toSet())
        val unifi = pomStyle(StylePreset.parse(null), true)
        assertEquals(Color(0xff0b141a), unifi.background)
        assertEquals(Color(0xff34d399), unifi.download)
        assertEquals(Color(0xff38bdf8), unifi.upload)
        assertTrue(unifi.card.alpha < 1f)
        val night = keys.map { pomStyle(StylePreset.parse(it), true) }
        assertEquals(listOf(12, 22, 16, 6, 18).map { it.dp }, night.map { it.radius })
        assertEquals(4, night.map { it.gap }.distinct().size)
        assertEquals(Color(0xff0b0d10), night.first().background)
        assertEquals(Color(0xff12151b), night.first().card)
        assertEquals(Color(0xff131c2e), night[2].card)
        assertEquals(1.dp, night[3].stroke)
        assertEquals(listOf(0xff22d3ee, 0xff818cf8, 0xff38bdf8, 0xffff5722, 0xff59dfdb).map { Color(it) },
            night.map { it.accent })
        for (preset in StylePreset.entries) for (dark in listOf(true, false)) {
            val s = pomStyle(preset, dark)
            assertNotEquals(s.card, s.background)
            assertNotEquals(s.download, s.upload)
            for (ink in listOf(s.text, s.muted, s.accent, s.download, s.upload, s.success, s.warning, s.danger)) {
                val a = ink.luminance() + .05f
                val b = s.card.luminance() + .05f
                assertTrue("$preset $dark $ink", maxOf(a, b) / minOf(a, b) >= 4.5f)
            }
        }
    }

    @Test fun preferencesSurviveReopeningAndRespectLegacyAppearance() {
        val data = mutableMapOf<String, String>()
        val prefs = Proxy.newProxyInstance(javaClass.classLoader,
            arrayOf(SharedPreferences::class.java, SharedPreferences.Editor::class.java)) { proxy, method, args ->
            when (method.name) {
                "getString" -> data[args[0]] ?: args[1]
                "edit" -> proxy
                "putString" -> { data[args[0] as String] = args[1] as String; proxy }
                "apply" -> null
                else -> error(method.name)
            }
        } as SharedPreferences
        val store = SettingsStore(prefs)
        assertEquals(StylePreset.UNIFI, store.style)
        assertEquals(Appearance.SYSTEM, store.appearance)
        data["theme"] = "深色"
        assertEquals(Appearance.DARK, store.appearance)
        for (style in StylePreset.entries) for (mode in Appearance.entries) {
            store.style = style
            store.appearance = mode
            assertEquals(style.key, data["style"])
            assertEquals(mode.key, data["appearance"])
            assertEquals(style, SettingsStore(prefs).style)
            assertEquals(mode, SettingsStore(prefs).appearance)
        }
        data["appearance"] = "invalid"
        data["style"] = "invalid"
        assertEquals(Appearance.SYSTEM, store.appearance)
        assertEquals(StylePreset.UNIFI, store.style)
    }
}
