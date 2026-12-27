package com.junwan666.openclawzh

import android.system.Os
import java.io.File

/**
 * Permission modes applied to the guest rootfs tree on the host filesystem.
 *
 * OpenClaw rejects temp workspace ancestors that are group/world writable
 * without a sticky bit, and rejects private roots that are group/world
 * writable even with a sticky bit. Java's File API cannot set sticky bits,
 * so these modes are applied with android.system.Os.chmod.
 */
object RootfsPermissions {
    /** 0755: guest "/" must not be group/world writable. */
    const val ROOT_DIR_MODE: Int = 0b111_101_101

    /** 01777: guest "/tmp" and "/var/tmp" are shared temp directories. */
    const val TMP_DIR_MODE: Int = 0b1_111_111_111

    /** Relative paths under the rootfs root and the mode each must have. */
    val rootfsModeTargets: List<Pair<String, Int>> = listOf(
        "tmp" to TMP_DIR_MODE,
        "var/tmp" to TMP_DIR_MODE,
        "dev/shm" to TMP_DIR_MODE,
        "run" to ROOT_DIR_MODE,
        "run/lock" to ROOT_DIR_MODE,
    )

    /**
     * Idempotently applies the safe modes to an extracted rootfs.
     * Must be called after any directory creation that uses Java File APIs
     * (they force 0777, which breaks OpenClaw's workspace safety checks).
     */
    fun applyRootfsModes(rootfsDir: String) {
        applyMode(rootfsDir, ROOT_DIR_MODE)
        for ((relativePath, mode) in rootfsModeTargets) {
            applyMode("$rootfsDir/$relativePath", mode)
        }
    }

    fun applyMode(path: String, mode: Int): Boolean {
        val file = File(path)
        if (!file.exists()) return false
        return try {
            Os.chmod(file.absolutePath, mode)
            true
        } catch (_: Exception) {
            false
        }
    }
}
