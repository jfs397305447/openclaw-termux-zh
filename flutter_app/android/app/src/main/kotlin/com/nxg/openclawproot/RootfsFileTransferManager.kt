package com.junwan666.openclawzh

import android.content.ContentResolver
import android.net.Uri
import android.provider.DocumentsContract
import android.system.Os
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * Lists and transfers files between the guest rootfs tree and shared storage.
 *
 * Every guest path is validated to stay inside the rootfs directory; symbolic
 * links are skipped/rejected so transfers cannot escape the rootfs.
 */
class RootfsFileTransferManager(rootfsDirPath: String) {
    private val rootfsDir = File(rootfsDirPath)

    fun normalizeGuestPath(guestPath: String): String {
        val raw = guestPath.trim().replace('\\', '/')
        require(raw.startsWith("/")) { "路径必须以 / 开头" }
        val segments = raw.split('/').filter { it.isNotEmpty() && it != "." }
        require(segments.none { it == ".." }) { "路径不能包含 .." }
        return "/" + segments.joinToString("/")
    }

    fun resolveGuestPath(guestPath: String): File {
        val normalized = normalizeGuestPath(guestPath)
        val root = rootfsDir.canonicalFile
        val relative = normalized.removePrefix("/")
        val target = if (relative.isEmpty()) root else File(root, relative).canonicalFile
        require(target.path == root.path || target.path.startsWith(root.path + File.separator)) {
            "路径超出 rootfs 范围: $guestPath"
        }
        return target
    }

    fun joinGuestPath(dir: String, name: String): String {
        val normalized = normalizeGuestPath(dir)
        return if (normalized == "/") "/$name" else "$normalized/$name"
    }

    fun listDirectory(guestPath: String): Map<String, Any> {
        val normalized = normalizeGuestPath(guestPath)
        val dir = resolveGuestPath(normalized)
        if (!dir.exists() || !dir.isDirectory) {
            throw IllegalArgumentException("目录不存在: $normalized")
        }
        val entries = (dir.listFiles() ?: emptyArray())
            .filter { !isSymbolicLink(it) }
            .sortedWith(
                compareBy<File>({ !it.isDirectory }, { it.name.lowercase() }, { it.name })
            )
            .map { file ->
                mapOf(
                    "name" to file.name,
                    "isDir" to file.isDirectory,
                    "size" to if (file.isFile) file.length() else 0L,
                    "modifiedMs" to file.lastModified(),
                )
            }
        return mapOf("path" to normalized, "entries" to entries)
    }

    fun exportFile(guestPath: String, output: OutputStream): Map<String, Any> {
        val normalized = normalizeGuestPath(guestPath)
        val file = resolveGuestPath(normalized)
        if (isSymbolicLink(file)) {
            throw IllegalArgumentException("不支持导出符号链接: $normalized")
        }
        if (!file.exists() || !file.isFile) {
            throw IllegalArgumentException("文件不存在: $normalized")
        }
        val bytes = FileInputStream(file).use { input ->
            input.copyTo(output, BUFFER_SIZE)
        }
        output.flush()
        return mapOf("name" to file.name, "size" to bytes)
    }

    fun exportDirectoryZip(guestPath: String, output: OutputStream): Map<String, Any> {
        val normalized = normalizeGuestPath(guestPath)
        val dir = resolveGuestPath(normalized)
        if (isSymbolicLink(dir)) {
            throw IllegalArgumentException("不支持导出符号链接: $normalized")
        }
        if (!dir.exists() || !dir.isDirectory) {
            throw IllegalArgumentException("文件夹不存在: $normalized")
        }
        val rootName = sanitizeFileName(dir.name.ifEmpty { "rootfs" })
        val stats = TransferStats()
        ZipOutputStream(BufferedOutputStream(output)).use { zip ->
            addDirectoryToZip(zip, dir, rootName, stats)
        }
        return mapOf(
            "name" to "$rootName.zip",
            "files" to stats.files,
            "bytes" to stats.bytes,
        )
    }

