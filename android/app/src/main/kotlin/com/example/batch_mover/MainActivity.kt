package com.example.batch_mover

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.DocumentsContract
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.documentfile.provider.DocumentFile
import java.io.File
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "batch_mover/files"
        private const val REQ_PICK_DIR = 9101
        private const val REQ_STORAGE_PERMISSION = 9102
        private const val PREFS = "batch_mover_prefs"
        private const val COLUMN_DATE_ADDED = "date_added"
    }

    private var pendingPickResult: MethodChannel.Result? = null
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        channel?.setMethodCallHandler { call, result -> handleCall(call, result) }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQ_PICK_DIR) return
        val pending = pendingPickResult ?: return
        pendingPickResult = null
        if (resultCode == Activity.RESULT_OK && data?.data != null) {
            val uri = data.data!!
            try {
                contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                )
            } catch (_: Exception) {
                // 某些 provider 不支持持久化授权，本次会话仍可读写
            }
            pending.success(uri.toString())
        } else {
            pending.success(null)
        }
    }

    private fun handleCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickDirectory" -> startPickDirectory(result)
            "listFiles" -> listFiles(call, result)
            "moveFiles" -> transferFiles(call, result, copyOnly = false)
            "copyFiles" -> transferFiles(call, result, copyOnly = true)
            "deleteFiles" -> deleteFiles(call, result)
            "restoreFiles" -> restoreFiles(call, result)
            "loadSavedDirectories" -> loadSavedDirectories(result)
            "saveDirectories" -> saveDirectories(call, result)
            "loadSetting" -> result.success(
                getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .getString(call.argument<String>("key"), null)
            )
            "saveSetting" -> {
                val key = call.argument<String>("key")
                val value = call.argument<String>("value")
                val editor = getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                if (value == null) editor.remove(key) else editor.putString(key, value)
                editor.apply()
                result.success(null)
            }
            "hasFullStorageAccess" -> result.success(StorageVolumes.hasAllFilesAccess(this))
            "requestFullStorageAccess" -> requestFullStorageAccess(result)
            "listStorageVolumes" -> listStorageVolumes(result)
            "listSubDirs" -> listSubDirs(call, result)
            "checkDirWritable" -> checkDirWritable(call, result)
            else -> result.notImplemented()
        }
    }

    private fun startPickDirectory(result: MethodChannel.Result) {
        if (pendingPickResult != null) {
            result.error("BUSY", "已有目录选择请求在进行中", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        }
        pendingPickResult = result
        try {
            startActivityForResult(intent, REQ_PICK_DIR)
        } catch (e: Exception) {
            pendingPickResult = null
            result.error("PICK_FAILED", e.message, null)
        }
    }

    private fun listFiles(call: MethodCall, result: MethodChannel.Result) {
        val dir = call.argument<String>("dir") ?: run {
            result.error("BAD_ARGS", "缺少目录参数", null)
            return
        }
        val recursive = call.argument<Boolean>("recursive") ?: false
        if (dir.startsWith("/")) {
            try {
                result.success(FileOperations.listByPath(dir, recursive))
            } catch (e: Exception) {
                result.error("LIST_FAILED", e.message, null)
            }
            return
        }
        val treeUri = try {
            Uri.parse(dir)
        } catch (_: Exception) {
            result.error("BAD_URI", "目录 Uri 无效", null)
            return
        }
        val root = try {
            DocumentFile.fromTreeUri(this, treeUri)
        } catch (_: Exception) {
            null
        }
        if (root == null || !root.exists() || !root.canRead()) {
            result.error("DIR_ERROR", "无法访问该目录，请重新授权", null)
            return
        }
        val defaultParent = parentDocumentUri(treeUri).toString()
        val files = ArrayList<Map<String, Any>>()
        fun walk(dirFile: DocumentFile, relative: String) {
            for (child in dirFile.listFiles()) {
                if (child.isDirectory) {
                    if (recursive) {
                        val nextRel = if (relative.isEmpty()) {
                            child.name.orEmpty()
                        } else {
                            "$relative/${child.name.orEmpty()}"
                        }
                        walk(child, nextRel)
                    }
                } else if (child.isFile) {
                    val modified = child.lastModified()
                    val created = queryDateAdded(child.uri).takeIf { it > 0 } ?: modified
                    files.add(
                        mapOf(
                            "id" to child.uri.toString(),
                            "name" to (child.name ?: child.uri.lastPathSegment ?: "未知文件"),
                            "size" to child.length(),
                            "createdAtMs" to created,
                            "modifiedAtMs" to modified,
                            "relativePath" to relative,
                            "parentId" to (child.parentFile?.uri?.toString() ?: defaultParent)
                        )
                    )
                }
            }
        }
        try {
            walk(root, "")
            result.success(files)
        } catch (e: Exception) {
            result.error("LIST_FAILED", e.message, null)
        }
    }

    private fun queryDateAdded(uri: Uri): Long {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return 0L
        return try {
            contentResolver.query(
                uri,
                arrayOf(COLUMN_DATE_ADDED),
                null,
                null,
                null
            )?.use { cursor ->
                val idx = cursor.getColumnIndex(COLUMN_DATE_ADDED)
                if (idx >= 0 && cursor.moveToFirst() && !cursor.isNull(idx)) {
                    cursor.getLong(idx)
                } else {
                    0L
                }
            } ?: 0L
        } catch (_: Exception) {
            0L
        }
    }

    private fun transferFiles(call: MethodCall, result: MethodChannel.Result, copyOnly: Boolean) {
        val sourceDir = call.argument<String>("sourceDir") ?: ""
        val targetDir = call.argument<String>("targetDir") ?: run {
            result.error("BAD_ARGS", "缺少目标目录", null)
            return
        }
        val renameOnConflict = call.argument<String>("conflictPolicy") != "skip"
        @Suppress("UNCHECKED_CAST")
        val items = call.argument<List<Map<String, Any>>>("files") ?: emptyList()
        if (items.isEmpty()) {
            result.success(
                mapOf("moved" to emptyList<Map<String, Any>>(), "errors" to emptyList<String>())
            )
            return
        }

        // 源文件标识可能是直接路径（App 内浏览）或 SAF Uri（系统选择器），
        // 目标目录同理，因此支持四种组合，避免混用时报错。
        val firstId = items.first()["id"] as? String
        val sourceIsPath = firstId?.startsWith("/") == true ||
            (firstId == null && sourceDir.startsWith("/"))
        val targetIsPath = targetDir.startsWith("/")

        try {
            val payload = when {
                sourceIsPath && targetIsPath ->
                    FileOperations.transferByPath(targetDir, items, copyOnly, renameOnConflict)
                !sourceIsPath && !targetIsPath ->
                    transferSafToSaf(sourceDir, targetDir, items, copyOnly, renameOnConflict)
                sourceIsPath ->
                    transferPathToSaf(targetDir, items, copyOnly, renameOnConflict)
                else ->
                    transferSafToPath(targetDir, items, copyOnly, renameOnConflict)
            }
            result.success(payload)
        } catch (e: Exception) {
            val hasAccess = StorageVolumes.hasAllFilesAccess(this)
            val legacy = Build.VERSION.SDK_INT < Build.VERSION_CODES.R
            val env = "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})"
            val hint = when {
                !hasAccess && legacy ->
                    "未授予存储写入权限 [$env]，请点击「去授权」允许 FM1 读写存储后重试，或改用系统目录选择器授权目标目录"
                !hasAccess ->
                    "未开启「所有文件访问权限」[$env]，请到系统设置中允许 FM1 管理所有文件后重试，或改用系统目录选择器授权目标目录"
                legacy ->
                    "已授予存储权限但写入仍被拒绝 [$env]；该版本系统可能限制直接写入此目录，请点下方「改用系统选择器」授权目标目录后重试"
                else ->
                    "已开启所有文件访问权限但仍写入失败 [$env]，可能目标目录只读或空间不足，建议改用系统目录选择器授权目标目录"
            }
            result.error("TRANSFER_FAILED", "${e.message}；$hint", null)
        }
    }

    private fun transferSafToSaf(
        sourceDir: String,
        targetDir: String,
        items: List<Map<String, Any>>,
        copyOnly: Boolean,
        renameOnConflict: Boolean,
    ): Map<String, Any> {
        val targetTree = Uri.parse(targetDir)
        val targetRoot = try {
            DocumentFile.fromTreeUri(this, targetTree)
        } catch (_: Exception) {
            null
        }
        if (targetRoot == null || !targetRoot.exists() || !targetRoot.canWrite()) {
            throw IllegalStateException("目标目录不可写，请重新授权")
        }

        val usedNames = HashSet<String>()
        for (child in targetRoot.listFiles()) {
            child.name?.let { usedNames.add(it) }
        }
        val targetParentUri = parentDocumentUri(targetTree)
        val moved = ArrayList<Map<String, Any>>()
        val errors = ArrayList<String>()

        for (item in items) {
            val id = item["id"] as? String ?: continue
            val originalName = item["name"] as? String ?: continue
            val size = (item["size"] as? Number)?.toLong() ?: 0L
            val srcUri = Uri.parse(id)
            val parentUri = (item["parentId"] as? String)?.let { Uri.parse(it) }
                ?: parentDocumentUri(Uri.parse(sourceDir))
            var finalName = originalName
            if (usedNames.contains(finalName)) {
                if (!renameOnConflict) continue
                finalName = uniqueName(originalName, usedNames)
            }
            usedNames.add(finalName)
            try {
                val resultUri = if (copyOnly) {
                    copyTo(srcUri, targetRoot, finalName)
                } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val raw = DocumentsContract.moveDocument(
                        contentResolver, srcUri, parentUri, targetParentUri
                    ) ?: throw IllegalStateException("moveDocument 返回空")
                    if (finalName != originalName) {
                        DocumentsContract.renameDocument(contentResolver, raw, finalName) ?: raw
                    } else {
                        raw
                    }
                } else {
                    copyAndDelete(srcUri, targetRoot, finalName)
                }
                moved.add(
                    mapOf(
                        "sourceId" to id,
                        "targetId" to resultUri.toString(),
                        "originalName" to originalName,
                        "finalName" to finalName,
                        "size" to size,
                        "sourceDir" to sourceDir,
                        "targetDir" to targetDir
                    )
                )
            } catch (e: Exception) {
                if (!copyOnly) {
                    try {
                        val copied = copyAndDelete(srcUri, targetRoot, finalName)
                        moved.add(
                            mapOf(
                                "sourceId" to id,
                                "targetId" to copied.toString(),
                                "originalName" to originalName,
                                "finalName" to finalName,
                                "size" to size,
                                "sourceDir" to sourceDir,
                                "targetDir" to targetDir
                            )
                        )
                    } catch (e2: Exception) {
                        errors.add("移动失败：$originalName · ${e2.message ?: e.message}")
                    }
                } else {
                    errors.add("复制失败：$originalName · ${e.message}")
                }
            }
        }
        return mapOf("moved" to moved, "errors" to errors)
    }

    /** 源为直接路径（App 内浏览），目标为 SAF Uri：按字节流复制。 */
    private fun transferPathToSaf(
        targetDir: String,
        items: List<Map<String, Any>>,
        copyOnly: Boolean,
        renameOnConflict: Boolean,
    ): Map<String, Any> {
        val targetRoot = try {
            DocumentFile.fromTreeUri(this, Uri.parse(targetDir))
        } catch (_: Exception) {
            null
        }
        if (targetRoot == null || !targetRoot.exists() || !targetRoot.canWrite()) {
            throw IllegalStateException("目标目录不可写，请重新授权")
        }
        val usedNames = HashSet<String>()
        for (child in targetRoot.listFiles()) {
            child.name?.let { usedNames.add(it) }
        }
        val moved = ArrayList<Map<String, Any>>()
        val errors = ArrayList<String>()

        for (item in items) {
            val id = item["id"] as? String ?: continue
            val originalName = item["name"] as? String ?: continue
            val size = (item["size"] as? Number)?.toLong() ?: 0L
            val sourceDir = item["parentId"] as? String ?: File(id).parent.orEmpty()
            var finalName = originalName
            if (usedNames.contains(finalName)) {
                if (!renameOnConflict) continue
                finalName = uniqueName(originalName, usedNames)
            }
            usedNames.add(finalName)
            try {
                val src = File(id)
                val dest = targetRoot.createFile(guessMime(finalName), finalName)
                    ?: throw IllegalStateException("无法在目标目录创建文件")
                contentResolver.openOutputStream(dest.uri).use { output ->
                    requireNotNull(output) { "无法写入目标文件" }
                    src.inputStream().use { input -> input.copyTo(output) }
                }
                if (!copyOnly && !src.delete()) {
                    throw IllegalStateException("已复制但无法删除源文件")
                }
                moved.add(
                    mapOf(
                        "sourceId" to id,
                        "targetId" to dest.uri.toString(),
                        "originalName" to originalName,
                        "finalName" to finalName,
                        "size" to size,
                        "sourceDir" to sourceDir,
                        "targetDir" to targetDir
                    )
                )
            } catch (e: Exception) {
                errors.add("${if (copyOnly) "复制" else "移动"}失败：$originalName · ${e.message}")
            }
        }
        return mapOf("moved" to moved, "errors" to errors)
    }

    /** 源为 SAF Uri，目标为直接路径（App 内浏览）：按字节流复制。 */
    private fun transferSafToPath(
        targetDir: String,
        items: List<Map<String, Any>>,
        copyOnly: Boolean,
        renameOnConflict: Boolean,
    ): Map<String, Any> {
        val target = File(targetDir)
        val probeFailure = FileOperations.probeWritable(target)
        if (probeFailure != null) {
            throw IllegalStateException("目标目录不可写：$targetDir · $probeFailure")
        }
        val usedNames = HashSet<String>()
        target.listFiles()?.forEach { usedNames.add(it.name) }
        val moved = ArrayList<Map<String, Any>>()
        val errors = ArrayList<String>()

        for (item in items) {
            val id = item["id"] as? String ?: continue
            val originalName = item["name"] as? String ?: continue
            val size = (item["size"] as? Number)?.toLong() ?: 0L
            val sourceDir = item["parentId"] as? String ?: ""
            var finalName = originalName
            if (usedNames.contains(finalName)) {
                if (!renameOnConflict) continue
                finalName = uniqueName(originalName, usedNames)
            }
            usedNames.add(finalName)
            try {
                val srcUri = Uri.parse(id)
                val dest = File(target, finalName)
                contentResolver.openInputStream(srcUri).use { input ->
                    requireNotNull(input) { "无法读取源文件" }
                    dest.outputStream().use { output -> input.copyTo(output) }
                }
                if (!copyOnly && !DocumentsContract.deleteDocument(contentResolver, srcUri)) {
                    throw IllegalStateException("已复制但无法删除源文件")
                }
                moved.add(
                    mapOf(
                        "sourceId" to id,
                        "targetId" to dest.absolutePath,
                        "originalName" to originalName,
                        "finalName" to finalName,
                        "size" to size,
                        "sourceDir" to sourceDir,
                        "targetDir" to targetDir
                    )
                )
            } catch (e: Exception) {
                errors.add("${if (copyOnly) "复制" else "移动"}失败：$originalName · ${e.message}")
            }
        }
        return mapOf("moved" to moved, "errors" to errors)
    }

    private fun restoreFiles(call: MethodCall, result: MethodChannel.Result) {
        @Suppress("UNCHECKED_CAST")
        val records = call.argument<List<Map<String, Any>>>("records") ?: emptyList()
        val restored = ArrayList<Map<String, Any>>()
        for (record in records.asReversed()) {
            try {
                restored.add(restoreOne(record))
            } catch (_: Exception) {
                // 单个文件撤销失败则跳过，其余继续
            }
        }
        result.success(restored)
    }

    private fun restoreOne(record: Map<String, Any>): Map<String, Any> {
        val targetIdStr = record["targetId"] as String
        val sourceDirStr = record["sourceDir"] as String
        val targetDirStr = record["targetDir"] as String
        val originalName = record["originalName"] as String
        val finalName = record["finalName"] as String
        val sizeValue = ((record["size"] as? Number)?.toLong()) ?: 0L

        val targetIsPath = targetIdStr.startsWith("/")
        val sourceIsPath = sourceDirStr.startsWith("/")
        var restoreName = originalName
        val actualTargetId: String

        when {
            targetIsPath && sourceIsPath -> {
                val current = File(targetIdStr)
                val sourceDir = File(sourceDirStr)
                restoreName = uniqueIfNeeded(originalName, sourceDir)
                val dest = File(sourceDir, restoreName)
                if (!current.renameTo(dest)) {
                    current.inputStream().use { input ->
                        dest.outputStream().use { output -> input.copyTo(output) }
                    }
                    if (!current.delete()) throw IllegalStateException("无法删除已复制的副本")
                }
                actualTargetId = dest.absolutePath
            }
            !targetIsPath && !sourceIsPath -> {
                val targetId = Uri.parse(targetIdStr)
                val sourceDir = Uri.parse(sourceDirStr)
                val currentDir = Uri.parse(targetDirStr)
                val sourceRoot = DocumentFile.fromTreeUri(this, sourceDir)
                    ?: throw IllegalStateException("原目录不可访问")
                restoreName = uniqueIfNeeded(originalName, sourceRoot)
                val actualUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    val moved = DocumentsContract.moveDocument(
                        contentResolver, targetId, parentDocumentUri(currentDir),
                        parentDocumentUri(sourceDir)
                    ) ?: throw IllegalStateException("moveDocument 返回空")
                    if (restoreName != finalName) {
                        DocumentsContract.renameDocument(contentResolver, moved, restoreName) ?: moved
                    } else {
                        moved
                    }
                } else {
                    copyAndDelete(targetId, sourceRoot, restoreName)
                }
                actualTargetId = actualUri.toString()
            }
            !targetIsPath && sourceIsPath -> {
                // 副本在 SAF 目录，原目录是直接路径
                val sourceDir = File(sourceDirStr)
                restoreName = uniqueIfNeeded(originalName, sourceDir)
                val dest = File(sourceDir, restoreName)
                contentResolver.openInputStream(Uri.parse(targetIdStr)).use { input ->
                    requireNotNull(input) { "无法读取副本" }
                    dest.outputStream().use { output -> input.copyTo(output) }
                }
                DocumentsContract.deleteDocument(contentResolver, Uri.parse(targetIdStr))
                actualTargetId = dest.absolutePath
            }
            else -> {
                // 副本是直接路径，原目录是 SAF tree Uri
                val sourceRoot = DocumentFile.fromTreeUri(this, Uri.parse(sourceDirStr))
                    ?: throw IllegalStateException("原目录不可访问")
                restoreName = uniqueIfNeeded(originalName, sourceRoot)
                val dest = sourceRoot.createFile(guessMime(restoreName), restoreName)
                    ?: throw IllegalStateException("无法在原目录创建文件")
                File(targetIdStr).inputStream().use { input ->
                    contentResolver.openOutputStream(dest.uri).use { output ->
                        requireNotNull(output) { "无法写入原目录" }
                        input.copyTo(output)
                    }
                }
                File(targetIdStr).delete()
                actualTargetId = dest.uri.toString()
            }
        }
        return mapOf(
            "sourceId" to (record["sourceId"] as String),
            "targetId" to actualTargetId,
            "originalName" to originalName,
            "finalName" to restoreName,
            "size" to sizeValue,
            "sourceDir" to sourceDirStr,
            "targetDir" to targetDirStr
        )
    }

    private fun deleteFiles(call: MethodCall, result: MethodChannel.Result) {
        val ids = call.argument<List<String>>("ids") ?: emptyList()
        val deletedIds = ArrayList<String>()
        val errors = ArrayList<String>()
        for (id in ids) {
            try {
                val ok = if (id.startsWith("/")) {
                    val file = File(id)
                    file.isFile && file.delete()
                } else {
                    DocumentsContract.deleteDocument(contentResolver, Uri.parse(id))
                }
                if (!ok) {
                    errors.add("删除失败：${id.substringAfterLast('/')}")
                } else {
                    deletedIds.add(id)
                }
            } catch (e: Exception) {
                errors.add("删除失败：${e.message ?: id}")
            }
        }
        result.success(mapOf("deletedIds" to deletedIds, "errors" to errors))
    }

    private fun copyTo(srcUri: Uri, targetRoot: DocumentFile, name: String): Uri {
        val mime = contentResolver.getType(srcUri) ?: "application/octet-stream"
        val dest = targetRoot.createFile(mime, name)
            ?: throw IllegalStateException("无法在目标目录创建文件")
        contentResolver.openInputStream(srcUri).use { input ->
            contentResolver.openOutputStream(dest.uri).use { output ->
                requireNotNull(input) { "无法读取源文件" }
                requireNotNull(output) { "无法写入目标文件" }
                input.copyTo(output)
            }
        }
        return dest.uri
    }

    private fun copyAndDelete(srcUri: Uri, targetRoot: DocumentFile, name: String): Uri {
        val dest = copyTo(srcUri, targetRoot, name)
        DocumentsContract.deleteDocument(contentResolver, srcUri)
        return dest
    }

    private fun parentDocumentUri(treeUri: Uri): Uri {
        val authority = treeUri.authority
            ?: throw IllegalArgumentException("无效目录 Uri：$treeUri")
        val treeId = DocumentsContract.getTreeDocumentId(treeUri)
        return DocumentsContract.buildDocumentUri(authority, treeId)
    }

    private fun uniqueName(name: String, used: Set<String>): String {
        val dot = name.lastIndexOf('.')
        val stem = if (dot > 0) name.substring(0, dot) else name
        val ext = if (dot > 0) name.substring(dot) else ""
        for (i in 1..99999) {
            val candidate = "$stem ($i)$ext"
            if (!used.contains(candidate)) return candidate
        }
        return "${stem}_${System.currentTimeMillis()}$ext"
    }

    private fun guessMime(name: String): String {
        val ext = name.substringAfterLast('.', "").lowercase()
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext)
            ?: "application/octet-stream"
    }

    private fun uniqueIfNeeded(name: String, sourceDir: File): String {
        val used = HashSet<String>()
        sourceDir.listFiles()?.forEach { used.add(it.name) }
        return if (used.contains(name)) uniqueName(name, used) else name
    }

    private fun uniqueIfNeeded(name: String, sourceRoot: DocumentFile): String {
        val used = HashSet<String>()
        sourceRoot.listFiles().forEach { it.name?.let { n -> used.add(n) } }
        return if (used.contains(name)) uniqueName(name, used) else name
    }

    private fun requestFullStorageAccess(result: MethodChannel.Result) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val intent = Intent(
                    Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                    Uri.parse("package:$packageName")
                )
                startActivity(intent)
            } else {
                @Suppress("DEPRECATION")
                requestPermissions(
                    arrayOf(android.Manifest.permission.WRITE_EXTERNAL_STORAGE),
                    REQ_STORAGE_PERMISSION
                )
            }
            result.success(null)
        } catch (e: Exception) {
            result.error("PERMISSION_FAILED", e.message, null)
        }
    }

    private fun listStorageVolumes(result: MethodChannel.Result) {
        val volumes = ArrayList<Map<String, Any>>()
        val internal = StorageVolumes.internalRoot()
        volumes.add(
            mapOf(
                "label" to "内部存储",
                "path" to internal.absolutePath,
                "removable" to false
            )
        )
        val removable = StorageVolumes.removableRoots(this)
        removable.forEachIndexed { index, dir ->
            volumes.add(
                mapOf(
                    "label" to if (removable.size > 1) "外置存储卡 ${index + 1}" else "外置存储卡",
                    "path" to dir.absolutePath,
                    "removable" to true
                )
            )
        }
        result.success(volumes)
    }

    private fun listSubDirs(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: run {
            result.error("BAD_ARGS", "缺少路径参数", null)
            return
        }
        try {
            result.success(FileOperations.listSubDirectories(path))
        } catch (e: Exception) {
            result.error("LIST_FAILED", e.message, null)
        }
    }

    private fun checkDirWritable(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path") ?: run {
            result.error("BAD_ARGS", "缺少路径参数", null)
            return
        }
        result.success(FileOperations.canWriteDir(path))
    }

    private fun loadSavedDirectories(result: MethodChannel.Result) {
        val persisted = contentResolver.persistedUriPermissions
            .filter { it.isWritePermission }
            .map { it.uri.toString() }
            .toSet()
        val fullAccess = StorageVolumes.hasAllFilesAccess(this)
        val available: (String?) -> Boolean = { value ->
            value != null && (persisted.contains(value) || (fullAccess && value.startsWith("/")))
        }
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val source = prefs.getString("source", null)?.takeIf(available)
        val target = prefs.getString("target", null)?.takeIf(available)
        result.success(mapOf("source" to source, "target" to target))
    }

    private fun saveDirectories(call: MethodCall, result: MethodChannel.Result) {
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val editor = prefs.edit()
        call.argument<String>("source")?.let { editor.putString("source", it) }
        call.argument<String>("target")?.let { editor.putString("target", it) }
        editor.apply()
        result.success(null)
    }
}
