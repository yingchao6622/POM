package dev.pom.data

internal val Interface.up get() = running && !disabled

// 采集值为字节/秒，全双工取较忙的一侧。
internal val Interface.busy get() = up && speed > 0 &&
    maxOf(rxBps, txBps) >= speed * 125_000 * .8

private val virtualPort = Regex(
    """^(vlan|loopback|lo\d|eth-trunk|port-channel|bridge|tunnel|null|stack|aggregate|bond|lag\d)|\.\d+$""",
    RegexOption.IGNORE_CASE
)
private val logicalTypes = setOf("24", "53", "131", "135", "136", "161")
private val optical = Regex("sfp|fiber|fibre|optical", RegexOption.IGNORE_CASE)
private val fastName = Regex("""^(xge|xgigabit|tengig|te\d|(10|25|40|50|100)ge)""", RegexOption.IGNORE_CASE)
private val numberSuffix = Regex("""\d+$""")

// 部分离线端口不返回速率，保留 10GE 等明确标识。
internal val Interface.fastLink get() = speed >= 10_000 || fastName.containsMatchIn(name)

// ifType 6 同时用于光口和电口，优先采用明确的介质信息。
internal val Interface.fiber: Boolean get() = when {
    type.contains("copper", true) || type.contains("rj45", true) || name.contains("base-t", true) -> false
    optical.containsMatchIn(type) || optical.containsMatchIn(name) -> true
    else -> (fastLink || fastName.containsMatchIn(type)) && (poe ?: 0.0) <= 0
}

internal data class PortBank(val prefix: String, val fiber: Boolean, val ports: List<Interface>)

internal fun portBanks(ports: List<Interface>): List<PortBank> = ports
    .filterNot { virtualPort.containsMatchIn(it.name) || it.type in logicalTypes }
    .groupBy { it.name.replace(numberSuffix, "") to it.fiber }
    .map { (key, group) ->
        PortBank(key.first, key.second, group.sortedBy { it.name.removePrefix(key.first).toIntOrNull() ?: it.index })
    }.sortedBy { it.fiber }

internal fun Interface.withAlias(prefs: Map<String, Pref>): Interface {
    val display = prefs[name]?.alias.orEmpty()
    return if (display.isBlank()) this else copy(alias = display)
}