    fun uniqueChild(dir: File, desiredName: String): File {
        val safeName = sanitizeFileName(desiredName)
        val initial = File(dir, safeName)
        if (!initial.exists()) return initial
        val dot = safeName.lastIndexOf('.')
        val base = if (dot > 0) safeName.substring(0, dot) else safeName
        val ext = if (dot > 0) safeName.substring(dot) else ""
        var index = 1
        while (true) {
            val candidate = File(dir, "$base ($index)$ext")
            if (!candidate.exists()) return candidate
            index++
        }
    }

    fun importStream(
        input: InputStream,
        fileName: String,
        targetGuestDir: String,
        overwrite: Boolean,
    ): Map<String, Any> {
        val normalizedDir = normalizeGuestPath(targetGuestDir)
        val targetDir = resolveGuestPath(normalizedDir)
        require(targetDir.exists() && targetDir.isDirectory) {
            "目标目录不存在: $normalizedDir"
        }
        val safeName = sanitizeFileName(fileName)
        val existing = File(targetDir, safeName)
        val target = when {
            overwrite && existing.exists() && existing.isDirectory ->
                throw IllegalArgumentException("同名目录已存在: $safeName")
            overwrite -> existing
            else -> uniqueChild(targetDir, safeName)
        }
        var bytes = 0L
        input.use { source ->
            FileOutputStream(target).use { dest ->
                bytes = source.copyTo(dest, BUFFER_SIZE)
            }
        }
        applyMode(target, MODE_FILE)
        return mapOf(
            "name" to target.name,
            "originalName" to safeName,
            "size" to bytes,
            "path" to joinGuestPath(normalizedDir, target.name),
        )
    }

    fun importZip(
        input: InputStream,
        targetGuestDir: String,
        overwrite: Boolean,
    ): Map<String, Any> {
        val normalizedDir = normalizeGuestPath(targetGuestDir)
        val targetRoot = resolveGuestPath(normalizedDir)
        require(targetRoot.exists() && targetRoot.isDirectory) {
            "目标目录不存在: $normalizedDir"
        }
        val rootCanonical = targetRoot.canonicalPath
        val stats = TransferStats()
        var entries = 0
        ZipInputStream(BufferedInputStream(input)).use { zip ->
            while (true) {
                val entry = zip.nextEntry ?: break
                entries++
                if (entries > MAX_ZIP_ENTRIES) {
                    throw IllegalArgumentException("ZIP 条目过多")
                }
                val relative = normalizeZipEntryPath(entry.name)
                    ?: throw IllegalArgumentException("不安全的 ZIP 路径: ${entry.name}")
                if (relative.isEmpty()) {
                    zip.closeEntry()
                    continue
                }
                if (relative == "__MACOSX" || relative.startsWith("__MACOSX/")) {
                    zip.closeEntry()
                    continue
                }
                val isDirectory = entry.isDirectory || entry.name.endsWith("/")
                val outFile = File(targetRoot, relative)
                val canonical = outFile.canonicalPath
                if (canonical != rootCanonical &&
                    !canonical.startsWith(rootCanonical + File.separator)
                ) {
                    throw IllegalArgumentException("ZIP 路径越界: ${entry.name}")
                }
                if (isDirectory) {
                    if (outFile.exists() && !outFile.isDirectory) {
                        throw IllegalArgumentException(
                            "无法创建目录（同名文件已存在）: $relative"
                        )
                    }
                    outFile.mkdirs()
                    applyMode(outFile, MODE_DIR)
                    stats.directories++
                    zip.closeEntry()
                    continue
                }
                if (outFile.exists() && outFile.isDirectory) {
                    throw IllegalArgumentException("无法写入文件（同名目录已存在）: $relative")
                }
                if (outFile.exists() && !overwrite) {
                    stats.skipped++
                    zip.closeEntry()
                    continue
                }
                outFile.parentFile?.mkdirs()
                FileOutputStream(outFile).use { out ->
                    val buffer = ByteArray(BUFFER_SIZE)
                    while (true) {
                        val read = zip.read(buffer)
                        if (read <= 0) break
                        out.write(buffer, 0, read)
                        stats.bytes += read
                        if (stats.bytes > MAX_ZIP_BYTES) {
                            throw IllegalArgumentException("ZIP 解压大小超出限制")
                        }
                    }
                }
                applyMode(outFile, if (relative.endsWith(".sh")) MODE_DIR else MODE_FILE)
                stats.files++
                zip.closeEntry()
            }
        }
        return mapOf(
            "files" to stats.files,
            "directories" to stats.directories,
            "skipped" to stats.skipped,
            "bytes" to stats.bytes,
        )
    }

