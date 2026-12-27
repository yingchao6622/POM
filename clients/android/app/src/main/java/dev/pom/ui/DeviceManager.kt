package dev.pom.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.dp
import dev.pom.data.*
import dev.pom.ui.components.*
import kotlinx.coroutines.*
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

@Composable fun DeviceManager() {
    val c = LocalConsole.current
    val scope = rememberCoroutineScope()
    var editor by remember { mutableStateOf<DeviceConfig?>(null) }
    val testing = remember { mutableStateMapOf<String, Boolean>() }
    val failures = remember { mutableStateMapOf<String, String>() }
    val results = remember { mutableStateMapOf<String, DeviceTest>() }
    Load(Unit, fetch = { deviceConfigs() }) { devices ->
        Page {
            item {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("已启用 ${devices.count { it.enabled }} / ${devices.size}", Modifier.weight(1f))
                    Button({ editor = DeviceConfig("", "pve", "") }, shape = LocalPomStyle.current.inner, enabled = !c.busy) { Text("新增设备") }
                }
            }
            if (devices.isEmpty()) item { Text("暂无已保存的设备。模拟设备不会出现在这里。") }
            items(devices, key = { it.id }) { d ->
                val busy = testing[d.id] == true
                Panel(d.name.ifBlank { d.id }) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Pill(d.type.uppercase(), LocalPomStyle.current.accent)
                            Text(d.id, style = MaterialTheme.typography.bodySmall, color = LocalPomStyle.current.muted)
                        }
                        Text(if (d.enabled) "已启用" else "已停用")
                        Switch(d.enabled, { enabled ->
                            c.run { updateDevice(d.copy(enabled = enabled)) }
                        }, enabled = !busy && !c.busy)
                    }
                    Text(d.url, style = MaterialTheme.typography.bodyMedium)
                    if (d.insecure) Pill("已跳过证书验证", warningColor())
                    if (busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                    failures[d.id]?.let {
                        Badge("测试请求失败", false)
                        FormError(it)
                    }
                    results[d.id]?.let {
                        Badge(if (it.online) "在线 · ${it.latencyMs} ms" else "离线 · ${it.latencyMs} ms", it.online)
                        if (it.error.isNotBlank()) FormError(it.error)
                    }
                    if (!busy && !c.busy) Strip {
                        FilledTonalButton({
                            testing[d.id] = true
                            results.remove(d.id)
                            failures.remove(d.id)
                            scope.launch {
                                try { results[d.id] = c.api.testDevice(d.id) }
                                catch (e: CancellationException) { throw e }
                                catch (e: Exception) { failures[d.id] = e.message ?: "请求失败" }
                                finally { testing.remove(d.id) }
                            }
                        }) { Text("测试连接") }
                        TextButton({ editor = d }) { Text("编辑") }
                        Confirm("删除", "删除 ${d.name}（${d.id}）并停止采集？历史指标与告警会保留。") {
                            c.run("设备已删除") { deleteDevice(d.id); results.remove(d.id); failures.remove(d.id) }
                        }
                    } else if (busy) Text("正在测试连接…")
                }
            }
        }
    }
    editor?.let { device ->
        DeviceEditor(device, { editor = null }) {
            results.remove(it)
            failures.remove(it)
            editor = null
            c.refresh++
            c.message = "设备已保存"
        }
    }
}

