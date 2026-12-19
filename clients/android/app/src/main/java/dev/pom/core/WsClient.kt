package dev.pom.core

import dev.pom.data.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.serialization.json.decodeFromJsonElement
import okhttp3.*

data class Sample<T>(val id: String, val ts: String, val value: T)

class WsClient(private val api: ApiClient) {
    private val state = MutableStateFlow(false)
    val connected = state.asStateFlow()
    private val snapshot = MutableStateFlow<Overview?>(null)
    val overview = snapshot.asStateFlow()
    private val rates = MutableSharedFlow<Sample<Traffic>>(extraBufferCapacity = 64)
    val traffic = rates.asSharedFlow()
    private val lines = MutableSharedFlow<Sample<LogLine>>(extraBufferCapacity = 256)
    val logs = lines.asSharedFlow()

    suspend fun connect(deviceId: String? = null) {
        val params = mutableMapOf("channels" to "overview,traffic,logs")
        deviceId?.let { params["device_id"] = it }
        val request = api.request(listOf("ws", "stream"), params).build()
        var backoff = 1000L
        while (currentCoroutineContext().isActive) {
            val ended = CompletableDeferred<Unit>()
            val socket = http.newWebSocket(request, object : WebSocketListener() {
                override fun onOpen(webSocket: WebSocket, response: Response) {
                    if (!ended.isCompleted) state.value = true
                }
                override fun onMessage(webSocket: WebSocket, text: String) {
                    if (ended.isCompleted) return
                    runCatching {
                        val e = codec.decodeFromString<Event>(text)
                        val payload = e.payload ?: return
                        when (e.channel) {
                            "overview" -> snapshot.value = codec.decodeFromJsonElement<Overview>(payload)
                            "traffic" -> rates.tryEmit(Sample(e.deviceId, e.ts, codec.decodeFromJsonElement<Traffic>(payload)))
                            "logs" -> lines.tryEmit(Sample(e.deviceId, e.ts, codec.decodeFromJsonElement<LogLine>(payload)))
                            else -> Unit
                        }
                    }
                }
                override fun onClosing(webSocket: WebSocket, code: Int, reason: String) { ended.complete(Unit) }
                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) { ended.complete(Unit) }
            })
            try {
                ended.await()
                if (state.value) backoff = 1000L
            } finally {
                ended.complete(Unit)
                state.value = false
                socket.cancel()
            }
            delay(backoff)
            backoff = (backoff * 2).coerceAtMost(30000L)
        }
    }
}
