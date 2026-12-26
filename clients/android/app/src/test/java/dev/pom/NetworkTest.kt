package dev.pom

import dev.pom.core.*
import dev.pom.data.*
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.*
import okhttp3.mockwebserver.*
import org.junit.Assert.*
import org.junit.Test

class NetworkTest {
    @Test fun treeAndSwitchContract() = runBlocking {
        MockWebServer().use { server ->
            fun enqueue(data: String) {
                server.enqueue(MockResponse().setBody("""{"ok":true,"data":$data}"""))
            }
            fun checkRequest(method: String, path: String): String {
                val request = server.takeRequest()
                assertEquals(method, request.method)
                assertEquals("/api/v1/$path", request.path)
                return request.body.readUtf8()
            }
            val api = ApiClient(server.url("/").toString(), "token")
            enqueue("""{"zones":[{"id":"z","name":"机房","sort_order":1}],
                "nodes":[{"id":"sw","parent_id":"gw","zone_id":"z","rx_bytes":53000000000},
                {"id":"gw","pinned_interfaces":[{"name":"ether1","latency_ms":12}]}],
                "links":[{"from_id":"gw","to_id":"sw","port":"sfp1","rx_bps":1250000}]}""")
            val t = api.topology()
            checkRequest("GET", "topology")
            assertEquals(listOf("gw" to 0, "sw" to 1), t.nodes.tree().map { it.first.id to it.second })
            assertEquals(53000000000L, t.nodes.first().received)
            assertEquals(12.0, t.nodes.last().pins.single().latency)
            assertEquals(1250000.0, t.links.single().rx, 0.0)
            enqueue("{}")
            api.saveTopology(LayoutWrite(t.zones, listOf(Placement("sw", "z", "gw", "sfp1"))))
            val layout = codec.parseToJsonElement(checkRequest("PUT", "topology")).jsonObject
            assertEquals(JsonPrimitive("gw"), layout.getValue("placements").jsonArray.single().jsonObject["parent_id"])
            enqueue("""{"sys_name":"S","poe_total_w":20,"interfaces":[{"name":"GE1","poe_w":10.5}]}""")
            assertEquals(10.5, api.switchStatus("sw").interfaces.single().poe)
            checkRequest("GET", "switch/sw/status")
            val prefs = """{"prefs":[{"name":"GE1","alias":"WAN","pinned":true,"hidden":false}]}"""
            enqueue(prefs)
            val values = api.preferences("sw")
            checkRequest("GET", "devices/sw/interface-prefs")
            enqueue("{}")
            api.savePreferences("sw", values)
            assertEquals(prefs, checkRequest("PUT", "devices/sw/interface-prefs"))
        }
    }

    @Test fun virtualAndHiddenPortsAreExcludedUnlessExplicitlySelected() {
        val ports = listOf("lo", "docker0", "veth1", "tap42", "eth1", "eth2").map { Interface(it, running = true) }
        assertEquals(listOf("eth1", "eth2"), featured(ports, emptyList()).map { it.name })
        val prefs = listOf(Pref("eth1", "WAN", true, true), Pref("eth2", "ISP", false, false),
            Pref("tap42", "", true, false))
        assertEquals(listOf("tap42", "eth2"), featured(ports, prefs).map { it.name })
        assertEquals("eth1", featured(ports, emptyList(), "eth1").single().name)
    }

    @Test fun snmpVersionsOnlySendRelevantCredentials() {
        fun payload(snmp: Snmp): JsonObject {
            val d = DeviceConfig("sw", "snmp", "snmp://switch", snmp = snmp)
            val json = codec.parseToJsonElement(codec.encodeToString(d.write("unused"))).jsonObject
            assertFalse("password" in json)
            return json.getValue("snmp").jsonObject
        }
        val v3 = Snmp("v3", "unused", "operator", "SHA256", "authpass", "AES", "privpass")
        assertEquals(setOf("version", "username", "auth_proto", "auth_pass", "priv_proto", "priv_pass"), payload(v3).keys)
        assertEquals(JsonPrimitive("SHA256"), payload(v3)["auth_proto"])
        assertEquals(setOf("version", "community"), payload(v3.copy(version = "v2c")).keys)
        assertFalse("priv_pass" in payload(v3.copy(privacy = "NONE")))
        assertFalse("auth_pass" in payload(v3.copy(authPass = "")))
    }
}
