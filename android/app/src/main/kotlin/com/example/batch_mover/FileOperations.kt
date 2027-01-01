package com.example.batch_mover

import java.io.File

/** 「所有文件访问权限」模式下的直接文件操作，与 SAF 分支返回相同的数据结构。 */
object FileOperations {
    fun listByPath(dir: String, recursive: Boolean): List<Map<String, Any>> {
        val root = File(dir)
        if (!root.isDirectory || !root.canRead()) {
            throw IllegalStateException("无法读取目录：$dir")
        }
        val files = ArrayList<Map<String, Any>>()
        fun walk(folder: File, relative: String) {
            val children = folder.listFiles() ?: return
            for (child in children) {
                if (child.isDirectory) {
                    if (recursive) {
                        val next = if (relative.isEmpty()) child.name else "$relative/${child.name}"
                        walk(child, next)
                    }
                } else if (child.isFile) {
                    val modified = child.lastModified()
                    files.add(
                        mapOf(
                            "id" to child.absolutePath,
                            "name" to child.name,
                            "size" to child.length(),
                            // java.io.File 无法读取 FAT/exFAT 创建时间，降级为修改时间
                            "createdAtMs" to modified,
                            "modifiedAtMs" to modified,
                            "relativePath" to relative,
                            "parentId" to folder.absolutePath
                        )
                    )
                }
            }
        }
        walk(root, "")
        return files
    }

    fun listSubDirectories(path: String): Map<String, Any> {
        val dir = File(path)
        val readable = dir.isDirectory && dir.canRead()
        val children = if (readable) {
            dir.listFiles()?.filter { it.isDirectory }?.sortedWith(
                compareBy(String.CASE_INSENSITIVE_ORDER) { it.name }
            ).orEmpty()
        } else {
            emptyList()
        }
        return mapOf(
            "readable" to readable,
            "dirs" to children.map { mapOf("name" to it.name, "path" to it.absolutePath) }
        )
    }

    /** 实际创建并删除一个临时探测文件，返回失败原因；null 表示可写。 */
    fun probeWritable(target: File): String? {
        if (!target.isDirectory) return "目录不存在或不是文件夹"
        val stamp = System.nanoTime()
        var lastError: String? = null
        for (name in listOf(".fm1_probe_$stamp", "fm1_probe_$stamp.tmp")) {
            val probe = File(target, name)
            try {
                probe.outputStream().use { it.write(1) }
                probe.delete()
                return null
            } catch (e: Exception) {
                probe.delete()
                lastError = "${e.javaClass.simpleName}: ${e.message}"
            }
        }
        return lastError ?: "未知写入错误"
    }

    fun canWriteDir(path: String): Boolean = probeWritable(File(path)) == null

    fun transferByPath(
        targetDir: String,
        items: List<Map<String, Any>>,
        copyOnly: Boolean,
        renameOnConflict: Boolean,
    ): Map<String, Any> {
        val target = File(targetDir)
        // File.canWrite() 在 Android FUSE / 部分厂商 ROM 上可能误判，
        // 以实际写入探测为准。
        val probeFailure = probeWritable(target)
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
            val sourceDir = item["parentId"] as? String ?: File(id).parent.orEmpty()

            var finalName = originalName
            if (usedNames.contains(finalName)) {
                if (!renameOnConflict) continue
                finalName = uniqueName(originalName, usedNames)
            }
            usedNames.add(finalName)

            try {
                val src = File(id)
                val dest = File(target, finalName)
                if (copyOnly) {
                    copyFile(src, dest)
                } else if (!src.renameTo(dest)) {
                    // 跨分区/挂载点 rename 失败，退化为复制 + 删除
                    copyFile(src, dest)
                    if (!src.delete()) {
                        throw IllegalStateException("已复制但无法删除源文件")
                    }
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

    fun deleteByPath(ids: List<String>): Map<String, Any> {
        val deleted = ArrayList<String>()
        val errors = ArrayList<String>()
        for (id in ids) {
            try {
                val file = File(id)
                if (file.isFile && file.delete()) {
                    deleted.add(id)
                } else {
                    errors.add("删除失败：${file.name}")
                }
            } catch (e: Exception) {
                errors.add("删除失败：${e.message ?: id}")
            }
        }
        return mapOf("deletedIds" to deleted, "errors" to errors)
    }

    fun restoreByPath(records: List<Map<String, Any>>): List<Map<String, Any>> {
        val restored = ArrayList<Map<String, Any>>()
        for (record in records.asReversed()) {
            try {
                val current = File(record["targetId"] as String)
                val sourceDirStr = record["sourceDir"] as String
                val targetDirStr = record["targetDir"] as String
                val sourceDir = File(sourceDirStr)
                val originalName = record["originalName"] as String
                val size = (record["size"] as? Number)?.toLong() ?: 0L

                val usedNames = HashSet<String>()
                sourceDir.listFiles()?.forEach { usedNames.add(it.name) }
                var restoreName = originalName
                if (usedNames.contains(restoreName)) {
                    restoreName = uniqueName(originalName, usedNames)
                }
                val dest = File(sourceDir, restoreName)
                if (!current.renameTo(dest)) {
                    copyFile(current, dest)
                    if (!current.delete()) continue
                }
                restored.add(
                    mapOf(
                        "sourceId" to (record["sourceId"] as String),
                        "targetId" to dest.absolutePath,
                        "originalName" to originalName,
                        "finalName" to restoreName,
                        "size" to size,
                        "sourceDir" to sourceDirStr,
                        "targetDir" to targetDirStr
                    )
                )
            } catch (_: Exception) {
                // 单个文件撤销失败则跳过，其余继续
            }
        }
        return restored
    }

    private fun copyFile(src: File, dest: File) {
        src.inputStream().use { input ->
            dest.outputStream().use { output -> input.copyTo(output) }
        }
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
}
