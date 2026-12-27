package com.junwan666.openclawzh

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ProotProcIdentityShimTest {
    @Test
    fun `boot id is a stable lowercase uuid`() {
        assertTrue(
            Regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")
                .matches(ProotProcIdentityShim.BOOT_ID),
        )
    }

    @Test
    fun `pid namespace matches the expected proc format`() {
        assertTrue(
            Regex("^pid:\\[\\d+]$").matches(ProotProcIdentityShim.PID_NAMESPACE),
        )
    }

    @Test
    fun `hostname is stable across install and gateway processes`() {
        assertEquals("localhost", ProotProcIdentityShim.HOSTNAME)
    }

    @Test
    fun `shim script embeds constants and contains no Kotlin interpolation`() {
        val script = ProotProcIdentityShim.script

        assertTrue(script.contains(ProotProcIdentityShim.BOOT_ID))
        assertTrue(script.contains(ProotProcIdentityShim.PID_NAMESPACE))
        assertTrue(script.contains("/proc/sys/kernel/random/boot_id"))
        assertTrue(script.contains("/proc/self/ns/pid"))
        assertTrue(script.contains("/ns/pid"))
        // Embedded in a Kotlin raw string template: a dollar sign would break it.
        assertFalse(script.contains('$'))
    }
}
