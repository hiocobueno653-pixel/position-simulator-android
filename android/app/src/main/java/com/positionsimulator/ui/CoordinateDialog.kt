package com.positionsimulator.ui

import android.app.Activity
import android.app.AlertDialog
import android.text.InputType
import android.view.View
import android.widget.*
import com.positionsimulator.Graph
import com.positionsimulator.core.*

fun Activity.coordinateDialog(title: String, point: Coord, confirm: String, onConfirm: (Coord) -> Unit, onLocate: (Coord) -> Unit) {
    val preferred = CoordinateSystem.from(Graph.store.getString("coordinateInputSystem"))
    val draft = runCatching { CoordinateDraft(point, preferred) }.getOrElse { CoordinateDraft(point, CoordinateSystem.GCJ02) }
    val body = vbox(20)
    body.addView(tv("输入坐标系", 14f).bold())
    val selector = Spinner(this).apply {
        contentDescription = "输入坐标系"
        adapter = ArrayAdapter(this@coordinateDialog, android.R.layout.simple_spinner_dropdown_item, CoordinateSystem.entries.map { it.title })
        minimumHeight = dp(48); setSelection(draft.system.ordinal)
    }
    body.addView(selector)
    body.addView(tv("纬度（-85～85）", 13f, Palette.muted))
    val latitude = field("纬度", draft.latitudeText).apply { contentDescription = "纬度"; inputType = InputType.TYPE_CLASS_NUMBER or InputType.TYPE_NUMBER_FLAG_DECIMAL or InputType.TYPE_NUMBER_FLAG_SIGNED }
    body.addView(latitude)
    body.addView(tv("经度（-180～180）", 13f, Palette.muted))
    val longitude = field("经度", draft.longitudeText).apply { contentDescription = "经度"; inputType = latitude.inputType }
    body.addView(longitude)
    body.addView(tv("切换坐标系会换算当前数值，保持同一位置。粘贴前先选坐标系。换算在本机完成，不会额外请求网络。", 12f, Palette.muted))
    selector.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
        override fun onItemSelected(parent: AdapterView<*>?, view: View?, position: Int, id: Long) {
            val next = CoordinateSystem.entries[position]
            if (next == draft.system) return
            runCatching { draft.switchSystem(next, latitude.text.toString(), longitude.text.toString()) }
                .onSuccess { latitude.setText(draft.latitudeText); longitude.setText(draft.longitudeText); latitude.error = null; longitude.error = null }
                .onFailure { latitude.error = it.message; selector.setSelection(draft.system.ordinal) }
        }
        override fun onNothingSelected(parent: AdapterView<*>?) = Unit
    }
    fun read(): Coord? = runCatching { draft.mapPoint(latitude.text.toString(), longitude.text.toString()) }
        .onFailure { latitude.error = it.message }.getOrNull()
    val dialog = AlertDialog.Builder(this).setTitle(title).setView(ScrollView(this).apply { addView(body) })
        .setNegativeButton("取消", null).setNeutralButton("仅定位地图", null).setPositiveButton(confirm, null).create()
    dialog.setOnShowListener {
        dialog.getButton(-1).setOnClickListener {
            val value = read() ?: return@setOnClickListener
            runCatching { onConfirm(value) }.onSuccess {
                Graph.store.putString("coordinateInputSystem", draft.system.name); dialog.dismiss()
            }.onFailure { latitude.error = it.message }
        }
        dialog.getButton(-3).setOnClickListener {
            val value = read() ?: return@setOnClickListener
            Graph.store.putString("coordinateInputSystem", draft.system.name); onLocate(value); dialog.dismiss()
        }
    }
    dialog.show()
}
