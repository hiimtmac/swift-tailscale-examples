package com.example.tailnet

import java.io.IOException
import java.net.InetSocketAddress
import java.net.Proxy
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine
import okhttp3.Call
import okhttp3.Callback
import okhttp3.Credentials
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.json.JSONObject

/** An HTTP CONNECT tunnel leaves HTTPS verification with Android/OkHttp. */
class CounterClient(proxyJson: String) : AutoCloseable {
    private val info = JSONObject(proxyJson)
    val newlyEnrolled: Boolean = info.getBoolean("newlyEnrolled")
    private val credentials = Credentials.basic(info.getString("username"), info.getString("password"))
    private val client: OkHttpClient

    init {
        require(info.getString("host") == "127.0.0.1") { "Expected an IPv4 loopback proxy" }
        val port = info.getInt("port")
        require(port in 1..65535) { "Invalid proxy port" }
        client = OkHttpClient.Builder()
            .proxy(Proxy(Proxy.Type.HTTP, InetSocketAddress("127.0.0.1", port)))
            .proxyAuthenticator { _, response ->
                // OkHttp also asks preemptively, using a synthetic 407. Authenticate
                // the CONNECT request only, and never retry rejected credentials.
                if (response.request.header("Proxy-Authorization") != null) null
                else response.request.newBuilder().header("Proxy-Authorization", credentials).build()
            }
            .followRedirects(false)
            .followSslRedirects(false)
            .callTimeout(java.time.Duration.ofSeconds(30))
            .build()
    }

    suspend fun increment(server: HttpUrl): Long {
        val request = Request.Builder().url(server).post(ByteArray(0).toRequestBody()).build()
        return client.newCall(request).response().use { response ->
            if (response.code != 200) throw IOException("Server returned HTTP ${response.code}")
            val body = response.body ?: throw IOException("Missing counter response")
            JSONObject(body.string()).getLong("count")
        }
    }

    override fun close() {
        client.dispatcher.cancelAll()
        client.connectionPool.evictAll()
        client.dispatcher.executorService.shutdown()
    }

    companion object {
        fun serverUrl(text: String): HttpUrl {
            val url = text.trim().toHttpUrl()
            require(url.isHttps && url.host.endsWith(".ts.net") && !url.host.endsWith(".example.ts.net")) {
                "Enter a full HTTPS URL on your tailnet, such as https://hb.your-tailnet.ts.net/api/count"
            }
            require(url.username.isEmpty() && url.password.isEmpty()) { "URL credentials are not supported" }
            return url
        }
    }
}

private suspend fun Call.response(): Response = suspendCancellableCoroutine { continuation ->
    continuation.invokeOnCancellation { cancel() }
    enqueue(object : Callback {
        override fun onFailure(call: Call, e: IOException) {
            continuation.resumeWithException(e)
        }

        override fun onResponse(call: Call, response: Response) {
            continuation.resume(response) { _, value, _ -> value.close() }
        }
    })
}
