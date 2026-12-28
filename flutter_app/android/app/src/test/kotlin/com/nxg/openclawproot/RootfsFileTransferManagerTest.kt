package com.junwan666.openclawzh

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.file.Files
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

class RootfsFileTransferManagerTest {
    private fun newManager(): Pair<RootfsFileTransferManager, File> {
        val rootfs = Files.createTempDirectory("rootfs-transfer-test").toFile()
        rootfs.deleteOnExit()
        return RootfsFileTransferManager(rootfs.absolutePath) to rootfs
    }

    @Test
    fun `normalizes guest paths and rejects traversal`() {
        val (manager, _) = newManager()
        assertEquals("/root/.openclaw/workspace", manager.normalizeGuestPath("/root/.openclaw/workspace/"))
        assertEquals("/", manager.normalizeGuestPath("/"))
        assertEquals("/a/b", manager.normalizeGuestPath("//a/./b"))

        try {
            manager.normalizeGuestPath("root/.openclaw")
            fail("relative path should be rejected")
        } catch (_: IllegalArgumentException) {
        }
        try {
            manager.normalizeGuestPath("/root/../etc")
            fail(".. should be rejected")
        } catch (_: IllegalArgumentException) {
        }
        try {
            manager.resolveGuestPath("/../outside")
            fail("traversal should be rejected")
        } catch (_: IllegalArgumentException) {
        }
    }

    @Test
    fun `lists directories first and files after`() {
        val (manager, rootfs) = newManager()
        val dir = File(rootfs, "root/.openclaw/workspace")
        dir.mkdirs()
        File(dir, "b.txt").writeText("bee")
        File(dir, "a.txt").writeText("a")
        File(dir, "sub").mkdirs()

        val listing = manager.listDirectory("/root/.openclaw/workspace")
        assertEquals("/root/.openclaw/workspace", listing["path"])
        @Suppress("UNCHECKED_CAST")
        val entries = listing["entries"] as List<Map<String, Any>>
        assertEquals(listOf("sub", "a.txt", "b.txt"), entries.map { it["name"] })
        assertEquals(true, entries[0]["isDir"])
        assertEquals(1L, entries[1]["size"])
        assertEquals(3L, entries[2]["size"])
    }

    @Test
    fun `exports file contents`() {
        val (manager, rootfs) = newManager()
        val file = File(rootfs, "root/test.txt")
        file.parentFile?.mkdirs()
        file.writeText("hello rootfs")

        val output = ByteArrayOutputStream()
        val stats = manager.exportFile("/root/test.txt", output)

        assertEquals("test.txt", stats["name"])
        assertEquals("hello rootfs", output.toString(Charsets.UTF_8.name()))
    }

    @Test
    fun `exportDirectoryZip includes root folder and nested files`() {
        val (manager, rootfs) = newManager()
        val dir = File(rootfs, "root/.openclaw/workspace/demo")
        File(dir, "nested").mkdirs()
        File(dir, "a.txt").writeText("a")
        File(dir, "nested/b.txt").writeText("bb")

        val output = ByteArrayOutputStream()
        val stats = manager.exportDirectoryZip("/root/.openclaw/workspace/demo", output)

        assertEquals("demo.zip", stats["name"])
        assertEquals(2, stats["files"])
        val names = mutableListOf<String>()
        ZipInputStream(ByteArrayInputStream(output.toByteArray())).use { zip ->
            while (true) {
                val entry = zip.nextEntry ?: break
                names.add(entry.name)
            }
        }
        assertTrue(names.contains("demo/"))
        assertTrue(names.contains("demo/a.txt"))
        assertTrue(names.contains("demo/nested/b.txt"))
    }

    @Test
    fun `uniqueChild and importStream rename conflicting files`() {
        val (manager, rootfs) = newManager()
        val dir = File(rootfs, "root/imports")
        dir.mkdirs()
        File(dir, "note.txt").writeText("old")

        val first = manager.importStream(
            ByteArrayInputStream("new".toByteArray()),
            "note.txt",
            "/root/imports",
            overwrite = false,
        )
        assertEquals("note (1).txt", first["name"])
        assertEquals("old", File(dir, "note.txt").readText())
        assertEquals("new", File(dir, "note (1).txt").readText())

        val overwritten = manager.importStream(
            ByteArrayInputStream("over".toByteArray()),
            "note.txt",
            "/root/imports",
            overwrite = true,
        )
        assertEquals("note.txt", overwritten["name"])
        assertEquals("over", File(dir, "note.txt").readText())
    }

    @Test
    fun `importZip extracts safely and respects overwrite flag`() {
        val (manager, rootfs) = newManager()
        val target = File(rootfs, "root/imports")
        target.mkdirs()
        File(target, "existing.txt").writeText("keep")

        val zipBytes = buildZip(
            mapOf(
                "folder/a.txt" to "aaa",
                "folder/" to null,
                "existing.txt" to "new",
                "__MACOSX/._a.txt" to "junk",
            )
        )
        val stats = manager.importZip(
            ByteArrayInputStream(zipBytes),
            "/root/imports",
            overwrite = false,
        )

        assertEquals(1, stats["files"])
        assertEquals(1, stats["skipped"])
        assertEquals("aaa", File(target, "folder/a.txt").readText())
        assertEquals("keep", File(target, "existing.txt").readText())
        assertFalse(File(target, "__MACOSX").exists())
    }

