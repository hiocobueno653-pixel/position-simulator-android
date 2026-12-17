package com.tinghai.campusrun.ui

import android.app.*
import android.content.pm.PackageManager
import android.nfc.NfcAdapter
import android.os.*
import android.widget.*
import com.tinghai.campusrun.Graph

class ToolsActivity : Activity() {
    private lateinit var values: TextView
    private val handler = Handler(Looper.getMainLooper())
    private val ticker = object : Runnable { override fun run() {
        if (!Graph.engine.running) Graph.motion.tick(1.0, Graph.engine.cadence, Graph.engine.speed)
        val a = Graph.motion.currentUserAcceleration(); val g = Graph.motion.currentRotationRate()
        values.text = if (Graph.motion.enabled) "加速度（模拟值）\nX  %.3f    Y  %.3f    Z  %.3f\n\n角速度（模拟值）\nX  %.3f    Y  %.3f    Z  %.3f".format(a.x, a.y, a.z, g.x, g.y, g.z) else "传感器预览已关闭，可在设置中开启。"
        handler.postDelayed(this, 1000)
    } }
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState); val body = vbox(20)
        body.addView(tv("传感器预览", 20f).bold()); body.addView(tv("这些是本应用生成的模拟数据，不会修改 Android 系统计步器、加速度计或其他应用的数据。", 14f, Palette.muted))
        body.addView(btn("运动幅度：${Graph.motion.profileTitle()}") { button ->
            val names = com.tinghai.campusrun.core.MotionSimulator.Profile.values().map { it.title }.toTypedArray()
            AlertDialog.Builder(this).setTitle("运动幅度").setSingleChoiceItems(names, Graph.motion.profile) { d, i -> Graph.motion.profile = i; Graph.store.putString("motionProfile", i.toString()); (button as Button).text = "运动幅度：${Graph.motion.profileTitle()}"; d.dismiss() }.setNegativeButton("取消", null).show()
        })
        values = tv("", 15f).apply { setTextIsSelectable(true); setPadding(0, dp(16), 0, dp(20)) }; body.addView(values)
        body.addView(btn("打开 NFC 读写与手机模拟") { startActivity(android.content.Intent(this, NfcActivity::class.java)) })
        subpage("传感器预览", body)
    }
    override fun onResume() { super.onResume(); handler.post(ticker) }
    override fun onPause() { handler.removeCallbacks(ticker); super.onPause() }
}
