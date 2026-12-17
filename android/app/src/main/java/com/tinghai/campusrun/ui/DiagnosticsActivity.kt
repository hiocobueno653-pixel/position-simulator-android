package com.tinghai.campusrun.ui

import android.app.Activity
import android.Manifest
import android.content.pm.PackageManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Color
import android.os.Bundle
import android.os.Build
import android.provider.Settings
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import com.tinghai.campusrun.Graph

/** 加固诊断（自查用）：对应 iOS 的 guard 诊断面板。 */
class DiagnosticsActivity : Activity() {
    private lateinit var body: TextView
    private lateinit var logView: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Graph.init(application)
        val box = vbox(20)
        body = tv("", 15f).apply { setTextIsSelectable(true) }; box.addView(body)
        box.addView(btn("重新检查") { run() })
        box.addView(btn("复制故障记录") {
            val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
            cm.setPrimaryClip(ClipData.newPlainText("diag", body.text.toString() + "\n" + Graph.log.text())); toast("已复制")
        })
        box.addView(btn("清空故障记录") { Graph.log.clear(); logView.text = Graph.log.text(); toast("已清空") })
        logView = tv(Graph.log.text(), 12f, Palette.muted).apply { setTextIsSelectable(true) }; box.addView(logView)
        subpage("运行诊断", box); run()
    }

    private fun run() {
        body.text = "Android ${Build.VERSION.RELEASE} / API ${Build.VERSION.SDK_INT}\n设备：${Build.MANUFACTURER} ${Build.MODEL}\n\n精确定位权限：${checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED}\n模拟位置应用：${Graph.mockLocation.isMockLocationApp()}\n悬浮窗权限：${Settings.canDrawOverlays(this)}\n服务运行：${com.tinghai.campusrun.service.FloatingPanelService.alive}\n引擎运行：${Graph.engine.running}\n位置输出：${Graph.mockLocation.active}\n已安装通道：${Graph.mockLocation.activeProviders.joinToString(", ").ifEmpty { "无" }}\n最近投递：${Graph.mockLocation.lastDelivered} 通道 · ${Graph.mockLocation.lastPushedAt}\n系统回读：${Graph.mockLocation.lastReadback.ifEmpty { "无回读" }}\n通道警告：${Graph.mockLocation.lastWarning ?: "无"}\n最近错误：${Graph.mockLocation.lastError ?: com.tinghai.campusrun.service.FloatingPanelService.error ?: "无"}\n\nNFC：${if (packageManager.hasSystemFeature(PackageManager.FEATURE_NFC)) "有" else "无"} · HCE：${packageManager.hasSystemFeature(PackageManager.FEATURE_NFC_HOST_CARD_EMULATION)}\n\n路线：${Graph.repository.routes().size} 条\n记录：${Graph.repository.records().size} 条\n"
        logView.text = Graph.log.text()
    }
    private fun toast(s: String) = Toast.makeText(this, s, Toast.LENGTH_SHORT).show()
}
