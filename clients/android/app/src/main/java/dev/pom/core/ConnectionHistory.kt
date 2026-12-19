package dev.pom.core

import dev.pom.data.Connection
import dev.pom.data.Connections
import java.time.Instant
import java.time.format.DateTimeParseException

internal data class ConnectionRow(
    val connection: Connection,
    val started: Long?,
    val sampled: Long,
    val down: Double = 0.0,
    val up: Double = 0.0
) {
    val target = connection.metadata.run { host.ifBlank { destinationIP } }
}

internal class ConnectionHistory(
    val totals: Connections = Connections(),
    val active: List<ConnectionRow> = emptyList(),
    val closed: List<ConnectionRow> = emptyList(),
    private val tick: Long? = null
) {
    fun update(data: Connections, now: Long, elapsed: Long): ConnectionHistory {
        val previous = active.associateBy { it.connection.id }
        val interval = tick?.let { elapsed - it } ?: 0
        fun speed(delta: Long) = if (interval > 0) delta.coerceAtLeast(0) * 1000.0 / interval else 0.0
        val rows = data.connections.map { conn ->
            val old = previous[conn.id]?.takeIf { it.connection.start == conn.start }
            if (old != null) {
                ConnectionRow(conn, old.started, now, speed(conn.download - old.connection.download),
                    speed(conn.upload - old.connection.upload))
            } else {
                val start = try { Instant.parse(conn.start).toEpochMilli() }
                catch (_: DateTimeParseException) { null }
                ConnectionRow(conn, start, now)
            }
        }
        val ids = rows.mapTo(hashSetOf()) { it.connection.id }
        // Only successful snapshots establish that a connection disappeared.
        val recent = (active.asSequence() + closed.asSequence())
            .filterNot { it.connection.id in ids }.take(200).toList()
        return ConnectionHistory(data, rows, recent, elapsed)
    }
}

internal fun sourceCounts(rows: List<ConnectionRow>) = rows.asSequence()
    .map { it.connection.metadata.sourceIP }.filter { it.isNotBlank() }
    .groupingBy { it }.eachCount().toSortedMap()

internal data class ConnectionFilter(
    val source: String = "",
    val network: String = "",
    val chain: String = "",
    val query: String = ""
) {
    fun matches(conn: Connection): Boolean {
        val m = conn.metadata
        if (source.isNotEmpty() && m.sourceIP != source ||
            network.isNotEmpty() && !m.network.equals(network, true) ||
            chain.isNotEmpty() && chain !in conn.chains) return false
        val term = query.trim()
        return term.isEmpty() || listOf(m.host, m.destinationIP, m.sourceIP, m.destinationPort,
            m.sourcePort, conn.rule, conn.rulePayload, m.process).any { it.contains(term, true) } ||
            conn.chains.any { it.contains(term, true) }
    }
}
