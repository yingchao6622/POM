package dev.pom

import dev.pom.core.*
import dev.pom.data.*
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.*
import okhttp3.mockwebserver.*
import org.junit.Assert.*
import org.junit.Test

class DeviceApiTest {
    private val config = """{"id":"甲","type":"truenas","url":"https://nas","enabled":false,
        "has_password":true,"has_token":true,"has_api_key":true,"insecure_skip_verify":true}"""

    @Test fun managementContract() = runBlocking {
        MockWebServer().use { server ->
            fun respond(data: String) {
                server.enqueue(MockResponse().setBody("""{"ok":true,"data":$data}"""))
            }
            fun request(method: String, path: String): String {
                val req = server.takeRequest()
                assertEquals("Bearer sample", req.getHeader("Authorization"))
                assertEquals(method, req.method)
                assertEquals("/api/v1/devices$path", req.path)
                return req.body.readUtf8()
            }
            val api = ApiClient(server.url("/").toString(), "sample")
            respond("[$config]")
            val d = api.deviceConfigs().single()
            assertTrue(d.hasPassword && d.hasToken && d.hasApiKey && d.insecure && !d.enabled)
            request("GET", "/config")
            respond(config)
            assertEquals(d, api.createDevice(d, "key"))
            val post = codec.parseToJsonElement(request("POST", "")).jsonObject
            assertEquals(JsonPrimitive("key"), post["api_key"])
            assertFalse(post.keys.any { it.startsWith("has_") })
            respond(config)
            assertEquals(d, api.updateDevice(d, ""))
            val put = codec.parseToJsonElement(request("PUT", "/%E7%94%B2")).jsonObject
            assertEquals(post - "api_key", put)
            assertEquals(JsonPrimitive(false), put["enabled"])
            assertEquals(JsonPrimitive(true), put["insecure_skip_verify"])
            respond("""{"online":false,"latency_ms":219,"error":"offline"}""")
            assertEquals(DeviceTest(false, 219, "offline"), api.testDevice(d.id))
            assertEquals("", request("POST", "/%E7%94%B2/test"))
            respond("{}")
            api.deleteDevice(d.id)
            assertEquals("", request("DELETE", "/%E7%94%B2"))
        }
    }

    @Test fun testConnectionDistinguishesSuccessAndRequestFailure() = runBlocking {
        MockWebServer().use { server ->
            val api = ApiClient(server.url("/").toString(), "sample")
            server.enqueue(MockResponse().setBody("""{"ok":true,"data":{"online":true,"latency_ms":18,"error":""}}"""))
            assertEquals(DeviceTest(true, 18), api.testDevice("edge"))
            server.enqueue(MockResponse().setResponseCode(404).setBody(
                """{"ok":false,"error":{"code":"NOT_FOUND","message":"missing"}}"""))
            val failure = runCatching { api.testDevice("gone") }.exceptionOrNull()
            assertTrue(failure is java.io.IOException && failure.message!!.contains("NOT_FOUND"))
        }
    }

    @Test fun onlyMatchingSecretIsWritten() {
        val d = codec.decodeFromString<DeviceConfig>(config.dropLast(1) + ""","password":"hidden","token":"hidden","api_key":"hidden"}""")
        assertFalse(codec.encodeToString(d).contains("hidden"))
        val fields = mapOf("pve" to "token", "openclash" to "token", "openwrt" to "password",
            "mikrotik" to "password", "truenas" to "api_key")
        for ((type, field) in fields) {
            val device = d.copy(type = type)
            val blank = codec.encodeToJsonElement(device.write()).jsonObject
            assertTrue(blank.keys.intersect(fields.values.toSet()).isEmpty())
            assertEquals(blank + (field to JsonPrimitive("new")), codec.encodeToJsonElement(device.write("new")).jsonObject)
        }
    }
}
