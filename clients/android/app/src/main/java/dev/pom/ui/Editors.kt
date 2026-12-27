package dev.pom.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.pom.data.*
import dev.pom.ui.components.*
import java.util.UUID
import kotlinx.coroutines.*

@Composable private fun SaveDialog(title: String, dismiss: () -> Unit, save: suspend () -> Unit,
                                   fields: LazyListScope.() -> Unit) {
    val c = LocalConsole.current
    val scope = rememberCoroutineScope()
    var saving by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    AlertDialog(onDismissRequest = { if (!saving) dismiss() }, title = { Text(title) },
        text = {
            Column {
                if (error.isNotEmpty()) Text(error, color = MaterialTheme.colorScheme.error)
                LazyColumn(verticalArrangement = Arrangement.spacedBy(10.dp), content = fields)
            }
        },
        confirmButton = {
            Button({
                saving = true
                scope.launch {
                    try {
                        save()
                        c.refresh++
                        dismiss()
                    } catch (e: CancellationException) { throw e }
                    catch (e: Exception) { error = e.message ?: "保存失败" }
                    finally { saving = false }
                }
            }, enabled = !saving) { Text(if (saving) "保存中…" else "保存") }
        }, dismissButton = { TextButton(dismiss, enabled = !saving) { Text("取消") } })
}

@Composable fun PreferenceEditor(id: String, ports: List<Interface>, prefs: List<Pref>, focus: String? = null, dismiss: () -> Unit) {
    val api = LocalConsole.current.api
    val values = remember(id, focus) {
        (ports.map { p -> prefs.find { it.name == p.name } ?: Pref(p.name, "", false, false) } + prefs)
            .distinctBy { it.name }.filter { focus == null || it.name == focus }.toMutableStateList()
    }
    SaveDialog(if (focus == null) "接口精选 / 别名" else "编辑端口", dismiss, {
        // 接口全量覆盖，单口编辑时保留其他端口的偏好。
        val updated = if (focus == null) values.toList() else prefs.filterNot { it.name == focus } + values
        api.savePreferences(id, updated)
    }) {
        itemsIndexed(values, key = { _, p -> p.name }) { i, p ->
            Column {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(p.name, Modifier.weight(1f))
                    Checkbox(p.pinned, { values[i] = p.copy(pinned = it, hidden = false) })
                    Text("置顶")
                }
                OutlinedTextField(p.alias, { values[i] = p.copy(alias = it) }, singleLine = true, label = { Text("显示别名") })
                ChoiceChip(p.hidden, { values[i] = p.copy(hidden = !p.hidden, pinned = false) }) { Text("从精选中隐藏") }
            }
        }
    }
}

@Composable private fun Picker(label: String, value: String, options: Map<String, String>, pick: (String) -> Unit) {
    var show by remember { mutableStateOf(false) }
    Box {
        OutlinedButton({ show = true }, Modifier.fillMaxWidth()) { Text("$label · ${options[value] ?: value}  ▾") }
        DropdownMenu(show, { show = false }) {
            options.forEach { (id, name) ->
                DropdownMenuItem(text = { Text(name) }, onClick = { pick(id); show = false })
            }
        }
    }
}

@Composable fun LayoutEditor(topology: Topology, dismiss: () -> Unit) {
    val api = LocalConsole.current.api
    val snapshot = remember { topology }
    val zones = remember { snapshot.zones.sortedBy { it.order }.toMutableStateList() }
    val places = remember { snapshot.nodes.map { Placement(it.id, it.zone, it.parent, it.port) }.toMutableStateList() }
    val names = snapshot.nodes.associate { it.id to it.name }
    SaveDialog("编排拓扑", dismiss, {
        require(zones.all { it.name.isNotBlank() }) { "请填写房间名" }
        val parents = places.associate { it.device to it.parent }
        places.forEach {
            var id = it.device
            val seen = mutableSetOf<String>()
            while (id.isNotBlank()) {
                require(seen.add(id)) { "父节点不能形成环路" }
                id = parents[id].orEmpty()
            }
        }
        api.saveTopology(LayoutWrite(zones.mapIndexed { i, z -> z.copy(order = i + 1, name = z.name.trim()) }, places.toList()))
    }) {
        item { TextButton({ zones.add(Zone(UUID.randomUUID().toString(), "")) }) { Text("＋ 新建房间") } }
        itemsIndexed(zones, key = { _, z -> "room/${z.id}" }) { i, z ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                OutlinedTextField(z.name, { zones[i] = z.copy(name = it) }, Modifier.weight(1f),
                    singleLine = true, label = { Text("房间名") })
                TextButton({
                    zones.removeAt(i)
                    places.forEachIndexed { j, p -> if (p.zone == z.id) places[j] = p.copy(zone = "") }
                }) { Text("删除") }
            }
        }
        itemsIndexed(places, key = { _, p -> "device/${p.device}" }) { i, p ->
            Column {
                Text(names[p.device] ?: p.device, style = MaterialTheme.typography.titleMedium)
                Picker("房间", p.zone, mapOf("" to "未分组") + zones.associate { it.id to it.name }) {
                    places[i] = p.copy(zone = it)
                }
                Picker("父节点", p.parent, mapOf("" to "根节点") + (names - p.device)) {
                    places[i] = p.copy(parent = it, port = "")
                }
                OutlinedTextField(p.port, { places[i] = p.copy(port = it) }, label = { Text("上联端口") }, singleLine = true)
                val ports = snapshot.nodes.find { it.id == p.parent }?.pins.orEmpty()
                if (ports.isNotEmpty()) Choices(ports.map { it.name }, p.port) { places[i] = p.copy(port = it) }
            }
        }
    }
}