@Composable private fun DeviceEditor(initial: DeviceConfig, dismiss: () -> Unit, saved: (String) -> Unit) {
    val api = LocalConsole.current.api
    val scope = rememberCoroutineScope()
    val editing = initial.id.isNotEmpty()
    var d by remember { mutableStateOf(initial) }
    var secret by remember(d.type) { mutableStateOf("") }
    var saving by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf("") }
    val (label, stored) = when (d.type) {
        "pve", "openclash" -> "Token" to d.hasToken
        "truenas" -> "API Key" to d.hasApiKey
        else -> "密码" to d.hasPassword
    }
    val url = d.url.trim().toHttpUrlOrNull()
    val isSwitch = d.type == "snmp"
    val params = d.snmp ?: Snmp("v2c")
    val reuse = editing && initial.snmp?.version == params.version
    val reusePrivacy = reuse && initial.snmp?.privacy in listOf("DES", "AES")
    val target = if (isSwitch) switchAddress(d.url) else null
    val scroll = rememberScrollState()
    val validCredentials = !isSwitch || if (params.version == "v2c") reuse || !params.community.isNullOrBlank()
        else !params.username.isNullOrBlank() && params.username.toByteArray().size <= 32 &&
            validPass(params.authPass, reuse) &&
            (params.privacy in listOf(null, "NONE") || validPass(params.privPass, reusePrivacy))
    val validUrl = if (isSwitch) target != null else d.url.trim().substringBefore("://").lowercase() in listOf("http", "https") &&
        url != null && url.username.isEmpty() && url.password.isEmpty() &&
        url.query == null && url.fragment == null && !d.url.substringAfter("://").substringBefore('/').contains('@')
    val validId = d.id.isNotBlank() && d.id.trim() !in listOf(".", "..") && d.id.none { it.isWhitespace() || it in "/\\#?" }
    AlertDialog(onDismissRequest = { if (!saving) dismiss() },
        title = { Text(if (editing) "编辑设备" else "新增设备") },
        text = {
            Column(Modifier.fillMaxWidth().verticalScroll(scroll), verticalArrangement = Arrangement.spacedBy(LocalPomStyle.current.gap)) {
                if (error.isNotEmpty()) FormError(error)
                Box {
                    var expanded by remember { mutableStateOf(false) }
                    OutlinedButton({ expanded = true }, Modifier.fillMaxWidth(), enabled = !saving) {
                        Text("设备类型  ·  ${d.type.uppercase()}   ▾")
                    }
                    DropdownMenu(expanded, { expanded = false }) {
                        for (type in listOf("pve", "truenas", "mikrotik", "openwrt", "openclash", "snmp")) {
                            DropdownMenuItem(text = { Text(type.uppercase()) }, onClick = {
                                if (type != d.type) d = d.copy(type = type, username = "", snmp = null)
                                expanded = false
                            })
                        }
                    }
                }
                OutlinedTextField(d.id, { d = d.copy(id = it) }, label = { Text("设备 ID") },
                    singleLine = true, enabled = !editing && !saving, isError = d.id.isNotEmpty() && !validId)
                if (d.id.isNotEmpty() && !validId) Text("请使用单段 ID，不能包含空格、斜杠、# 或 ?", color = MaterialTheme.colorScheme.error)
                OutlinedTextField(d.name, { d = d.copy(name = it) }, label = { Text("名称（默认同 ID）") },
                    singleLine = true, enabled = !saving)
                OutlinedTextField(d.url, { d = d.copy(url = it) }, Modifier.fillMaxWidth(),
                    label = { Text(if (isSwitch) "交换机地址" else "HTTP(S) 根地址") },
                    placeholder = { Text(if (isSwitch) "192.168.1.10" else "https://example.com") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                    singleLine = true, enabled = !saving, isError = d.url.isNotBlank() && !validUrl)
                if (d.url.isNotBlank() && !validUrl) FormError(if (isSwitch)
                    "请输入 IP 或主机名，端口范围为 1–65535。示例 192.168.1.10:161"
                    else "请输入完整服务地址，去掉账号、密码、查询串和片段")
                if (isSwitch) {
                    if (validUrl || d.url.isBlank()) Text(target ?: "可直接输入 IP，默认端口 161",
                        color = LocalPomStyle.current.muted, style = MaterialTheme.typography.bodySmall)
                    SnmpFields(params, reuse, reusePrivacy, !saving) { d = d.copy(snmp = it) }
                } else {
                    if (d.type !in listOf("pve", "openclash")) {
                        OutlinedTextField(d.username, { d = d.copy(username = it) }, label = { Text("用户名") },
                            singleLine = true, enabled = !saving)
                    }
                    OutlinedTextField(secret, { secret = it }, label = { Text(label) },
                        supportingText = { Text(if (stored) "已设置，留空保留原值" else "尚未设置") },
                        visualTransformation = PasswordVisualTransformation(), singleLine = true, enabled = !saving)
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("启用采集", Modifier.weight(1f))
                    Switch(d.enabled, { d = d.copy(enabled = it) }, enabled = !saving)
                }
                if (!isSwitch) Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("跳过证书验证（不安全）", Modifier.weight(1f))
                    Switch(d.insecure, { d = d.copy(insecure = it) }, enabled = !saving)
                }
            }
        },
        confirmButton = {
            val focus = LocalFocusManager.current
            Button({
                saving = true
                focus.clearFocus()
                error = ""
                val config = d.copy(id = d.id.trim(), name = d.name.trim(), url = target ?: d.url.trim(),
                    snmp = params.takeIf { isSwitch }, insecure = !isSwitch && d.insecure)
                scope.launch {
                    try {
                        if (editing) api.updateDevice(config, secret) else api.createDevice(config, secret)
                        saved(config.id)
                    } catch (e: CancellationException) { throw e }
                    catch (e: Exception) {
                        error = e.message ?: "保存失败"
                        scroll.scrollTo(0)
                    }
                    finally { saving = false }
                }
            }, enabled = !saving && validUrl && validId && validCredentials) { Text(if (saving) "保存中…" else "保存") }
        }, dismissButton = { TextButton(dismiss, enabled = !saving) { Text("取消") } })
}

