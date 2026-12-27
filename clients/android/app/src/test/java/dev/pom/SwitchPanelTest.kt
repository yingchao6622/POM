package dev.pom

import dev.pom.data.*
import dev.pom.ui.switchAddress
import dev.pom.ui.validPass
import org.junit.Assert.*
import org.junit.Test

class SwitchPanelTest {
    @Test fun huaweiPortsKeepSlotAndNaturalNumberOrder() {
        val copper = (1..24).map { Interface("GE1/0/$it", type = "6", speed = 1000.0) }
        val optical = (1..4).map { Interface("10GE1/0/$it", type = "6") }
        val extra = listOf(Interface("Vlanif1"), Interface("LoopBack0"), Interface("Eth-Trunk1"),
            Interface("GE1/0/1.99"), Interface("logical", type = "135"))
        val banks = portBanks((copper + optical + extra).reversed())
        assertEquals(listOf(PortBank("GE1/0/", false, copper), PortBank("10GE1/0/", true, optical)), banks)
        assertEquals(2, portBanks(listOf(Interface("GE1/0/2"), Interface("GE2/0/2"))).size)
        assertTrue(portBanks(emptyList()).isEmpty())
    }

    @Test fun mediaAndLoadUseExplicitTypeAndFullDuplexBytes() {
        assertTrue(Interface("uplink", type = "SFP+").fiber)
        assertTrue(Interface("10GE1/0/1").fastLink)
        assertFalse(Interface("GE1/0/1").fastLink)
        assertTrue(Interface("XGigabitEthernet0/0/1").fiber)
        assertFalse(Interface("eth1", type = "RJ45", speed = 10000.0).fiber)
        val port = Interface("port1", running = true, speed = 1000.0, rxBps = 99_999_999.0, txBps = 80_000_000.0)
        assertFalse(port.busy)
        assertTrue(port.copy(txBps = 100_000_000.0).busy)
        assertFalse(port.copy(speed = 0.0).busy)
        assertFalse(port.copy(disabled = true, rxBps = 120_000_000.0).busy)
    }

    @Test fun pinnedPortsLeadAndBlankOverrideFallsBackToSnmpAlias() {
        val first = Interface("GE1", alias = "AP")
        val second = Interface("GE2")
        val prefs = listOf(Pref(first.name, "", false, false), Pref(second.name, "WAN", true, false))
        val byName = prefs.associateBy { it.name }
        assertEquals("AP", first.withAlias(byName).alias)
        assertEquals("WAN", second.withAlias(byName).alias)
        assertEquals(listOf(second, first), featured(listOf(first, second), prefs))
    }

    @Test fun treeRailsEndAtTheLastSibling() {
        val hosts = listOf(Host("router"), Host("switch", parent = "router"), Host("nas", parent = "switch"),
            Host("ap", parent = "switch"), Host("vm", parent = "router"), Host("another"))
        val rows = hosts.branches()
        assertEquals(listOf(2, 2, 0, 0, 0, 0), rows.map { it.children })
        assertEquals(listOf(emptyList(), listOf(1), listOf(1, 2), listOf(1), emptyList(), emptyList()), rows.map { it.guides })
    }

    @Test fun normalizeAddressesWithoutLosingUserPorts() {
        assertEquals("snmp://192.168.1.2:161", switchAddress(" 192.168.1.2 "))
        assertEquals("snmp://sw.local:8161", switchAddress("sw.local:8161"))
        assertEquals("udp://sw:161", switchAddress("udp://sw/"))
        assertEquals("snmp://[2001:db8::1]:161", switchAddress("2001:db8::1"))
        assertEquals("snmp://[::1]:8888", switchAddress("[::1]:8888"))
        for (invalid in listOf("", "192.168.1.256", "sw:0", "sw:", "sw:65536", "host:xyz", "sw/test", "ftp://sw",
            "snmp://user@sw", "sw?private", "sw#x", "host name")) assertNull(invalid, switchAddress(invalid))
    }

    @Test fun blankOnlyKeepsAnExistingCredential() {
        assertFalse(validPass(null, false))
        assertTrue(validPass("", true))
        assertFalse(validPass("1234567", true))
        assertTrue(validPass("12345678", false))
    }
}
