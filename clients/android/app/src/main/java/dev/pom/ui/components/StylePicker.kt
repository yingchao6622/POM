package dev.pom.ui.components

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import dev.pom.core.*

@Composable fun StylePicker(appearance: Appearance, choose: (StylePreset) -> Unit, change: (Appearance) -> Unit) {
    val s = LocalPomStyle.current
    Panel("主题风格") {
        Row(Modifier.fillMaxWidth().background(s.inset, s.inner).padding(3.dp)) {
            Appearance.entries.forEach { mode ->
                val active = appearance == mode
                Box(Modifier.weight(1f).background(if (active) s.card else s.inset, s.inner)
                    .selectable(active, role = Role.RadioButton) { change(mode) }.heightIn(min = 44.dp),
                    contentAlignment = Alignment.Center) {
                    Text(mode.label, color = if (active) s.accent else s.muted, style = MaterialTheme.typography.labelLarge)
                }
            }
        }
        (listOf(listOf(StylePreset.UNIFI)) + StylePreset.entries.drop(1).chunked(2)).forEach { pair ->
            Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(s.gap)) {
                pair.forEach { preset ->
                    val preview = remember(preset, s.dark) { pomStyle(preset, s.dark) }
                    val active = s.preset == preset
                    Surface(Modifier.weight(1f).fillMaxHeight().selectable(active, role = Role.RadioButton) { choose(preset) },
                        shape = preview.shape, color = preview.background,
                        border = if (active) BorderStroke(2.dp, preview.accent) else preview.outline) {
                        Column(Modifier.padding(10.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
                            Surface(shape = preview.inner, color = preview.card, border = preview.outline) {
                                Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                                        Box(Modifier.fillMaxWidth(.63f).height(7.dp).background(preview.accent, preview.inner))
                                        Box(Modifier.fillMaxWidth(.87f).height(5.dp).background(preview.muted, preview.inner))
                                    }
                                    Row(horizontalArrangement = Arrangement.spacedBy(3.dp), verticalAlignment = Alignment.Bottom) {
                                        listOf(preview.download, preview.upload, preview.accent).forEachIndexed { i, color ->
                                            Box(Modifier.size(7.dp, (11 + i * 6).dp).background(color, preview.inner))
                                        }
                                    }
                                }
                            }
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(preset.label + if (preset == StylePreset.UNIFI) " · 推荐" else "", Modifier.weight(1f), color = preview.text, style = MaterialTheme.typography.labelMedium)
                                if (active) Icon(Icons.Default.Check, "已选中", Modifier.size(16.dp), tint = preview.accent)
                            }
                        }
                    }
                }
            }
        }
    }
}
