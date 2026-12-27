package dev.pom

import android.os.Bundle
import androidx.compose.foundation.background
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.graphics.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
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
            var preset by remember { mutableStateOf(store.style) }
            var appearance by remember { mutableStateOf(store.appearance) }
            val dark = when (appearance) {
                Appearance.DARK -> true
                Appearance.LIGHT -> false
                Appearance.SYSTEM -> isSystemInDarkTheme()
            }
            LaunchedEffect(dark) {
                val bars = androidx.activity.SystemBarStyle.auto(0, 0) { dark }
                enableEdgeToEdge(bars, bars)
            }
            PomTheme(preset, dark) {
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
                            SettingsScreen(config, settings != null, warning, appearance,
                                { preset = it; store.style = it },
                                { appearance = it; store.appearance = it }) { value ->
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
private val targets = mapOf("openclash" to 1, "pve" to 2, "truenas" to 3, "mikrotik" to 4, "openwrt" to 4, "snmp" to 4)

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
    val style = LocalPomStyle.current
    Scaffold(modifier = Modifier.oceanBackground(style), containerColor = Color.Transparent, contentColor = style.text,
        snackbarHost = { SnackbarHost(snack) }, bottomBar = {
            if (!wide && saved) FloatingTabs(if (managing) -1 else page, ::go)
        }) { padding ->
        Row(Modifier.padding(padding).consumeWindowInsets(padding).imePadding()) {
            if (wide && saved) NavigationRail(containerColor = style.card) {
                labels.forEachIndexed { i, name ->
                    NavigationRailItem(page == i, { go(i) }, { Icon(icons[i], name, Modifier.size(21.dp)) },
                        colors = NavigationRailItemDefaults.colors(selectedIconColor = style.accent,
                            selectedTextColor = style.accent, indicatorColor = style.selected,
                            unselectedIconColor = style.muted, unselectedTextColor = style.muted), label = { Text(name) })
                }
            }
            Column(Modifier.weight(1f)) {
                DashboardBar(page, saved, connected, managing, { managing = it }) { c.refresh++ }
                if (c.busy) LinearProgressIndicator(Modifier.fillMaxWidth())
                val devices = overview?.devices.orEmpty()
                var topology by remember { mutableStateOf<Topology?>(null) }
                var problem by remember { mutableStateOf("") }
                if (saved && !managing && page in listOf(0, 4)) {
                    LaunchedEffect(c.refresh, owner) {
                        owner.lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
                            c.ws.overview.collect {
                                try {
                                    topology = c.api.topology()
                                    problem = ""
                                } catch (e: CancellationException) { throw e }
                                catch (e: Exception) { problem = e.message ?: "拓扑读取失败" }
                            }
                        }
                    }
                }
                fun open(d: Device) {
                    selected = d.id
                    page = targets[d.type] ?: 4
                }
                if (managing) DeviceManager() else key(page) {
                    when (page) {
                        6 -> settings()
                        0 -> overview?.let { OverviewScreen(it, topology, ::open) }
                            ?: Text("等待总览，连接失败时请检查设置或刷新", Modifier.padding(16.dp))
                        4 -> NetworkHub(devices, topology, problem, selected, { selected = "" }, ::open)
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

internal fun Modifier.oceanBackground(style: PomStyle): Modifier {
    if (style.preset != StylePreset.UNIFI) return background(style.background)
    return drawWithCache {
        val depths = if (style.dark) listOf(Color(0xFF102938), style.background, Color(0xFF07111D))
            else listOf(Color(0xFFD6F1F6), style.background, Color(0xFFF5FAFE))
        val sea = Brush.verticalGradient(depths)
        val glow = Brush.radialGradient(listOf(style.accent.copy(.10f), style.accent.copy(0f)),
            center = Offset(size.width * .91f, size.height * .09f), radius = size.minDimension * .88f)
        onDrawBehind {
            drawRect(sea)
            drawRect(glow)
        }
    }
}

@Composable internal fun DashboardBar(page: Int, saved: Boolean, connected: Boolean, managing: Boolean,
                                      manage: (Boolean) -> Unit, refresh: () -> Unit) {
    val s = LocalPomStyle.current
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val compact = maxWidth / LocalDensity.current.fontScale < 350.dp
        Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(start = if (managing) 4.dp else s.padding, end = 4.dp),
            verticalAlignment = Alignment.CenterVertically) {
            if (managing) IconButton({ manage(false) }) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "返回") }
            Text(if (managing) "设备管理" else titles[page], Modifier.weight(1f),
                style = if (compact) MaterialTheme.typography.titleMedium else MaterialTheme.typography.titleLarge,
                fontWeight = androidx.compose.ui.text.font.FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (saved) {
                val state = if (connected) "实时" else "重连中"
                if (compact) Box(Modifier.padding(horizontal = 10.dp).size(9.dp)
                    .background(if (connected) s.success else s.warning, CircleShape)
                    .semantics { contentDescription = state })
                else Badge(state, connected)
                if (!managing && (page == 0 || page == 6)) {
                    if (compact) IconButton({ manage(true) }) { Icon(Icons.AutoMirrored.Filled.List, "设备管理") }
                    else TextButton({ manage(true) }) {
                        Icon(Icons.AutoMirrored.Filled.List, null, Modifier.size(18.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("设备管理", maxLines = 1)
                    }
                }
                IconButton(refresh) { Icon(Icons.Default.Refresh, "刷新") }
            }
        }
    }
}

@Composable internal fun FloatingTabs(page: Int, go: (Int) -> Unit) {
    val s = LocalPomStyle.current
    BoxWithConstraints(Modifier.fillMaxWidth().windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.displayCutout).only(
        WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom)).padding(top = 6.dp, bottom = 10.dp),
        contentAlignment = Alignment.Center) {
        val tight = maxWidth < 360.dp
        val showLabels = maxWidth / LocalDensity.current.fontScale >= 260.dp
        Surface(Modifier.padding(horizontal = if (tight) 6.dp else 12.dp).widthIn(max = 520.dp).fillMaxWidth(),
            shape = CircleShape, color = s.card.copy(alpha = .96f), border = s.outline, shadowElevation = 12.dp) {
            Row(Modifier.padding(horizontal = if (tight) 4.dp else 8.dp, vertical = 5.dp)) {
                labels.forEachIndexed { i, name ->
                    val active = page == i
                    val ink = if (active) s.accent else s.muted
                    Column(Modifier.weight(1f).heightIn(min = 48.dp).selectable(active, role = Role.Tab) { go(i) },
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                        Box(Modifier.widthIn(max = 50.dp).fillMaxWidth(.91f).height(30.dp)
                            .background(if (active) s.selected else Color.Transparent, CircleShape),
                            contentAlignment = Alignment.Center) {
                            Icon(icons[i], if (showLabels) null else name, Modifier.size(20.dp), tint = ink)
                        }
                        if (showLabels) Text(name, color = ink, style = MaterialTheme.typography.labelSmall, maxLines = 1)
                    }
                }
            }
        }
    }
}
