package dev.pom.core

import dev.pom.data.*
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.*
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.*
import okhttp3.*
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody

internal val codec = Json { ignoreUnknownKeys = true; coerceInputValues = true }
internal val http = OkHttpClient.Builder().followRedirects(false).retryOnConnectionFailure(false)
    .pingInterval(20, TimeUnit.SECONDS).readTimeout(40, TimeUnit.SECONDS).build()

class ApiClient(address: String, private val token: String) {
    private val base = address.trimEnd('/').toHttpUrl().also {
        require(it.username.isEmpty() && it.password.isEmpty() && it.query == null && it.fragment == null)
    }

    internal fun request(path: List<String>, query: Map<String, String> = emptyMap()): Request.Builder {
        val url = base.newBuilder()
        path.forEach {
            require(it.isNotEmpty() && it != "." && it != "..")
            url.addPathSegment(it)
        }
        query.forEach { (k, v) -> url.addQueryParameter(k, v) }
        return Request.Builder().url(url.build()).apply {
            if (token.isNotBlank()) header("Authorization", "Bearer $token")
        }
    }

    private suspend fun call(path: List<String>, verb: String = "GET", body: String = "{}",
                             query: Map<String, String> = emptyMap()): JsonElement? {
        val content = if (verb in listOf("GET", "DELETE")) null else body.toRequestBody("application/json".toMediaType())
        val req = request(listOf("api", "v1") + path, query).method(verb, content).build()
        return suspendCancellableCoroutine { cont ->
            val call = http.newCall(req)
            cont.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = cont.resumeWithException(e)
                override fun onResponse(call: Call, response: Response) {
                    cont.resumeWith(runCatching {
                        response.use {
                            val env = try {
                                codec.decodeFromString<Envelope>(it.body?.string().orEmpty())
                            } catch (e: IllegalArgumentException) {
                                throw IOException("HTTP ${it.code} · 响应格式错误", e)
                            }
                            if (!it.isSuccessful || !env.ok) throw IOException(
                                env.error?.let { err -> "${err.code} · ${err.message}" } ?: "HTTP ${it.code}"
                            )
                            env.data
                        }
                    })
                }
            })
        }
    }

    private suspend inline fun <reified T> read(path: List<String>, query: Map<String, String> = emptyMap(),
                                                verb: String = "GET", body: String = "{}"): T = withContext(Dispatchers.Default) {
        codec.decodeFromJsonElement(call(path, verb, body, query) ?: throw IOException("缺少响应数据"))
    }

    suspend fun overview() = read<Overview>(listOf("overview"))
    suspend fun devices() = read<List<Device>>(listOf("devices"))
    suspend fun deviceConfigs() = read<List<DeviceConfig>>(listOf("devices", "config"))
    suspend fun createDevice(config: DeviceConfig, secret: String = "") =
        read<DeviceConfig>(listOf("devices"), verb = "POST", body = codec.encodeToString(config.write(secret)))
    suspend fun updateDevice(config: DeviceConfig, secret: String = "") =
        read<DeviceConfig>(listOf("devices", config.id), verb = "PUT", body = codec.encodeToString(config.write(secret)))
    suspend fun deleteDevice(id: String) { call(listOf("devices", id), "DELETE") }
    suspend fun testDevice(id: String) =
        read<DeviceTest>(listOf("devices", id, "test"), verb = "POST", body = "")

    suspend fun series(id: String, metric: String, range: String) = read<Series>(
        listOf("metrics", "series"), mapOf("device_id" to id, "metric" to metric, "range" to range))
    suspend fun alerts(limit: Int = 50) = read<List<Alert>>(listOf("alerts"), mapOf("limit" to limit.toString()))
    suspend fun notifyTest() { call(listOf("alerts", "test"), "POST") }
    suspend fun cluster(id: String) = read<Cluster>(listOf("pve", id, "cluster"))
    suspend fun action(id: String, vm: Resource, action: String) {
        call(listOf("pve", id, "nodes", vm.node, vm.type, vm.vmid.toString(), "action"),
            "POST", codec.encodeToString(mapOf("action" to action)))
    }
    suspend fun nas(id: String) = read<NAS>(listOf("truenas", id, "status"))
    suspend fun dismiss(id: String, uuid: String) { call(listOf("truenas", id, "alerts", uuid, "dismiss"), "POST") }
    suspend fun router(id: String) = read<Router>(listOf("mikrotik", id, "status"))
    suspend fun switchStatus(id: String) = read<SwitchStatus>(listOf("switch", id, "status"))
    suspend fun topology() = read<Topology>(listOf("topology"))
    suspend fun saveTopology(layout: LayoutWrite) { call(listOf("topology"), "PUT", codec.encodeToString(layout)) }
    private fun prefsPath(id: String) = listOf("devices", id, "interface-prefs")
    suspend fun preferences(id: String) = read<Preferences>(prefsPath(id)).prefs
    suspend fun savePreferences(id: String, prefs: List<Pref>) {
        call(prefsPath(id), "PUT", codec.encodeToString(Preferences(prefs)))
    }
    suspend fun wrt(id: String) = read<Wrt>(listOf("openwrt", id, "status"))

    private fun clashPath(id: String, vararg path: String) = listOf("openclash", id, *path)
    suspend fun clash(id: String) = read<Clash>(clashPath(id, "status"))
    suspend fun proxies(id: String) = read<Proxies>(clashPath(id, "proxies")).proxies
    suspend fun select(id: String, group: String, name: String) {
        call(clashPath(id, "proxies", group), "PUT", codec.encodeToString(mapOf("name" to name)))
    }
    private fun test(url: String, timeout: Int) = mapOf("url" to url, "timeout" to timeout.toString())
    suspend fun delayNode(id: String, name: String, url: String = TEST_URL, timeout: Int = 5000) =
        read<DelayResult>(clashPath(id, "proxies", name, "delay"), test(url, timeout), "POST").ms
    suspend fun delayGroup(id: String, group: String, url: String = TEST_URL, timeout: Int = 5000) =
        read<GroupResult>(clashPath(id, "groups", group, "delay"), test(url, timeout), "POST").delays
    suspend fun connections(id: String) = read<Connections>(clashPath(id, "connections"))
    suspend fun closeAll(id: String) { call(clashPath(id, "connections"), "DELETE") }
    suspend fun close(id: String, key: String) { call(clashPath(id, "connections", key), "DELETE") }
    suspend fun rules(id: String) = read<Rules>(clashPath(id, "rules")).rules
    suspend fun proxyProviders(id: String) = read<Providers>(clashPath(id, "providers", "proxies")).providers
    suspend fun ruleProviders(id: String) = read<Providers>(clashPath(id, "providers", "rules")).providers
    suspend fun updateProxy(id: String, name: String) { call(clashPath(id, "providers", "proxies", name), "PUT") }
    suspend fun updateRule(id: String, name: String) { call(clashPath(id, "providers", "rules", name), "PUT") }
    suspend fun config(id: String, patch: Config) { call(clashPath(id, "config"), "PATCH", codec.encodeToString(patch)) }
    suspend fun reload(id: String) { call(clashPath(id, "reload"), "POST") }
    suspend fun flushFakeIp(id: String) { call(clashPath(id, "flush-fakeip"), "POST") }
    suspend fun flushDns(id: String) { call(clashPath(id, "flush-dns"), "POST") }

    companion object { const val TEST_URL = "https://www.gstatic.com/generate_204" }
}