@Composable private fun FormError(message: String) {
    val s = LocalPomStyle.current
    Text(message, Modifier.fillMaxWidth().background(s.danger.copy(.09f), s.inner).padding(10.dp)
        .semantics { liveRegion = LiveRegionMode.Polite }, softWrap = true,
        style = MaterialTheme.typography.bodyMedium, color = s.danger)
}

internal fun validPass(value: String?, stored: Boolean) =
    if (value.isNullOrBlank()) stored else value.codePointCount(0, value.length) >= 8

internal fun switchAddress(value: String): String? {
    val input = value.trim().removeSuffix("/")
    val scheme = input.substringBefore("://", "snmp").lowercase()
    if (scheme !in setOf("snmp", "udp", "http", "https")) return null
    val raw = input.substringAfter("://")
    if (raw.isEmpty() || raw.any { it in "/@?#\\%" || it.isWhitespace() }) return null
    val host = if (!raw.startsWith('[') && raw.count { it == ':' } > 1) "[$raw]" else raw
    val port = host.substringAfterLast(']').substringAfter(':', "161")
    if (port.any { !it.isDigit() } || port.toIntOrNull() !in 1..65535) return null
    val parsed = "http://$host".toHttpUrlOrNull() ?: return null
    val address = parsed.host
    if (address.all { it.isDigit() || it == '.' } &&
        (address.split('.').size != 4 || address.split('.').any { it.toIntOrNull() !in 0..255 })) return null
    val name = if (':' in address) "[$address]" else address
    return "$scheme://$name:$port"
}

@Composable private fun SnmpFields(s: Snmp, reuse: Boolean, reusePrivacy: Boolean, enabled: Boolean, change: (Snmp) -> Unit) {
    Choices(listOf("v2c", "v3"), s.version) { if (enabled && it != s.version) change(Snmp(it)) }
    @Composable fun password(label: String, value: String?, stored: Boolean, edit: (String) -> Unit) {
        OutlinedTextField(value.orEmpty(), edit, Modifier.fillMaxWidth(), label = { Text(label) },
            supportingText = { Text(if (stored) "至少 8 位（编辑留空保留原值）" else "至少 8 位") },
            isError = !value.isNullOrEmpty() && !validPass(value, stored),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            singleLine = true, enabled = enabled, visualTransformation = PasswordVisualTransformation())
    }
    if (s.version == "v2c") {
        OutlinedTextField(s.community.orEmpty(), { change(s.copy(community = it)) }, Modifier.fillMaxWidth(),
            label = { Text("团体名") }, singleLine = true, enabled = enabled,
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
            visualTransformation = PasswordVisualTransformation())
        if (reuse) Text("编辑留空保留原值", style = MaterialTheme.typography.bodySmall)
    } else {
        val tooLong = s.username.orEmpty().toByteArray().size > 32
        OutlinedTextField(s.username.orEmpty(), { change(s.copy(username = it)) }, Modifier.fillMaxWidth(),
            label = { Text("用户名") }, singleLine = true, enabled = enabled, isError = tooLong)
        if (tooLong) FormError("用户名不能超过 32 字节")
        Text("认证协议")
        Choices(listOf("MD5", "SHA", "SHA256"), s.auth ?: "SHA") { if (enabled) change(s.copy(auth = it)) }
        password("认证密码", s.authPass, reuse) { change(s.copy(authPass = it)) }
        Text("加密协议")
        Choices(listOf("NONE", "DES", "AES"), s.privacy ?: "NONE") { if (enabled) change(s.copy(privacy = it)) }
        if (s.privacy in listOf("DES", "AES")) {
            password("加密密码", s.privPass, reusePrivacy) { change(s.copy(privPass = it)) }
        }
    }
}
