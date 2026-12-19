package dev.pom

import dev.pom.core.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import okhttp3.*
import okhttp3.mockwebserver.*
import org.junit.Assert.*
import org.junit.Test

class WebSocketTest {
    @Test fun retriesAndRoutes() = runBlocking {
        MockWebServer().use { server ->
            server.enqueue(MockResponse().setResponseCode(503))
            server.enqueue(MockResponse().withWebSocketUpgrade(object : WebSocketListener() {
                override fun onOpen(webSocket: WebSocket, response: Response) {
                    webSocket.send("""{"channel":"overview","payload":{"summary":{"devices_online":2}}}""")
                    webSocket.send("""{"channel":"traffic","device_id":"lab","payload":{"down_bps":20}}""")
                    webSocket.send("""{"channel":"logs","device_id":"lab","payload":{"type":"info","payload":"ok"}}""")
                }
            }))
            val ws = WsClient(ApiClient(server.url("/").toString(), "sample"))
            withTimeout(8000) {
                val traffic = async { ws.traffic.first() }
                val logs = async { ws.logs.first() }
                val job = launch { ws.connect("lab") }
                assertEquals(2, ws.overview.first { it != null }!!.summary.devicesOnline)
                assertEquals(20.0, traffic.await().value.down!!, 0.001)
                assertEquals("ok", logs.await().value.payload)
                job.cancelAndJoin()
                assertFalse(ws.connected.value)
            }
            repeat(2) {
                val req = server.takeRequest()
                assertEquals("Bearer sample", req.getHeader("Authorization"))
                assertEquals("/ws/stream", req.requestUrl!!.encodedPath)
                assertEquals("lab", req.requestUrl!!.queryParameter("device_id"))
                assertNull(req.requestUrl!!.queryParameter("token"))
            }
        }
    }
}