    fun importDocumentTree(
        contentResolver: ContentResolver,
        treeUri: Uri,
        targetGuestDir: String,
        overwrite: Boolean,
    ): Map<String, Any> {
        val normalizedDir = normalizeGuestPath(targetGuestDir)
        val targetRoot = resolveGuestPath(normalizedDir)
        require(targetRoot.exists() && targetRoot.isDirectory) {
            "目标目录不存在: $normalizedDir"
        }
        val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val rootDocUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, rootDocId)
        val rootName = sanitizeFileName(
            queryDocumentName(contentResolver, rootDocUri) ?: "imported-folder"
        )
        val dest = if (overwrite) {
            File(targetRoot, rootName)
        } else {
            uniqueChild(targetRoot, rootName)
        }
        if (dest.exists() && !dest.isDirectory) {
            throw IllegalArgumentException("同名文件已存在: $rootName")
        }
        if (!dest.exists()) {
            dest.mkdirs()
            applyMode(dest, MODE_DIR)
        }
        val stats = TransferStats()
        copyDocumentTree(contentResolver, treeUri, rootDocId, dest, overwrite, stats)
        return mapOf(
            "name" to dest.name,
            "path" to joinGuestPath(normalizedDir, dest.name),
            "files" to stats.files,
            "directories" to stats.directories,
            "skipped" to stats.skipped,
            "bytes" to stats.bytes,
        )
    }

    fun deletePath(guestPath: String): Map<String, Any> {
        val normalized = normalizeGuestPath(guestPath)
        require(normalized != "/") { "不能删除 rootfs 根目录" }
        val raw = rawGuestFile(normalized)
        if (isSymbolicLink(raw)) {
            throw IllegalArgumentException("不支持删除符号链接: $normalized")
        }
        val target = resolveGuestPath(normalized)
        require(target.exists()) { "路径不存在: $normalized" }
        deleteRecursively(target)
        return mapOf("name" to raw.name, "path" to normalized)
    }

    fun movePath(
        guestPath: String,
        targetGuestDir: String,
        overwrite: Boolean,
    ): Map<String, Any> = transferPath(guestPath, targetGuestDir, overwrite, move = true)

    fun copyPath(
        guestPath: String,
        targetGuestDir: String,
        overwrite: Boolean,
    ): Map<String, Any> = transferPath(guestPath, targetGuestDir, overwrite, move = false)

    private fun transferPath(
        guestPath: String,
        targetGuestDir: String,
        overwrite: Boolean,
        move: Boolean,
    ): Map<String, Any> {
        val sourcePath = normalizeGuestPath(guestPath)
        require(sourcePath != "/") { "不能操作 rootfs 根目录" }
        val rawSource = rawGuestFile(sourcePath)
        if (isSymbolicLink(rawSource)) {
            throw IllegalArgumentException("不支持操作符号链接: $sourcePath")
        }
        val source = resolveGuestPath(sourcePath)
        require(source.exists()) { "源路径不存在: $sourcePath" }

        val destDirPath = normalizeGuestPath(targetGuestDir)
        val rawDestDir = rawGuestFile(destDirPath)
        if (isSymbolicLink(rawDestDir)) {
            throw IllegalArgumentException("目标目录不能是符号链接: $destDirPath")
        }
        val destDir = resolveGuestPath(destDirPath)
        require(destDir.exists() && destDir.isDirectory) { "目标目录不存在: $destDirPath" }

        val sourceCanonical = source.canonicalPath
        val destCanonical = destDir.canonicalPath
        if (source.isDirectory &&
            (destCanonical == sourceCanonical ||
                destCanonical.startsWith(sourceCanonical + File.separator))
        ) {
            throw IllegalArgumentException(
                if (move) "不能移动到自身或其子目录" else "不能复制到自身或其子目录"
            )
        }

        val safeName = sanitizeFileName(source.name)
        val sameParent = source.parentFile?.canonicalPath == destCanonical
        if (move && sameParent) {
            throw IllegalArgumentException("源文件已在该目录中")
        }

        val target = if (overwrite) {
            val candidate = File(destDir, safeName)
            if (candidate.canonicalPath == sourceCanonical) {
                throw IllegalArgumentException("源和目标相同")
            }
            if (candidate.exists()) {
                if (isSymbolicLink(candidate)) {
                    throw IllegalArgumentException("目标路径是符号链接: $safeName")
                }
                if (candidate.isDirectory != source.isDirectory) {
                    throw IllegalArgumentException("目标存在同名的不同类型路径: $safeName")
                }
                deleteRecursively(candidate)
            }
            candidate
        } else {
            val candidate = uniqueChild(destDir, safeName)
            if (candidate.canonicalPath == sourceCanonical) {
                throw IllegalArgumentException("源和目标相同")
            }
            candidate
        }

        if (move) {
            val renamed = try {
                source.renameTo(target)
            } catch (_: Exception) {
                false
            }
            if (!renamed) {
                copyRecursively(source, target)
                deleteRecursively(source)
            }
        } else {
            copyRecursively(source, target)
        }

        return mapOf(
            "name" to target.name,
            "path" to joinGuestPath(destDirPath, target.name),
            "size" to if (target.isFile) target.length() else 0L,
        )
    }

    private fun copyRecursively(source: File, target: File) {
        if (isSymbolicLink(source)) return
        if (source.isDirectory) {
            if (target.exists() && !target.isDirectory) {
                throw IllegalArgumentException("目标已存在同名文件: ${target.name}")
            }
            if (!target.exists()) {
                target.mkdirs()
                applyMode(target, MODE_DIR)
            }
            source.listFiles()?.forEach { child ->
                copyRecursively(child, File(target, child.name))
            }
            return
        }
        if (source.isFile) {
            target.parentFile?.mkdirs()
            FileInputStream(source).use { input ->
                FileOutputStream(target).use { output ->
                    input.copyTo(output, BUFFER_SIZE)
                }
            }
            applyMode(target, if (source.canExecute()) MODE_DIR else MODE_FILE)
        }
    }

    private fun deleteRecursively(file: File) {
        if (isSymbolicLink(file)) {
            if (!file.delete() && file.exists()) {
                throw IllegalStateException("无法删除符号链接: ${file.name}")
            }
            return
        }
        if (file.isDirectory) {
            file.listFiles()?.forEach { deleteRecursively(it) }
        }
        if (file.exists() && !file.delete()) {
            throw IllegalStateException("无法删除: ${file.absolutePath}")
        }
    }

    private fun rawGuestFile(guestPath: String): File {
        val normalized = normalizeGuestPath(guestPath)
        val root = rootfsDir.canonicalFile
        val relative = normalized.removePrefix("/")
        return if (relative.isEmpty()) root else File(root, relative)
    }

    private fun addDirectoryToZip(
        zip: ZipOutputStream,
        dir: File,
        entryPrefix: String,
        stats: TransferStats,
    ) {
        zip.putNextEntry(ZipEntry("$entryPrefix/"))
        zip.closeEntry()
        val children = dir.listFiles()?.sortedBy { it.name } ?: return
        for (child in children) {
            if (isSymbolicLink(child)) continue
            val childEntry = "$entryPrefix/${child.name}"
            if (child.isDirectory) {
                addDirectoryToZip(zip, child, childEntry, stats)
            } else if (child.isFile) {
                zip.putNextEntry(ZipEntry(childEntry))
                FileInputStream(child).use { input ->
                    stats.bytes += input.copyTo(zip, BUFFER_SIZE)
                }
                zip.closeEntry()
                stats.files++
            }
        }
    }

    private fun copyDocumentTree(
        contentResolver: ContentResolver,
        treeUri: Uri,
        parentDocId: String,
        destDir: File,
        overwrite: Boolean,
        stats: TransferStats,
    ) {
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
            treeUri,
            parentDocId,
        )
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        val cursor = contentResolver.query(childrenUri, projection, null, null, null)
            ?: throw IllegalStateException("无法读取所选文件夹")
        cursor.use { c ->
            val idIdx = c.getColumnIndexOrThrow(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID
            )
            val nameIdx = c.getColumnIndexOrThrow(
                DocumentsContract.Document.COLUMN_DISPLAY_NAME
            )
            val mimeIdx = c.getColumnIndexOrThrow(
                DocumentsContract.Document.COLUMN_MIME_TYPE
            )
            while (c.moveToNext()) {
                val docId = c.getString(idIdx) ?: continue
                val name = sanitizeFileName(c.getString(nameIdx) ?: "file")
                val mime = c.getString(mimeIdx)
                val childUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                val outFile = File(destDir, name)
                if (mime == DocumentsContract.Document.MIME_TYPE_DIR) {
                    if (outFile.exists() && !outFile.isDirectory) {
                        throw IllegalArgumentException("无法创建目录（同名文件已存在）: $name")
                    }
                    if (!outFile.exists()) {
                        outFile.mkdirs()
                        applyMode(outFile, MODE_DIR)
                        stats.directories++
                    }
                    copyDocumentTree(
                        contentResolver,
                        treeUri,
                        docId,
                        outFile,
                        overwrite,
                        stats,
                    )
                } else {
                    if (outFile.exists() && outFile.isDirectory) {
                        throw IllegalArgumentException("无法写入文件（同名目录已存在）: $name")
                    }
                    if (outFile.exists() && !overwrite) {
                        stats.skipped++
                        continue
                    }
                    contentResolver.openInputStream(childUri)?.use { input ->
                        FileOutputStream(outFile).use { out ->
                            stats.bytes += input.copyTo(out, BUFFER_SIZE)
                        }
                    } ?: throw IllegalStateException("无法读取文件: $name")
                    applyMode(outFile, MODE_FILE)
                    stats.files++
                }
            }
        }
    }

    private fun queryDocumentName(
        contentResolver: ContentResolver,
        uri: Uri,
    ): String? {
        return try {
            contentResolver.query(
                uri,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun applyMode(file: File, mode: Int) {
        try {
            Os.chmod(file.absolutePath, mode)
        } catch (_: Exception) {
            try {
                file.setReadable(true, false)
            } catch (_: Exception) {}
        }
    }

    private fun isSymbolicLink(file: File): Boolean {
        return try {
            java.nio.file.Files.isSymbolicLink(file.toPath())
        } catch (_: Exception) {
            false
        }
    }

    private class TransferStats {
        var files = 0
        var directories = 0
        var skipped = 0
        var bytes = 0L
    }

    companion object {
        const val BUFFER_SIZE = 64 * 1024
        const val MODE_FILE = 0b110_100_100 // 0644
        const val MODE_DIR = 0b111_101_101 // 0755
        private const val MAX_ZIP_ENTRIES = 50_000
        private const val MAX_ZIP_BYTES = 4L * 1024L * 1024L * 1024L

        fun sanitizeFileName(name: String): String {
            val base = name.trim()
                .replace('\u0000', ' ')
                .substringAfterLast('/')
                .substringAfterLast('\\')
                .trim()
            if (base.isEmpty() || base == "." || base == "..") {
                return "imported-file"
            }
            return base.take(200)
        }

        /** Returns null when a zip entry path would be absolute or escape the target. */
        fun normalizeZipEntryPath(name: String): String? {
            val normalized = name.replace('\\', '/')
            if (normalized.startsWith("/")) return null
            val segments = normalized.split('/')
                .filter { it.isNotEmpty() && it != "." }
            if (segments.any { it == ".." }) return null
            return segments.joinToString("/")
        }
    }
}
