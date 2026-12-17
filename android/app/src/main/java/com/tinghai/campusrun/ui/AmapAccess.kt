package com.tinghai.campusrun.ui

import android.app.Activity
import android.app.AlertDialog
import android.content.Intent
import android.net.Uri
import android.widget.Toast
import com.amap.api.maps.MapsInitializer
import com.amap.api.services.core.ServiceSettings
import com.amap.apis.utils.core.api.AMapUtilCoreApi
import com.tinghai.campusrun.BuildConfig
import com.tinghai.campusrun.Graph
import com.tinghai.campusrun.core.AmapConfig
import java.security.MessageDigest

/** No vendor API is called until explicit acceptance of the linked policy. */
object AmapAccess {
    val key: String get() = Graph.store.getString("amapAndroidKey")?.takeIf { AmapConfig.validKey(it) } ?: BuildConfig.AMAP_ANDROID_KEY
    val consent: Boolean get() = Graph.store.getString("amapPrivacyAgreed", "false").toBoolean()
    val ready: Boolean get() = consent && AmapConfig.validKey(key)
    fun initialize() {
        check(ready) { "请先配置高德 Key 并同意地图隐私说明" }
        MapsInitializer.updatePrivacyShow(Graph.app, true, true)
        MapsInitializer.updatePrivacyAgree(Graph.app, true)
        AMapUtilCoreApi.setCollectInfoEnable(false)
        MapsInitializer.setApiKey(key)
        MapsInitializer.setProtocol(MapsInitializer.HTTPS)
        ServiceSettings.updatePrivacyShow(Graph.app, true, true)
        ServiceSettings.updatePrivacyAgree(Graph.app, true)
        ServiceSettings.getInstance().setApiKey(key)
        ServiceSettings.getInstance().setProtocol(ServiceSettings.HTTPS)
        ServiceSettings.getInstance().setConnectionTimeOut(10000)
        ServiceSettings.getInstance().setSoTimeOut(15000)
        // Never instantiate the bundled AMap location client; use Android location APIs.
    }
    fun showConsent(activity: Activity, onChanged: () -> Unit) {
        val dialog = AlertDialog.Builder(activity).setTitle("使用高德地图")
            .setMessage("地图、卫星影像和地点搜索由北京高德图强科技有限公司的高德地图 SDK 提供。使用时会向高德传输浏览区域、搜索词、IP 地址，以及 SDK 所需的设备和系统信息。路线与运行记录仍保存在本机。\n\n本应用不启用高德定位 SDK，真实位置读取与模拟位置输出使用 Android 系统接口。请先阅读高德隐私政策，是否同意使用？不同意仍可使用已有路线和坐标模拟功能。")
            .setNegativeButton("暂不使用", null).setNeutralButton("隐私政策", null)
            .setPositiveButton("同意并使用") { _, _ -> Graph.store.putString("amapPrivacyAgreed", "true"); onChanged() }.create()
        dialog.setOnShowListener { dialog.getButton(-3).setOnClickListener { activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(AmapConfig.PRIVACY_URL))) } }
        dialog.show()
    }
    fun signingSha1(activity: Activity): String = runCatching {
        val info = if (android.os.Build.VERSION.SDK_INT >= 28) activity.packageManager.getPackageInfo(activity.packageName, android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES) else {
            @Suppress("DEPRECATION") activity.packageManager.getPackageInfo(activity.packageName, android.content.pm.PackageManager.GET_SIGNATURES)
        }
        val certificates = if (android.os.Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners else {
            @Suppress("DEPRECATION") info.signatures
        }
        MessageDigest.getInstance("SHA-1").digest(certificates!!.first().toByteArray()).joinToString(":") { "%02X".format(it) }
    }.getOrDefault("无法读取，请检查 APK 签名")
    fun showSettings(activity: Activity, onChanged: () -> Unit) {
        lateinit var dialog: AlertDialog
        val body = activity.vbox(20)
        body.addView(activity.tv("高德官方 Android SDK · 标准／卫星地图与地点搜索", 15f).bold())
        body.addView(activity.tv("包名：${activity.packageName}\n本安装包 SHA1：${signingSha1(activity)}", 12f, Palette.muted).apply { setTextIsSelectable(true) })
        val keyInput = activity.field("Android 平台 SDK Key（32 位）", key).apply { inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD }
        body.addView(keyInput)
        body.addView(activity.tv("Key 必须绑定上面的包名和签名。更换 Key 后重新进入地图生效；正式版与调试版签名可能不同。无需自建服务器。", 12f, Palette.muted))
        body.addView(activity.btn("高德 Key 创建指引") { activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(AmapConfig.KEY_GUIDE_URL))) })
        body.addView(activity.btn("查看高德隐私政策") { activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(AmapConfig.PRIVACY_URL))) })
        body.addView(activity.btn(if (consent) "撤回地图隐私同意" else "阅读并同意地图隐私说明") {
            dialog.dismiss()
            if (consent) {
                Graph.store.putString("amapPrivacyAgreed", "false")
                MapsInitializer.updatePrivacyAgree(Graph.app, false); ServiceSettings.updatePrivacyAgree(Graph.app, false)
                onChanged(); Toast.makeText(activity, "已撤回，地图已停止使用", Toast.LENGTH_SHORT).show()
            } else showConsent(activity, onChanged)
        })
        dialog = AlertDialog.Builder(activity).setTitle("高德地图设置").setView(android.widget.ScrollView(activity).apply { addView(body) }).setNegativeButton("取消", null).setNeutralButton("使用内置 Key") { _, _ -> Graph.store.remove("amapAndroidKey"); onChanged() }.setPositiveButton("保存", null).create()
        dialog.setOnShowListener { dialog.getButton(-1).setOnClickListener {
            val value = keyInput.text.toString().trim()
            if (!AmapConfig.validKey(value)) { keyInput.error = "请输入有效的 32 位 Android SDK Key"; return@setOnClickListener }
            Graph.store.putString("amapAndroidKey", value); dialog.dismiss(); onChanged()
        } }
        dialog.show()
    }
}
