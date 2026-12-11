package com.example.tailnet

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import com.example.tailnet.swift.TailnetDemoJNI
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.future.await
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl

/** Kotlin owns UI state; Swift's actors never need to run on Android's UI thread. */
class DemoViewModel(application: Application) : AndroidViewModel(application) {
    private val mutableState = MutableStateFlow(DemoUiState())
    val state = mutableState.asStateFlow()
    private val requested = MutableStateFlow(false)
    private val increments = Channel<HttpUrl>(Channel.CONFLATED)
    private var authKey = ""
    private var serverText = ""

    init {
        try {
            val configuration = DemoConfiguration.load(application)
            authKey = configuration.authKey
            serverText = configuration.servers.joinToString("\n")
        } catch (error: Exception) {
            mutableState.update { it.copy(connection = "Cannot load demo-config.json: ${error.message}") }
        }
    }

    fun connect(key: String, servers: String) {
        try {
            val urls = servers.lineSequence().filter { it.isNotBlank() }.map(CounterClient::serverUrl).toList()
            require(urls.isNotEmpty()) { "Enter at least one server URL" }
            authKey = key.trim()
            serverText = servers
            mutableState.update { it.copy(servers = urls, selected = urls.first()) }
            requested.value = true
        } catch (error: Exception) {
            mutableState.update { it.copy(connection = error.message ?: "Invalid configuration") }
        }
    }

    fun initialKey() = authKey
    fun initialServers() = serverText
    fun disconnect() { requested.value = false }

    fun select(server: HttpUrl) {
        if (state.value.requesting) return
        mutableState.update { it.copy(selected = server, count = null, path = "", serverStatus = "No request yet.") }
    }

    fun increment() {
        val snapshot = state.value
        if (snapshot.connected && !snapshot.requesting) snapshot.selected?.let { server ->
            mutableState.update { it.copy(requesting = true) }
            if (!increments.trySend(server).isSuccess) mutableState.update { it.copy(requesting = false) }
        }
    }

    /** Called inside repeatOnLifecycle(STARTED); cancellation always joins native shutdown. */
    suspend fun foreground() {
        requested.collectLatest { enabled -> if (enabled) session() }
    }

    private suspend fun session() = nativeSession.withLock {
        var client: CounterClient? = null
        mutableState.update { it.copy(connecting = true, cleanupStatus = "", connection = "Enrolling or reconnecting…") }
        try {
            withContext(Dispatchers.Default) {
                TailnetDemoJNI.beginNode(
                    getApplication<Application>().noBackupFilesDir.resolve("node").absolutePath,
                    authKey,
                )
            }
            // This is generated Java, returning CompletableFuture<String> from Swift async.
            val connected = CounterClient(TailnetDemoJNI.proxyInfo().await())
            client = connected
            authKey = ""
            mutableState.update {
                it.copy(connected = true, connecting = false, connection = if (connected.newlyEnrolled) "Enrolled and connected." else "Connected.")
            }
            coroutineScope {
                launch {
                    for (server in increments) {
                        mutableState.update { it.copy(requesting = true) }
                        try {
                            val count = connected.increment(server)
                            mutableState.update { it.copy(count = count, serverStatus = "Server reachable over HTTPS.") }
                            try {
                                val path = TailnetDemoJNI.probeServer(server.host).await()
                                mutableState.update { it.copy(path = path) }
                            } catch (cancelled: CancellationException) {
                                throw cancelled
                            } catch (error: Exception) {
                                mutableState.update { it.copy(path = "Path probe unavailable: ${error.message}") }
                            }
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (error: Exception) {
                            mutableState.update { it.copy(serverStatus = error.message ?: "Request failed") }
                        } finally {
                            mutableState.update { it.copy(requesting = false) }
                        }
                    }
                }
                awaitCancellation()
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            requested.value = false
            mutableState.update { it.copy(connection = error.message ?: "Connection failed") }
        } finally {
            client?.close()
            while (increments.tryReceive().isSuccess) { /* Discard clicks from the old session. */ }
            mutableState.update {
                it.copy(connected = false, connecting = false, requesting = false, connection = if (it.connected) "Disconnected while inactive." else it.connection)
            }
            // Cancelling a Java future does not promise Swift task cancellation.
            // Explicit native shutdown cancels and joins the Swift-owned tasks.
            withContext(NonCancellable + Dispatchers.Default) {
                try {
                    TailnetDemoJNI.disconnectNode().await()
                } catch (error: Exception) {
                    mutableState.update { it.copy(cleanupStatus = "Shutdown failed: ${error.message}") }
                }
            }
        }
    }

    companion object {
        // Also serializes a recreated Activity/ViewModel against previous cleanup.
        private val nativeSession = Mutex()
    }
}
