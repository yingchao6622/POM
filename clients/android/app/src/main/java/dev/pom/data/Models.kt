package dev.pom.data

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

@Serializable
data class Envelope(
    val ok: Boolean = false,
    val data: JsonElement? = null,
    val error: Failure? = null,
    val timestamp: String = "",
)

@Serializable
data class Failure(
    val code: String = "",
    val message: String = "",
)

@Serializable
data class Device(
    val id: String = "",
    val name: String = "",
    val type: String = "",
    val online: Boolean = false,
    @SerialName("last_seen") val lastSeen: String? = null,
    @SerialName("latency_ms") val latencyMs: Long = 0,
    val error: String = "",
)

@Serializable
data class Point(
    val ts: String = "",
    val avg: Double = 0.0,
    val min: Double = 0.0,
    val max: Double = 0.0,
)

@Serializable
data class Series(
    @SerialName("device_id") val deviceId: String = "",
    val metric: String = "",
    val range: String = "",
    val resolution: String = "",
    val unit: String = "",
    val points: List<Point> = emptyList(),
)

@Serializable
data class Alert(
    val id: Long = 0,
    @SerialName("device_id") val deviceId: String = "",
    val rule: String = "",
    val level: String = "",
    val message: String = "",
    val timestamp: String = "",
)

@Serializable
data class Event(
    val channel: String = "",
    @SerialName("device_id") val deviceId: String = "",
    val ts: String = "",
    val payload: JsonElement? = null,
)

@Serializable
data class Cluster(
    val nodes: List<Node> = emptyList(),
    val resources: List<Resource> = emptyList(),
    val storages: List<Storage> = emptyList(),
)

@Serializable
data class Node(
    val name: String = "",
    val status: String = "",
    @SerialName("cpu_pct") val cpuPct: Double = 0.0,
    @SerialName("mem_used") val memUsed: Long = 0,
    @SerialName("mem_total") val memTotal: Long = 0,
    @SerialName("disk_used") val diskUsed: Long = 0,
    @SerialName("disk_total") val diskTotal: Long = 0,
    val uptime: Long = 0,
    @SerialName("load_avg") val loadAvg: List<Double> = emptyList(),
)

@Serializable
data class Resource(
    val vmid: Long = 0,
    val name: String = "",
    val type: String = "",
    val node: String = "",
    val status: String = "",
    @SerialName("cpu_pct") val cpuPct: Double = 0.0,
    @SerialName("mem_used") val memUsed: Long = 0,
    @SerialName("mem_total") val memTotal: Long = 0,
    @SerialName("net_in") val netIn: Long = 0,
    @SerialName("net_out") val netOut: Long = 0,
    @SerialName("disk_read") val diskRead: Long = 0,
    @SerialName("disk_write") val diskWrite: Long = 0,
    val uptime: Long = 0,
)

@Serializable
data class NAS(
    val hostname: String = "",
    val version: String = "",
    @SerialName("uptime_sec") val uptimeSec: Long = 0,
    @SerialName("cpu_pct") val cpuPct: Double = 0.0,
    @SerialName("mem_used") val memUsed: Long = 0,
    @SerialName("mem_total") val memTotal: Long = 0,
    val pools: List<Pool> = emptyList(),
    val disks: List<Disk> = emptyList(),
    val alerts: List<NASAlert> = emptyList(),
)

@Serializable
data class Pool(
    val name: String = "",
    val status: String = "",
    val healthy: Boolean = false,
    @SerialName("used_bytes") val usedBytes: Long = 0,
    @SerialName("total_bytes") val totalBytes: Long = 0,
    @SerialName("used_pct") val usedPct: Double = 0.0,
)

@Serializable
data class Disk(
    val name: String = "",
    val model: String = "",
    val serial: String = "",
    @SerialName("size_bytes") val sizeBytes: Long = 0,
    @SerialName("temp_c") val tempC: Double = 0.0,
    @SerialName("smart_status") val smartStatus: String = "",
)

@Serializable
data class NASAlert(
    val uuid: String = "",
    val level: String = "",
    val formatted: String = "",
    val datetime: String = "",
    val dismissed: Boolean = false,
)

