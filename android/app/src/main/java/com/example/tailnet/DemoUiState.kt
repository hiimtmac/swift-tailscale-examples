package com.example.tailnet

import okhttp3.HttpUrl

data class DemoUiState(
    val connection: String = "Configure your servers, then connect.",
    val cleanupStatus: String = "",
    val serverStatus: String = "No request yet.",
    val path: String = "",
    val servers: List<HttpUrl> = emptyList(),
    val selected: HttpUrl? = null,
    val count: Long? = null,
    val connected: Boolean = false,
    val connecting: Boolean = false,
    val requesting: Boolean = false,
)
