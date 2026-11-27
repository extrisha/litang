package com.example.project_usst

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.util.concurrent.Executors

/**
 * 将 App 离线缓存里的课件复制到系统公共 Download/理堂/<课程名>/ 目录。
 *
 * Android 10+ 走 MediaStore.Downloads，无需存储权限；低版本直接写公共 Downloads 目录。
 */
object DownloadExportHandler {
    private const val CHANNEL = "litang/downloads"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger, context: Context) {
        val appContext = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method != "exportToDownloads") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val sourcePath = call.argument<String>("sourcePath")
            val fileName = sanitizeFileName(call.argument<String>("fileName"))
            val subDir = sanitizeSubDir(call.argument<String>("subDir"))
            if (sourcePath.isNullOrEmpty() || fileName.isEmpty()) {
                result.error("invalid_args", "缺少文件路径或文件名", null)
                return@setMethodCallHandler
            }
            executor.execute {
                val ok = exportFile(appContext, File(sourcePath), fileName, subDir)
                mainHandler.post {
                    result.success(ok)
                }
            }
        }
    }

    internal fun sanitizeFileName(raw: String?): String {
        val cleaned = (raw ?: "")
            .replace('\\', '_')
            .replace('/', '_')
            .replace(Regex("[\\u0000-\\u001F]"), "")
            .trim()
        return if (cleaned.isEmpty() || cleaned == "." || cleaned == "..") "download" else cleaned
    }

    internal fun sanitizeSubDir(raw: String?): String {
        val parts = (raw ?: "")
            .replace('\\', '/')
            .split('/')
            .map { it.replace(Regex("[\\u0000-\\u001F]"), "").trim() }
            .filter { it.isNotEmpty() && it != "." && it != ".." }
        return if (parts.isEmpty()) "理堂" else parts.joinToString("/")
    }

    private fun exportFile(
        context: Context,
        source: File,
        fileName: String,
        subDir: String,
    ): Boolean {
        if (!source.exists() || !source.isFile) return false
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val resolver = context.contentResolver
                val relativePath = "${Environment.DIRECTORY_DOWNLOADS}/$subDir"
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, fileName)
                    put(MediaStore.Downloads.RELATIVE_PATH, relativePath)
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                    ?: return false
                try {
                    val stream = resolver.openOutputStream(uri)
                        ?: throw IllegalStateException("openOutputStream returned null")
                    stream.use { out ->
                        FileInputStream(source).use { input ->
                            input.copyTo(out)
                        }
                    }
                    values.clear()
                    values.put(MediaStore.Downloads.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                    true
                } catch (e: Exception) {
                    Log.w("DownloadExport", "写入 MediaStore 失败: $fileName", e)
                    resolver.delete(uri, null, null)
                    false
                }
            } else {
                @Suppress("DEPRECATION")
                val downloads = Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_DOWNLOADS,
                )
                val baseCanonical = downloads.canonicalFile
                val targetDir = File(downloads, subDir)
                if (!targetDir.exists()) {
                    targetDir.mkdirs()
                }
                val dirCanonical = targetDir.canonicalFile
                if (dirCanonical != baseCanonical &&
                    !dirCanonical.path.startsWith(baseCanonical.path + File.separator)
                ) {
                    return false
                }
                val target = uniqueTargetFile(dirCanonical, fileName)
                val targetCanonical = target.canonicalFile
                if (!targetCanonical.path.startsWith(dirCanonical.path + File.separator)) {
                    return false
                }
                try {
                    source.copyTo(targetCanonical, overwrite = false)
                } catch (e: Exception) {
                    if (targetCanonical.exists()) {
                        targetCanonical.delete()
                    }
                    throw e
                }
                true
            }
        } catch (e: Exception) {
            Log.w("DownloadExport", "导出下载文件失败: $fileName", e)
            false
        }
    }

    private fun uniqueTargetFile(dir: File, fileName: String): File {
        var candidate = File(dir, fileName)
        if (!candidate.exists()) return candidate
        val dot = fileName.lastIndexOf('.')
        val hasExt = dot > 0 && dot < fileName.length - 1
        val stem = if (hasExt) fileName.substring(0, dot) else fileName
        val ext = if (hasExt) fileName.substring(dot) else ""
        for (i in 1 until 1000) {
            candidate = File(dir, "$stem ($i)$ext")
            if (!candidate.exists()) return candidate
        }
        return File(dir, "${stem}_${System.currentTimeMillis()}$ext")
    }
}
