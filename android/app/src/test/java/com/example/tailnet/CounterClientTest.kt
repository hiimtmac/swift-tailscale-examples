package com.example.tailnet

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class CounterClientTest {
    @Test fun acceptsTailnetHttpsEndpoint() {
        assertEquals("hb.actual-tailnet.ts.net", CounterClient.serverUrl("https://hb.actual-tailnet.ts.net/api/count").host)
    }

    @Test fun rejectsInsecureAndPlaceholderEndpoints() {
        listOf(
            "http://hb.actual-tailnet.ts.net/api/count",
            "https://hb.example.ts.net/api/count",
            "https://example.com/api/count",
            "https://user:password@hb.actual-tailnet.ts.net/api/count",
        ).forEach { url -> assertThrows(IllegalArgumentException::class.java) { CounterClient.serverUrl(url) } }
    }
}
