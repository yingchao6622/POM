package dev.pom.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable data class Zone(val id: String, val name: String, @SerialName("sort_order") val order: Int = 0)
@Serializable data class Placement(
    @SerialName("device_id") val device: String, @SerialName("zone_id") val zone: String,
    @SerialName("parent_id") val parent: String, @SerialName("uplink_port") val port: String
)
@Serializable data class LayoutWrite(val zones: List<Zone>, val placements: List<Placement>)
@Serializable data class Topology(
    val zones: List<Zone> = emptyList(), val nodes: List<Host> = emptyList(), val links: List<Link> = emptyList()
)
@Serializable data class Link(
    @SerialName("from_id") val from: String, @SerialName("to_id") val to: String,
    val port: String = "", val online: Boolean = false,
    @SerialName("rx_bps") val rx: Double = 0.0, @SerialName("tx_bps") val tx: Double = 0.0
)
@Serializable data class Host(
    val id: String, val name: String = id, val type: String = "", val online: Boolean = false,
    val model: String = "", val ip: String = "",
    @SerialName("zone_id") val zone: String = "", @SerialName("parent_id") val parent: String = "",
    @SerialName("uplink_port") val port: String = "", @SerialName("uptime_sec") val uptime: Long? = null,
    @SerialName("rx_bps") val rx: Double = 0.0, @SerialName("tx_bps") val tx: Double = 0.0,
    @SerialName("rx_bytes") val received: Long = 0, @SerialName("tx_bytes") val sent: Long = 0,
    @SerialName("poe_w") val poe: Double = 0.0,
    @SerialName("pinned_interfaces") val pins: List<Interface> = emptyList()
)
@Serializable data class Pref(val name: String, val alias: String, val pinned: Boolean, val hidden: Boolean)
@Serializable data class Preferences(val prefs: List<Pref>)

private val virtual = Regex("^(lo([0-9]+)?$|docker|veth|tap|tun|br-|virbr|dummy|ifb)", RegexOption.IGNORE_CASE)

fun featured(ports: List<Interface>, prefs: List<Pref>, uplink: String = ""): List<Interface> {
    val byName = prefs.associateBy { it.name }
    val visible = ports.filter { byName[it.name]?.hidden != true }
    val selected = visible.filter {
        val p = byName[it.name]
        p?.pinned == true || (!virtual.containsMatchIn(it.name) &&
            (!p?.alias.isNullOrBlank() || it.alias.isNotBlank() || it.name == uplink ||
                (it.running && it.name.contains("wan", true))))
    }
    return selected.sortedByDescending { byName[it.name]?.pinned == true }.ifEmpty {
        visible.filter { it.running && !it.disabled && !virtual.containsMatchIn(it.name) }
            .sortedByDescending { it.rxBps + it.txBps }.take(2)
    }
}

fun List<Host>.tree(): List<Pair<Host, Int>> = buildList {
    val children = this@tree.groupBy { it.parent }
    val seen = mutableSetOf<String>()
    fun visit(host: Host, depth: Int) {
        if (!seen.add(host.id)) return
        add(host to depth)
        children[host.id]?.forEach { visit(it, depth + 1) }
    }
    children[""]?.forEach { visit(it, 0) }
    this@tree.forEach { visit(it, 0) }
}

internal data class Branch(val host: Host, val depth: Int, val guides: List<Int>, val children: Int)

internal fun List<Host>.branches(): List<Branch> {
    val order = tree()
    val lastChild = order.filter { it.second > 0 }.associate { it.first.parent to it.first.id }
    val counts = order.filter { it.second > 0 }.groupingBy { it.first.parent }.eachCount()
    val guides = mutableListOf<Int>()
    return order.map { (host, level) ->
        // 跨列表项延续竖线，到最后一个同级节点结束。
        guides.removeAll { it >= level }
        if (level > 0 && lastChild[host.parent] != host.id) guides += level
        Branch(host, level, guides.toList(), counts[host.id] ?: 0)
    }
}
