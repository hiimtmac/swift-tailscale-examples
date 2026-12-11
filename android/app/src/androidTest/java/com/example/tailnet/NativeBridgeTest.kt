package com.example.tailnet

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import com.example.tailnet.swift.TailnetDemoJNI
import java.util.concurrent.TimeUnit
import java.util.concurrent.ExecutionException
import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import org.junit.runner.RunWith

/** No tailnet credentials required: this must exercise real generated JNI on Android. */
@RunWith(AndroidJUnit4::class)
class NativeBridgeTest {
    @Test fun loadsSwiftAndJoinsIdleShutdown() {
        assertEquals("TailnetDemoCore / swift-java 0.7.0 JNI", TailnetDemoJNI.nativeVersion())
        TailnetDemoJNI.disconnectNode().get(10, TimeUnit.SECONDS)
    }

    @Test fun propagatesSwiftFailureAndJoinsImmediateCancellation() {
        val directory = InstrumentationRegistry.getInstrumentation().targetContext.noBackupFilesDir
            .resolve("jni-test-${UUID.randomUUID()}")
        try {
            TailnetDemoJNI.beginNode(directory.absolutePath, "")
            try {
                TailnetDemoJNI.proxyInfo().get(10, TimeUnit.SECONDS)
                fail("Enrollment without a key unexpectedly succeeded")
            } catch (expected: ExecutionException) {
                assertTrue(expected.cause?.message?.contains("auth key") == true)
            } finally {
                TailnetDemoJNI.disconnectNode().get(10, TimeUnit.SECONDS)
            }
            repeat(25) {
                TailnetDemoJNI.beginNode(directory.absolutePath, "")
                TailnetDemoJNI.disconnectNode().get(10, TimeUnit.SECONDS)
            }
        } finally {
            if (directory.exists()) assertTrue(directory.deleteRecursively())
        }
    }

}
