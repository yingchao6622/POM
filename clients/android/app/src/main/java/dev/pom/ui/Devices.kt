package dev.pom.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.pom.data.*
import dev.pom.ui.components.*
import kotlinx.coroutines.flow.filter

private val actions = mapOf("启动" to "start", "关机" to "shutdown", "重启" to "reboot",
    "挂起" to "suspend", "恢复" to "resume", "强制停止" to "stop")

@Composable fun PveScreen(id: String) {
    val c = LocalConsole.current
    var node by remember { mutableStateOf("全部") }
    var kind by remember { mutableStateOf("全部") }
    var query by remember { mutableStateOf("") }
    Load(id, live = true, fetch = { cluster(id) }) { cluster ->
        val nodes = cluster.nodes
        val guests = cluster.resources
        val shown = guests.filter {
            (node == "全部" || it.node == node) && (kind == "全部" || it.type == kind) &&
                "${it.vmid} ${it.name} ${it.status}".contains(query, true)
        }
        Page {
            item {
                Panel("集群  /  ${nodes.count { it.status == "online" }} / ${nodes.size} 节点在线") {
                    Strip {
                        Pill("${guests.count { it.type == "qemu" }} VM", LocalPomStyle.current.download)
                        Pill("${guests.count { it.type == "lxc" }} LXC", LocalPomStyle.current.upload)
                        Pill("${guests.count { it.status == "running" }} 运行中", successColor())
                    }
                    Usage("内存", nodes.sumOf { it.memUsed }, nodes.sumOf { it.memTotal })
                    Choices(listOf("全部") + nodes.map { it.name }, node) { node = it }
                }
            }
            items(nodes.filter { node == "全部" || it.name == node }) { n ->
                Panel(n.name) {
                    Badge(n.status, n.status == "online")
                    Text("${duration(n.uptime)}  ·  负载 ${n.loadAvg.joinToString()}")
                    Meter("CPU", n.cpuPct)
                    Usage("内存", n.memUsed, n.memTotal)
                    Usage("磁盘", n.diskUsed, n.diskTotal)
                    cluster.storages.filter { it.node == n.name }.forEach { Usage(it.storage, it.disk, it.maxdisk) }
                }
            }
            item { HistoryPanel(id, if (node == "全部") listOf("cpu_pct", "mem_pct", "disk_pct", "load_1m")
                else listOf("pve.node.$node.cpu_pct", "pve.node.$node.mem_pct")) }
            item {
                Column {
                    Choices(listOf("全部", "qemu", "lxc"), kind) { kind = it }
                    OutlinedTextField(query, { query = it }, Modifier.fillMaxWidth(), label = { Text("名称 / VMID / 状态 · ${shown.size} 项") }, singleLine = true)
                }
            }
            items(shown, key = { "vm-${it.node}-${it.vmid}" }) { vm ->
                Panel("${vm.vmid}   ${vm.name}   /   ${vm.type}") {
                    Badge("${vm.node} · ${vm.status}", vm.status == "running")
                    Meter("CPU", vm.cpuPct)
                    Usage("内存", vm.memUsed, vm.memTotal)
                    Text("↓ ${bytes(vm.netIn)}   ↑ ${bytes(vm.netOut)}   ·   ${duration(vm.uptime)}")
                    Strip {
                        actions.forEach { (label, op) ->
                            Confirm(label, "$id / ${vm.node} / ${vm.vmid} ${vm.name}\n将执行$label，可能中断服务。") {
                                c.run("已提交$label") { action(id, vm, op) }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable fun TrueNasScreen(id: String) {
    val c = LocalConsole.current
    Load(id, live = true, fetch = { nas(id) }) { nas ->
        Page {
            item {
                Panel("${nas.hostname}  /  ${nas.version}") {
                    Strip {
                        Pill("${nas.pools.count { it.healthy }}/${nas.pools.size} 池健康",
                            if (nas.pools.all { it.healthy }) successColor() else warningColor())
                        Text("运行 ${duration(nas.uptimeSec)}", style = MaterialTheme.typography.bodySmall)
                    }
                    Meter("CPU", nas.cpuPct)
                    Usage("内存", nas.memUsed, nas.memTotal)
                }
            }
            items(nas.pools) { pool ->
                Panel("ZFS   /   ${pool.name}") {
                    Badge(pool.status, pool.healthy)
                    Meter("${bytes(pool.usedBytes)} / ${bytes(pool.totalBytes)}", pool.usedPct)
                }
            }
            item { HistoryPanel(id, listOf("cpu_pct", "mem_pct") + nas.pools.map { "truenas.pool.${it.name}.used_pct" }) }
            items(nas.alerts) { alert ->
                Panel("${alert.level}   ·   ${time(alert.datetime)}") {
                    Text(alert.formatted)
                    if (alert.dismissed) Text("已忽略")
                    else OutlinedButton({ c.run { dismiss(id, alert.uuid) } }) { Text("忽略告警") }
                }
            }
            items(nas.disks) { disk ->
                Panel("${disk.name}   ·   ${disk.model}") {
                    Text("${bytes(disk.sizeBytes)}   ·   ${disk.serial}")
                    Text("${number(disk.tempC)} °C    SMART   ${disk.smartStatus.ifBlank { "未知" }}")
                }
            }
        }
    }
}

@Composable fun NetworkScreen(devices: List<Device>, initial: String) {
    val tabs = listOf("mikrotik", "openwrt")
    var tab by remember { mutableIntStateOf(tabs.indexOf(devices.find { it.id == initial }?.type
        ?: devices.firstOrNull { it.type in tabs }?.type).coerceAtLeast(0)) }
    TabRow(tab, containerColor = LocalPomStyle.current.background, contentColor = LocalPomStyle.current.accent) {
        listOf("MikroTik v7", "OpenWrt").forEachIndexed { i, name ->
            Tab(tab == i, { tab = i }, text = { Text(name) })
        }
    }
    DevicePicker(devices.filter { it.type == tabs[tab] }, initial) { id ->
        if (tab == 0) Load(id, live = true, fetch = { router(id) }) { r ->
            Interfaces(id, r.interfaces, r.dhcpLeases) {
                Panel("${r.identity}  /  ${r.boardName}") {
                    Text("${r.version}   ·   ${r.uptime}   ·   ${number(r.tempC)} °C")
                    Meter("CPU", r.cpuLoad)
                    Usage("内存", r.memUsed, r.memTotal)
                }
            }
        } else Load(id, live = true, fetch = { wrt(id) }) { w ->
            Interfaces(id, w.interfaces, null) {
                Panel("${w.hostname}   /   ${w.model}") {
                    Text("${w.release}   ·   ${duration(w.uptimeSec)}")
                    Text("负载 ${w.load.joinToString()}   ·   ${number(w.tempC)} °C")
                    Usage("内存", w.memUsed, w.memTotal)
                }
            }
        }
    }
}

@Composable private fun Interfaces(id: String, interfaces: List<Interface>, leases: List<Lease>?, header: @Composable () -> Unit) {
    val c = LocalConsole.current
    val prefix = if (leases != null) "mikrotik" else "openwrt"
    var live by remember { mutableStateOf<Traffic?>(null) }
    LaunchedEffect(id) { c.ws.traffic.filter { it.id == id }.collect { live = it.value } }
    Page {
        item { header() }
        item {
            Panel("接口合计") {
                RatePair(live?.rx ?: interfaces.sumOf { it.rxBps }, live?.tx ?: interfaces.sumOf { it.txBps })
            }
        }
        items(interfaces) { nic ->
            Panel("${nic.name}  /  ${nic.type}") {
                Badge(if (nic.disabled) "禁用" else if (nic.running) "运行中" else "未连接", nic.running && !nic.disabled)
                RatePair(nic.rxBps, nic.txBps)
                Strip {
                    Text("收 ${bytes(nic.rxBytes)}", style = MaterialTheme.typography.bodySmall)
                    Text("发 ${bytes(nic.txBytes)}", style = MaterialTheme.typography.bodySmall)
                    Pill("断链 ${nic.linkDowns}", if (nic.linkDowns > 0) warningColor() else LocalPomStyle.current.muted)
                }
            }
        }
        item { HistoryPanel(id, listOf("net_rx_bps", "net_tx_bps", "temp_c") + interfaces.flatMap {
            listOf("$prefix.iface.${it.name}.rx_bps", "$prefix.iface.${it.name}.tx_bps")
        }) }
        if (leases != null) {
            item { Text("DHCP 租约   ·   ${leases.size}", style = MaterialTheme.typography.titleMedium) }
            items(leases) { Panel("${it.address}  ${it.host}") { Text("${it.mac}   ${it.status}") } }
        }
    }
}