@Serializable
data class Router(
    val identity: String = "",
    @SerialName("board_name") val boardName: String = "",
    val version: String = "",
    val uptime: String = "",
    @SerialName("cpu_load") val cpuLoad: Double = 0.0,
    @SerialName("mem_used") val memUsed: Long = 0,
    @SerialName("mem_total") val memTotal: Long = 0,
    @SerialName("temp_c") val tempC: Double = 0.0,
    val interfaces: List<Interface> = emptyList(),
    @SerialName("dhcp_leases") val dhcpLeases: List<Lease> = emptyList(),
)

@Serializable
data class Interface(
    val name: String = "",
    val type: String = "",
    val running: Boolean = false,
    val disabled: Boolean = false,
    val alias: String = "", val index: Int = 0,
    @SerialName("speed_mbps") val speed: Double = 0.0,
    @SerialName("latency_ms") val latency: Double? = null,
    @SerialName("poe_w") val poe: Double? = null,
    @SerialName("rx_bps") val rxBps: Double = 0.0,
    @SerialName("tx_bps") val txBps: Double = 0.0,
    @SerialName("rx_bytes") val rxBytes: Long = 0,
    @SerialName("tx_bytes") val txBytes: Long = 0,
    @SerialName("link_downs") val linkDowns: Long = 0,
)

@Serializable
data class Wrt(
    val hostname: String = "",
    val model: String = "",
    val release: String = "",
    @SerialName("uptime_sec") val uptimeSec: Long = 0,
    val load: List<Double> = emptyList(),
    @SerialName("mem_used") val memUsed: Long = 0,
    @SerialName("mem_total") val memTotal: Long = 0,
    @SerialName("temp_c") val tempC: Double = 0.0,
    val interfaces: List<Interface> = emptyList(),
)

@Serializable
data class Clash(
    val version: String = "",
    val mode: String = "",
    @SerialName("allow_lan") val allowLan: Boolean = false,
    @SerialName("log_level") val logLevel: String = "",
    val ipv6: Boolean = false,
    @SerialName("tun_enabled") val tunEnabled: Boolean = false,
    @SerialName("memory_bytes") val memoryBytes: Long = 0,
    @SerialName("up_bps") val upBps: Double = 0.0,
    @SerialName("down_bps") val downBps: Double = 0.0,
    @SerialName("connections_count") val connectionsCount: Int = 0,
    @SerialName("upload_total") val uploadTotal: Long = 0,
    @SerialName("download_total") val downloadTotal: Long = 0,
)

@Serializable
data class Summary(
    @SerialName("devices_online") val devicesOnline: Int = 0,
    @SerialName("devices_total") val devicesTotal: Int = 0,
    @SerialName("nodes_total") val nodesTotal: Int = 0,
    @SerialName("vm_total") val vmTotal: Int = 0,
    @SerialName("lxc_total") val lxcTotal: Int = 0,
    @SerialName("alerts_count") val alertsCount: Int = 0,
    @SerialName("openclash_up_bps") val openclashUpBps: Double = 0.0,
    @SerialName("openclash_down_bps") val openclashDownBps: Double = 0.0,
    @SerialName("openclash_mode") val openclashMode: String = "",
    @SerialName("truenas_healthy") val truenasHealthy: Boolean = false,
)

@Serializable
data class Overview(
    val summary: Summary = Summary(),
    val devices: List<Device> = emptyList(),
)

