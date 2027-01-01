package com.example.batch_mover

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import android.os.storage.StorageManager
import java.io.File

/** 存储卷探测与「所有文件访问权限」判断（参考 FTP1 的 StorageUtils）。 */
object StorageVolumes {
    fun hasAllFilesAccess(context: Context): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                Environment.isExternalStorageManager()
            } else {
                context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) ==
                        PackageManager.PERMISSION_GRANTED
            }
        } catch (_: Throwable) {
            false
        }
    }

    /** 内部共享存储根目录，通常是 /storage/emulated/0。 */
    fun internalRoot(): File = Environment.getExternalStorageDirectory()

    /** 可移除存储卡根目录，依次通过 StorageManager、/storage 与应用专属目录反推。 */
    fun removableRoots(context: Context): List<File> {
        val out = ArrayList<File>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val sm = context.getSystemService(Context.STORAGE_SERVICE) as? StorageManager
            for (volume in sm?.storageVolumes.orEmpty()) {
                if (!volume.isRemovable) continue
                val dir = volume.directory
                if (dir != null && dir.isDirectory && !contains(out, dir)) out.add(dir)
            }
        }
        File("/storage").listFiles()?.forEach { candidate ->
            val name = candidate.name
            if (name == "emulated" || name == "self" || name.startsWith(".")) return@forEach
            if (candidate.isDirectory && !contains(out, candidate)) out.add(candidate)
        }
        if (out.isEmpty()) {
            for (dir in context.getExternalFilesDirs(null)) {
                var current: File? = dir
                repeat(4) { current = current?.parentFile }
                val candidate = current ?: continue
                val path = candidate.absolutePath
                if (path.startsWith("/storage/") &&
                    !path.startsWith("/storage/emulated") &&
                    candidate.isDirectory &&
                    !contains(out, candidate)
                ) {
                    out.add(candidate)
                }
            }
        }
        return out
    }

    private fun contains(list: List<File>, target: File): Boolean {
        val path = target.absolutePath
        return list.any { it.absolutePath == path }
    }
}
