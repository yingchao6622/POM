package dev.pom

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.ui.platform.*
import androidx.compose.ui.unit.dp
import androidx.lifecycle.*
import androidx.lifecycle.compose.LocalLifecycleOwner
import dev.pom.core.*
import dev.pom.data.*
import dev.pom.ui.*
import dev.pom.ui.components.*
import dev.pom.widget.PomWidgetProvider
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.filterNotNull
import java.time.LocalTime
import java.time.format.DateTimeFormatter

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val store = SettingsStore(this)
        setContent {
            var theme by remember { mutableStateOf(store.theme) }
            val dark = when (theme) { "深色" -> true; "浅色" -> false; else -> isSystemInDarkTheme() }
            PomTheme(dark) {
                var settings by remember { mutableStateOf<Settings?>(null) }
                var ready by remember { mutableStateOf(false) }
                var warning by remember { mutableStateOf("") }
                LaunchedEffect(Unit) {
                    settings = withContext(Dispatchers.IO) { runCatching { store.load() } }.getOrElse {
                        warning = "无法解密旧配置，请重新输入"
                        null
                    }
                    ready = true
                }
                if (ready) key(settings) {
                    val config = remember { settings ?: Settings() }
                    val scope = rememberCoroutineScope()
                    val c = remember {
                        val api = ApiClient(config.address, config.token)
                        Console(api, WsClient(api), scope)
                    }
                    CompositionLocalProvider(LocalConsole provides c) {
                        Dashboard(settings != null) {
                            SettingsScreen(config, settings != null, warning, theme, {
                                theme = it
                                store.theme = it
                            }) { value ->
                                withContext(Dispatchers.IO) { store.save(value) }
                                PomWidgetProvider.publish(this@MainActivity, null)
                                warning = ""
                                settings = value
                            }
                        }
                    }
                }
            }
        }
    }
}

private val labels = listOf("总览", "代理", "PVE", "存储", "网络", "统计", "设置")
private val titles = listOf("POM", "OpenClash", "Proxmox VE", "TrueNAS", "网络", "历史统计", "设置")
private val icons = listOf(Icons.Default.Home, Icons.AutoMirrored.Filled.Send, Icons.AutoMirrored.Filled.List, Icons.Default.Info,
    Icons.Default.Share, Icons.Default.DateRange, Icons.Default.Settings)
private val targets = mapOf("openclash" to 1, "pve" to 2, "truenas" to 3, "mikrotik" to 4, "openwrt" to 4)

@Composable private fun Dashboard(saved: Boolean, settings: @Composable () -> Unit) {
    val c = LocalConsole.current
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    var page by rememberSaveable(saved) { mutableIntStateOf(if (saved) 0 else 6) }
    var selected by rememberSaveable { mutableStateOf("") }
    var overview by remember { mutableStateOf<Overview?>(null) }
    val connected by c.ws.connected.collectAsState()
    val snack = remember { SnackbarHostState() }
    LaunchedEffect(c.message) {
        if (c.message.isNotEmpty()) { snack.showSnackbar(c.message); c.message = "" }
    }
    if (saved) {
        LaunchedEffect(owner) {
            owner.lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
                launch { c.ws.connect() }
                c.ws.overview.filterNotNull().collect { overview = it }
            }
        }
        LaunchedEffect(c.refresh) {
            try { overview = c.api.overview() }
            catch (e: CancellationException) { throw e }
            catch (e: Exception) { c.message = e.message ?: "连接失败" }
        }
        LaunchedEffect(overview) {
            overview?.summary?.let {
                val now = LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm"))
                PomWidgetProvider.publish(context, "POM   $now   在线 ${it.devicesOnline}/${it.devicesTotal}  告警 ${it.alertsCount}\n↓ ${rate(it.openclashDownBps)}  ↑ ${rate(it.openclashUpBps)}")
            }
        }
    }
    var managing by rememberSaveable { mutableStateOf(false) }
    BackHandler(saved && (managing || page != 0)) {
        if (managing) managing = false else page = 0
    }
    val wide = LocalConfiguration.current.screenWidthDp >= 700
    fun go(i: Int) { managing = false; selected = ""; page = i }
    Scaffold(snackbarHost = { SnackbarHost(snack) }, bottomBar = {
        if (!wide && saved) NavigationBar {
            labels.forEachIndexed { i, name ->
                NavigationBarItem(page == i, { go(i) }, { Icon(icons[i], name) }, label = { Text(name, maxLines = 1) })
            }
        }
    }) { padding ->
        Row(Modifier.padding(padding).imePadding()) {
            if (wide && saved) NavigationRail {
                labels.forEachIndexed { i, name ->
                    NavigationRailItem(page == i, { go(i) }, { Icon(icons[i], name) }, label = { Text(name) })
                }
            }
            Column(Modifier.weight(1f)) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (managing) IconButton({ managing = false }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "返回") }
                    Text(if (managing) "设备管理" else titles[page], Modifier.weight(1f), style = MaterialTheme.typography.headlineSmall)
                    if (saved) {
                        if (!managing && (page == 0 || page == 6)) {
                            IconButton({ managing = true }) { Icon(Icons.AutoMirrored.Filled.List, "设备管理") }
                        }
                        Badge(if (connected) "实时" else "重连中", connected)
                        IconButton({ c.refresh++ }) { Icon(Icons.Default.Refresh, "刷新") }
                    }
                }
                if (c.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                val devices = overview?.devices.orEmpty()
                if (!managing && (page == 0 || page == 6)) {
                    FilledTonalButton(
                        onClick = { managing = true },
                        enabled = saved,
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp)
                    ) {
                        Icon(Icons.AutoMirrored.Filled.List, null)
                        Spacer(Modifier.width(8.dp))
                        Text(if (saved) "设备管理" else "设备管理 · 请先保存后端连接")
                    }
                }
                if (managing) DeviceManager() else key(page) {
                    when (page) {
                        6 -> settings()
                        0 -> overview?.let { OverviewScreen(it) { d ->
                            selected = d.id
                            page = targets[d.type] ?: 0
                        } } ?: Text("等待总览，连接失败时请检查设置或刷新", Modifier.padding(16.dp))
                        4 -> NetworkScreen(devices, selected)
                        5 -> MetricsScreen(devices)
                        else -> DevicePicker(devices.filter { targets[it.type] == page }, selected) { id ->
                            when (page) {
                                1 -> OpenClashScreen(id)
                                2 -> PveScreen(id)
                                3 -> TrueNasScreen(id)
                            }
                        }
                    }
                }
            }
        }
    }
}