@Serializable data class Storage(val node: String = "", val storage: String = "", val disk: Long = 0, val maxdisk: Long = 0, val status: String = "")
@Serializable data class Lease(
    val address: String = "", val status: String = "",
    @SerialName("host-name") val host: String = "",
    @SerialName("mac-address") val mac: String = ""
)
@Serializable data class Traffic(
    @SerialName("up_bps") val up: Double? = null,
    @SerialName("down_bps") val down: Double? = null,
    @SerialName("rx_bps") val rx: Double? = null,
    @SerialName("tx_bps") val tx: Double? = null
)
@Serializable data class LogLine(val type: String, val payload: String)
@Serializable data class History(val time: String = "", val delay: Int = 0)
@Serializable data class Proxy(
    val name: String = "", val type: String = "", val all: List<String> = emptyList(),
    val now: String = "", val alive: Boolean = true, val udp: Boolean = false,
    val history: List<History> = emptyList()
)
@Serializable data class Proxies(val proxies: Map<String, Proxy>)
@Serializable data class DelayResult(@SerialName("delay_ms") val ms: Int = 0)
@Serializable data class GroupResult(val delays: Map<String, Int>)
@Serializable data class Metadata(
    val network: String = "", val type: String = "", val host: String = "",
    val sourceIP: String = "", val destinationIP: String = "",
    val sourcePort: String = "", val destinationPort: String = "", val process: String = ""
)
@Serializable data class Connection(
    val id: String, val metadata: Metadata = Metadata(), val upload: Long = 0, val download: Long = 0,
    val chains: List<String> = emptyList(), val rule: String = "", val start: String = "",
    val rulePayload: String = ""
)
@Serializable data class Connections(
    val connections: List<Connection> = emptyList(), val uploadTotal: Long = 0,
    val downloadTotal: Long = 0, val memory: Long = 0
)
@Serializable data class Rule(val type: String, val payload: String = "", val proxy: String = "")
@Serializable data class Rules(val rules: List<Rule> = emptyList())
@Serializable data class Provider(
    val name: String = "", val vehicleType: String = "", val updatedAt: String = "",
    val ruleCount: Int = 0, val proxies: List<Proxy> = emptyList()
)
@Serializable data class Providers(val providers: Map<String, Provider>)
@Serializable data class Tun(val enable: Boolean)
@Serializable data class Config(
    val mode: String? = null, @SerialName("log-level") val logLevel: String? = null,
    @SerialName("allow-lan") val allowLan: Boolean? = null,
    val ipv6: Boolean? = null, val tun: Tun? = null
)

@Serializable
data class DeviceConfig(
    val id: String,
    val type: String,
    val url: String,
    val name: String = id,
    val username: String = "",
    val enabled: Boolean = true,
    @SerialName("insecure_skip_verify") val insecure: Boolean = false,
    @SerialName("has_password") val hasPassword: Boolean = false,
    @SerialName("has_token") val hasToken: Boolean = false,
    @SerialName("has_api_key") val hasApiKey: Boolean = false,
    val snmp: Snmp? = null,
) {
    fun write(secret: String = ""): DeviceWrite {
        val value = secret.takeIf { it.isNotBlank() }
        return DeviceWrite(id, type, url, name, username, enabled, insecure,
            password = value.takeIf { type == "mikrotik" || type == "openwrt" },
            token = value.takeIf { type == "pve" || type == "openclash" },
            apiKey = value.takeIf { type == "truenas" },
            snmp = snmp?.takeIf { type == "snmp" }?.payload())
    }
}

@Serializable
class DeviceWrite(
    val id: String, val type: String, val url: String, val name: String,
    val username: String, val enabled: Boolean,
    @SerialName("insecure_skip_verify") val insecure: Boolean,
    val password: String? = null, val token: String? = null,
    @SerialName("api_key") val apiKey: String? = null,
    val snmp: Snmp? = null,
)

@Serializable
data class DeviceTest(
    val online: Boolean,
    @SerialName("latency_ms") val latencyMs: Long,
    val error: String = "",
)

@Serializable
data class Snmp(
    val version: String,
    val community: String? = null,
    val username: String? = null,
    @SerialName("auth_proto") val auth: String? = null,
    @SerialName("auth_pass") val authPass: String? = null,
    @SerialName("priv_proto") val privacy: String? = null,
    @SerialName("priv_pass") val privPass: String? = null,
) {
    fun payload() = if (version == "v2c") Snmp(version, community?.ifBlank { null })
        else Snmp(version, username = username, auth = auth ?: "SHA",
            authPass = authPass?.ifBlank { null }, privacy = privacy ?: "NONE",
            privPass = privPass?.takeIf { !privacy.isNullOrBlank() && privacy != "NONE" && it.isNotBlank() })
}

@Serializable
data class SwitchStatus(
    @SerialName("sys_name") val name: String = "",
    @SerialName("sys_descr") val description: String = "",
    @SerialName("uptime_sec") val uptime: Long = 0,
    @SerialName("poe_total_w") val power: Double? = null,
    val interfaces: List<Interface> = emptyList()
)
