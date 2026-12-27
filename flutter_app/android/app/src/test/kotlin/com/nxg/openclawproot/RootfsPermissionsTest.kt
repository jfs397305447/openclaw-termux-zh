package com.junwan666.openclawzh

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RootfsPermissionsTest {
    @Test
    fun `root directory is 0755 and temp directories are sticky 01777`() {
        assertEquals(0b111_101_101, RootfsPermissions.ROOT_DIR_MODE)
        assertEquals(493, RootfsPermissions.ROOT_DIR_MODE)
        assertEquals(0b1_111_111_111, RootfsPermissions.TMP_DIR_MODE)
        assertEquals(1023, RootfsPermissions.TMP_DIR_MODE)
    }

    @Test
    fun `tmp var tmp and dev shm are world writable with sticky bit`() {
        val targets = RootfsPermissions.rootfsModeTargets.toMap()

        assertEquals(RootfsPermissions.TMP_DIR_MODE, targets["tmp"])
        assertEquals(RootfsPermissions.TMP_DIR_MODE, targets["var/tmp"])
        assertEquals(RootfsPermissions.TMP_DIR_MODE, targets["dev/shm"])
    }

    @Test
    fun `run directories stay root only and never inherit temp modes`() {
        val targets = RootfsPermissions.rootfsModeTargets.toMap()

        assertEquals(RootfsPermissions.ROOT_DIR_MODE, targets["run"])
        assertEquals(RootfsPermissions.ROOT_DIR_MODE, targets["run/lock"])
        assertFalse(targets.containsKey(""))
    }

    @Test
    fun `missing paths are skipped without throwing`() {
        assertFalse(RootfsPermissions.applyMode("/definitely/not/a/real/path", 0))
        RootfsPermissions.applyRootfsModes("/definitely/not/a/real/rootfs")
    }

    @Test
    fun `rootfs mode targets use relative paths`() {
        RootfsPermissions.rootfsModeTargets.forEach { (path, _) ->
            assertFalse(path.startsWith("/"))
            assertTrue(path.isNotEmpty())
        }
    }
}
