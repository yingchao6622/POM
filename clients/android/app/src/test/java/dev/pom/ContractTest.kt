package dev.pom

import dev.pom.core.*
import dev.pom.data.*
import kotlinx.coroutines.*
import okhttp3.mockwebserver.*
import org.junit.Assert.*
import org.junit.Test
import java.io.IOException

class ContractTest {
    @Test fun bearerAndEscaping() = runBlocking {
        MockWebServer().use { server ->
            server.enqueue(MockResponse().setBody("""{"ok":true,"data":{"delay_ms":42}}"""))
            val api = ApiClient(server.url("/edge/").toString(), "sample")
            assertEquals(42, api.delayNode("a", "HK / 1"))
            val request = server.takeRequest()
            assertEquals("Bearer sample", request.getHeader("Authorization"))
            assertEquals("POST", request.method)
            assertEquals("/edge/api/v1/openclash/a/proxies/HK%20%2F%201/delay", request.requestUrl!!.encodedPath)
            assertEquals(ApiClient.TEST_URL, request.requestUrl!!.queryParameter("url"))
        }
    }

    @Test fun patchAndError() = runBlocking {
        MockWebServer().use { server ->
            server.enqueue(MockResponse().setBody("""{"ok":true}"""))
            server.enqueue(MockResponse().setResponseCode(401).setBody(
                """{"ok":false,"error":{"code":"UNAUTHORIZED","message":"invalid token"}}"""))
            val api = ApiClient(server.url("/").toString(), "")
            api.config("demo", Config(allowLan = false, tun = Tun(true)))
            val req = server.takeRequest()
            assertNull(req.getHeader("Authorization"))
            assertEquals("PATCH", req.method)
            assertEquals("""{"allow-lan":false,"tun":{"enable":true}}""", req.body.readUtf8())
            val failure = runCatching { api.overview() }.exceptionOrNull()
            assertTrue(failure is IOException && failure.message!!.contains("UNAUTHORIZED"))
        }
    }

    @Test fun emptyCollectionsAndMixedNames() {
        val cluster = codec.decodeFromString<Cluster>("""{"nodes":null,"resources":[{"vmid":101,"disk_write":123}]}""")
        assertTrue(cluster.nodes.isEmpty())
        assertEquals(123L, cluster.resources.single().diskWrite)
        val active = codec.decodeFromString<Connections>("""{"uploadTotal":456,"connections":null}""")
        assertEquals(456L, active.uploadTotal)
        assertTrue(active.connections.isEmpty())
    }
}
