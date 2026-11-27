package com.example.project_usst

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.cos.COSBase
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.interactive.documentnavigation.outline.PDOutlineItem
import com.tom_roush.pdfbox.text.PDFTextStripper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Collections
import java.util.IdentityHashMap
import java.util.concurrent.Executors

/**
 * 培养计划 PDF 书签解析、页面标题兜底扫描与无损按页裁切/合并通道。
 *
 * 使用 `MemoryUsageSetting.setupTempFileOnly()` 避免 10MB+ 汇编 PDF 在低内存机型上 OOM。
 */
object PdfTrimHandler {
    private const val CHANNEL = "litang/pdf_trim"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var initialized = false

    private fun ensureInit(context: Context) {
        if (!initialized) {
            synchronized(this) {
                if (!initialized) {
                    PDFBoxResourceLoader.init(context.applicationContext)
                    initialized = true
                }
            }
        }
    }

    private fun memorySetting(context: Context): MemoryUsageSetting {
        val scratchDir = File(context.cacheDir, "pdfbox_scratch")
        if (!scratchDir.exists()) scratchDir.mkdirs()
        return MemoryUsageSetting.setupMixed(32L * 1024 * 1024).setTempDir(scratchDir)
    }

    fun register(messenger: BinaryMessenger, context: Context) {
        val appContext = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "inspect" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrEmpty()) {
                        result.error("invalid_args", "缺少 path", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            ensureInit(appContext)
                            val payload = inspectPdf(appContext, path)
                            mainHandler.post { result.success(payload) }
                        } catch (e: Throwable) {
                            mainHandler.post {
                                result.error("pdf_inspect_failed", e.message, null)
                            }
                        }
                    }
                }

                "scanPageHeadings" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrEmpty()) {
                        result.error("invalid_args", "缺少 path", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            ensureInit(appContext)
                            val payload = scanPageHeadings(appContext, path)
                            mainHandler.post { result.success(payload) }
                        } catch (e: Throwable) {
                            mainHandler.post {
                                result.error("pdf_scan_failed", e.message, null)
                            }
                        }
                    }
                }

                "extractPages" -> {
                    @Suppress("UNCHECKED_CAST")
                    val inputs = call.argument<List<Map<String, Any>>>("inputs")
                    val outputPath = call.argument<String>("outputPath")
                    if (inputs.isNullOrEmpty() || outputPath.isNullOrEmpty()) {
                        result.error("invalid_args", "缺少 inputs 或 outputPath", null)
                        return@setMethodCallHandler
                    }
                    executor.execute {
                        try {
                            ensureInit(appContext)
                            val pagesWritten = extractPages(appContext, inputs, outputPath)
                            mainHandler.post {
                                result.success(
                                    mapOf(
                                        "outputPath" to outputPath,
                                        "pageCount" to pagesWritten,
                                    ),
                                )
                            }
                        } catch (e: Throwable) {
                            mainHandler.post {
                                result.error("pdf_extract_failed", e.message, null)
                            }
                        }
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun inspectPdf(context: Context, path: String): Map<String, Any> {
        val file = File(path)
        PDDocument.load(file, memorySetting(context)).use { doc ->
            val pageCount = doc.numberOfPages
            val outlines = ArrayList<Map<String, Any>>()
            val root = doc.documentCatalog.documentOutline
            if (root != null) {
                val visited = Collections.newSetFromMap(IdentityHashMap<COSBase, Boolean>())
                collectOutlines(doc, root.firstChild, 0, outlines, visited)
            }
            return mapOf(
                "pageCount" to pageCount,
                "outlines" to outlines,
            )
        }
    }

    private fun scanPageHeadings(context: Context, path: String): List<Map<String, Any>> {
        val file = File(path)
        PDDocument.load(file, memorySetting(context)).use { doc ->
            val total = doc.numberOfPages
            val stripper = PDFTextStripper()
            val headings = ArrayList<Map<String, Any>>(total)
            for (page in 1..total) {
                val lines = try {
                    stripper.startPage = page
                    stripper.endPage = page
                    val raw = stripper.getText(doc) ?: ""
                    raw.lineSequence()
                        .map { it.trim() }
                        .filter { it.isNotEmpty() }
                        .take(8)
                        .toList()
                } catch (_: Throwable) {
                    emptyList()
                }
                if (lines.isNotEmpty()) {
                    headings.add(
                        mapOf(
                            "page" to page,
                            "lines" to lines,
                        ),
                    )
                }
            }
            return headings
        }
    }

    private fun collectOutlines(
        doc: PDDocument,
        first: PDOutlineItem?,
        level: Int,
        out: MutableList<Map<String, Any>>,
        visited: MutableSet<COSBase>,
    ) {
        if (level >= 64) return
        var current = first
        while (current != null) {
            if (!visited.add(current.cosObject)) break
            val title = current.title?.trim().orEmpty()
            val page = try {
                current.findDestinationPage(doc)
            } catch (_: Throwable) {
                null
            }
            val index = if (page != null) doc.pages.indexOf(page) else -1
            if (title.isNotEmpty() && index >= 0) {
                out.add(
                    mapOf(
                        "title" to title,
                        "page" to (index + 1),
                        "level" to level,
                    ),
                )
            }
            val child = current.firstChild
            if (child != null) {
                collectOutlines(doc, child, level + 1, out, visited)
            }
            current = current.nextSibling
        }
    }

    private fun extractPages(
        context: Context,
        inputs: List<Map<String, Any>>,
        outputPath: String,
    ): Int {
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()
        val tempFile = File("$outputPath.part")
        if (tempFile.exists()) tempFile.delete()

        val setting = memorySetting(context)
        val srcDocs = ArrayList<PDDocument>(inputs.size)
        val outDoc = PDDocument(setting)
        var committed = false
        try {
            try {
                for (input in inputs) {
                    val srcPath = input["path"] as? String ?: continue
                    @Suppress("UNCHECKED_CAST")
                    val ranges = input["ranges"] as? List<List<Number>> ?: continue
                    // PDFBox 的 importPage 延迟读取 COSStream，必须等 outDoc.save 完成再统一关闭源文档。
                    val srcDoc = PDDocument.load(File(srcPath), setting)
                    srcDocs.add(srcDoc)
                    val total = srcDoc.numberOfPages
                    if (total <= 0) continue
                    for (range in ranges) {
                        if (range.size < 2) continue
                        val rawStart = range[0].toInt()
                        val rawEnd = range[1].toInt()
                        if (rawStart > rawEnd || rawEnd < 1 || rawStart > total) continue
                        val start = rawStart.coerceAtLeast(1)
                        val end = rawEnd.coerceAtMost(total)
                        for (pageNum in start..end) {
                            outDoc.importPage(srcDoc.getPage(pageNum - 1))
                        }
                    }
                }
                if (outDoc.numberOfPages == 0) {
                    throw IllegalStateException("未导出任何页面")
                }
                outDoc.save(tempFile)
            } finally {
                try {
                    outDoc.close()
                } catch (_: Throwable) {}
                for (src in srcDocs) {
                    try {
                        src.close()
                    } catch (_: Throwable) {}
                }
            }

            val writtenPages: Int
            PDDocument.load(tempFile, setting).use { check ->
                writtenPages = check.numberOfPages
            }
            if (writtenPages <= 0) {
                throw IllegalStateException("导出 PDF 校验失败：页面数为 0")
            }
            if (outFile.exists()) outFile.delete()
            if (!tempFile.renameTo(outFile)) {
                tempFile.copyTo(outFile, overwrite = true)
                tempFile.delete()
            }
            committed = true
            return writtenPages
        } finally {
            if (!committed && tempFile.exists()) {
                tempFile.delete()
            }
        }
    }
}
