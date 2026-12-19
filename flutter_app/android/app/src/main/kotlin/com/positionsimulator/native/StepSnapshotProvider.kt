package com.positionsimulator.native

import android.content.ContentProvider
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri

/**
 * 只读步数快照 ContentProvider。
 *
 * 其他应用读取方式：
 *   ContentResolver.query(Uri.parse("content://com.positionsimulator.steps/current"), null, null, null, null)
 * 返回单行：steps（累计步数）、cadence（当前步频，步/分）、distance_m（累计米）、
 * running（0/1）、updated_at（毫秒时间戳）。
 */
class StepSnapshotProvider : ContentProvider() {
    override fun onCreate(): Boolean = true

    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor {
        val ctx: Context = context ?: throw IllegalStateException("缺少上下文")
        val p = ctx.getSharedPreferences(StepBridge.PREFS, Context.MODE_PRIVATE)
        val cols: List<String> = projection?.filter { it in StepBridge.COLUMNS }?.takeIf { it.isNotEmpty() }
            ?: StepBridge.COLUMNS
        val cursor = MatrixCursor(cols.toTypedArray())
        val row = ArrayList<Any?>()
        for (col in cols) {
            row.add(
                when (col) {
                    "steps" -> p.getLong("steps", 0L)
                    "cadence" -> p.getFloat("cadence", 0f).toDouble()
                    "distance_m" -> p.getFloat("distance_m", 0f).toDouble()
                    "running" -> if (p.getBoolean("running", false)) 1 else 0
                    "updated_at" -> p.getLong("updated_at", 0L)
                    else -> null
                },
            )
        }
        cursor.addRow(row.toTypedArray())
        return cursor
    }

    override fun getType(uri: Uri): String = "vnd.android.cursor.item/vnd.positionsimulator.step"
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?): Int = 0
}
