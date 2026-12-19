package dev.pom

import dev.pom.core.*
import dev.pom.data.Connection
import dev.pom.data.Connections
import dev.pom.data.Metadata
import org.junit.Assert.*
import org.junit.Test

class ConnectionHistoryTest {
    private val first = Connection("a", Metadata("tcp", host = "example.org", sourceIP = "10.0.0.1",
        destinationIP = "192.0.2.1", sourcePort = "52001", destinationPort = "443", process = "Browser"),
        chains = listOf("Tokyo", "Proxy"), rule = "DomainSuffix", rulePayload = "example")
    private val second = first.copy(id = "b", metadata = first.metadata.copy(network = "UDP"))
    private val third = first.copy(id = "c", metadata = first.metadata.copy(sourceIP = "::1"), chains = listOf("DIRECT"))
    private val data = Connections(listOf(first, second, third, Connection("empty")))

    @Test fun sourcesCountAndFilterExactly() {
        val rows = ConnectionHistory().update(data, 0, 0).active
        assertEquals(mapOf("10.0.0.1" to 2, "::1" to 1), sourceCounts(rows))
        assertEquals(listOf(first, second), data.connections.filter(ConnectionFilter(source = "10.0.0.1")::matches))
        assertFalse(ConnectionFilter(source = "10.0").matches(first))
    }

    @Test fun networkAndAnyChainHopCombineWithSearch() {
        val filter = ConnectionFilter(network = "TCP", chain = "Proxy")
        assertEquals(listOf(first), data.connections.filter(filter::matches))
        assertTrue(filter.copy(chain = "Tokyo").matches(first))
        assertFalse(filter.copy(chain = "Tok").matches(first))
        for (term in listOf(".org", "192.0", "10.0", "52001", "443", "suffix", "tokyo", "BROWSER")) {
            assertTrue(term, filter.copy(query = term).matches(first))
        }
        assertTrue(filter.copy(query = "payload").matches(first.copy(rulePayload = "PAYLOAD")))
    }

    @Test fun disappearedRowsAreFrozenAndReappearingIdsAreRemoved() {
        val initial = ConnectionHistory().update(Connections(listOf(first, second)), 100, 1)
        val next = initial.update(Connections(listOf(second)), 200, 2)
        val repeated = next.update(Connections(listOf(second)), 300, 3)
        assertEquals(listOf(initial.active.first()), repeated.closed)
        assertTrue(repeated.update(data, 400, 4).closed.isEmpty())
    }

    @Test fun recentClosuresEvictOldestAt200() {
        var history = ConnectionHistory()
        for (i in 0..205) history = history.update(Connections(listOf(Connection("$i"))), 0, i.toLong())
        assertEquals((204 downTo 5).map { "$it" }, history.closed.map { it.connection.id })
    }

    @Test fun speedsUseElapsedTimeAndClampCounterResets() {
        val initial = ConnectionHistory().update(Connections(listOf(first.copy(upload = 400))), 100, 1)
        val next = initial.update(Connections(listOf(first.copy(download = 800))), 50, 2001)
        assertEquals(400.0, next.active.single().down, 0.0)
        assertEquals(0.0, next.active.single().up, 0.0)
    }
}
