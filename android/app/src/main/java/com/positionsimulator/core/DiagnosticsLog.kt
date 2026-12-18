package com.positionsimulator.core

import android.content.Context
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** 对应 iOS 的诊断日志类（fileURL/entries/save:/record:detail:/text/clear）。 */
class DiagnosticsLog(private val ctx: Context) {
    private val file: File get() = File(ctx.filesDir, "diagnostics.json")

    fun entries(): List<String> = try {
        if (!file.exists()) emptyList() else file.readLines().filter { it.isNotBlank() }
    } catch (e: Exception) { emptyList() }

    fun record(detail: String) {
        val line = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date()) + " " + detail
        try { file.appendText(line + "\n") } catch (_: Exception) {}
    }

    fun text(): String = entries().joinToString("\n").ifEmpty { "暂无记录。" }
    fun clear() = try { file.writeText("") } catch (_: Exception) {}
}