    @Test
    fun `importZip rejects zip slip entries`() {
        val (manager, rootfs) = newManager()
        val target = File(rootfs, "root/imports")
        target.mkdirs()

        val zipBytes = buildZip(mapOf("../evil.txt" to "bad"))
        try {
            manager.importZip(
                ByteArrayInputStream(zipBytes),
                "/root/imports",
                overwrite = true,
            )
            fail("zip slip should be rejected")
        } catch (_: IllegalArgumentException) {
        }
        assertFalse(File(rootfs, "root/evil.txt").exists())
    }

    @Test
    fun `sanitizes file names and zip entry paths`() {
        assertEquals("file.txt", RootfsFileTransferManager.sanitizeFileName("dir/file.txt"))
        assertEquals("imported-file", RootfsFileTransferManager.sanitizeFileName(".."))
        assertNotNull(RootfsFileTransferManager.normalizeZipEntryPath("a/b.txt"))
        assertEquals("a/b.txt", RootfsFileTransferManager.normalizeZipEntryPath("./a//b.txt"))
        assertEquals(null, RootfsFileTransferManager.normalizeZipEntryPath("/abs.txt"))
        assertEquals(null, RootfsFileTransferManager.normalizeZipEntryPath("a/../../b.txt"))
    }

    @Test
    fun `deletes files and directories but refuses root`() {
        val (manager, rootfs) = newManager()
        val dir = File(rootfs, "root/remove")
        dir.mkdirs()
        File(dir, "a.txt").writeText("a")
        File(dir, "nested").mkdirs()
        File(dir, "nested/b.txt").writeText("b")

        val result = manager.deletePath("/root/remove/a.txt")
        assertEquals("a.txt", result["name"])
        assertFalse(File(dir, "a.txt").exists())

        manager.deletePath("/root/remove")
        assertFalse(dir.exists())
        try {
            manager.deletePath("/")
            fail("rootfs root must not be deletable")
        } catch (_: IllegalArgumentException) {
        }
    }

    @Test
    fun `copies files and folders with rename and overwrite handling`() {
        val (manager, rootfs) = newManager()
        val sourceDir = File(rootfs, "root/source")
        sourceDir.mkdirs()
        File(sourceDir, "note.txt").writeText("hello")
        val targetDir = File(rootfs, "root/target")
        targetDir.mkdirs()

        val copied = manager.copyPath("/root/source/note.txt", "/root/target", overwrite = false)
        assertEquals("note.txt", copied["name"])
        assertEquals("hello", File(targetDir, "note.txt").readText())
        // Source remains after copy.
        assertEquals("hello", File(sourceDir, "note.txt").readText())

        val copiedAgain = manager.copyPath("/root/source/note.txt", "/root/target", overwrite = false)
        assertEquals("note (1).txt", copiedAgain["name"])
        assertTrue(File(targetDir, "note (1).txt").exists())

        val copiedOverwrite = manager.copyPath("/root/source/note.txt", "/root/target", overwrite = true)
        assertEquals("note.txt", copiedOverwrite["name"])

        val copiedFolder = manager.copyPath("/root/source", "/root/target", overwrite = false)
        assertEquals("source", copiedFolder["name"])
        assertEquals("hello", File(targetDir, "source/note.txt").readText())
    }

    @Test
    fun `moves paths and rejects self or descendant targets`() {
        val (manager, rootfs) = newManager()
        val source = File(rootfs, "root/source/move.txt")
        source.parentFile?.mkdirs()
        source.writeText("move me")
        val targetDir = File(rootfs, "root/target")
        targetDir.mkdirs()

        val moved = manager.movePath("/root/source/move.txt", "/root/target", overwrite = false)
        assertEquals("move.txt", moved["name"])
        assertFalse(source.exists())
        assertEquals("move me", File(targetDir, "move.txt").readText())

        try {
            manager.movePath("/root/target/move.txt", "/root/target", overwrite = false)
            fail("moving into the same directory should be rejected")
        } catch (_: IllegalArgumentException) {
        }

        val folder = File(rootfs, "root/folder")
        File(folder, "nested").mkdirs()
        File(folder, "nested/a.txt").writeText("a")
        try {
            manager.movePath("/root/folder", "/root/folder/nested", overwrite = false)
            fail("moving into a descendant should be rejected")
        } catch (_: IllegalArgumentException) {
        }
        try {
            manager.copyPath("/root/folder", "/root/folder", overwrite = false)
            fail("copying into itself should be rejected")
        } catch (_: IllegalArgumentException) {
        }
    }

    private fun buildZip(entries: Map<String, String?>): ByteArray {
        val output = ByteArrayOutputStream()
        ZipOutputStream(output).use { zip ->
            entries.forEach { (name, content) ->
                zip.putNextEntry(ZipEntry(name))
                if (content != null) {
                    zip.write(content.toByteArray())
                }
                zip.closeEntry()
            }
        }
        return output.toByteArray()
    }
}
