package com.positionsimulator.maps

import android.app.Activity
import android.content.Context
import com.amap.api.maps.MapsInitializer
import com.amap.api.services.core.ServiceSettings
import com.amap.apis.utils.core.api.AMapUtilCoreApi
import java.security.MessageDigest

class AmapAccess(private val activity: Activity) {
    private val prefs = activity.getSharedPreferences("amap_access", Context.MODE_PRIVATE)
    val consent get() = prefs.getBoolean("consent", false)
    // 不内置任何高德 Key，仅使用用户在应用内「高德地图设置」中自行填写并保存于本机的 Key。
    val key get() = prefs.getString("key", null)?.takeIf { valid(it) } ?: ""
    private var initialized = false
    fun valid(value: String) = value.matches(Regex("[a-fA-F0-9]{32}"))
    fun config(): Map<String, Any> {
        val current = key
        val hint = if (valid(current)) "${current.take(4)}••••${current.takeLast(4)}" else ""
        return mapOf(
            "consent" to consent,
            "hasKey" to valid(current),
            "keyHint" to hint,
            "package" to activity.packageName,
            "sha1" to sha1(),
        )
    }
    fun setConsent(agreed: Boolean) {
        prefs.edit().putBoolean("consent", agreed).apply()
        if (!agreed && initialized) {
            MapsInitializer.updatePrivacyAgree(activity, false)
            ServiceSettings.updatePrivacyAgree(activity, false)
        }
    }
    fun setKey(value: String) {
        require(value.isEmpty() || valid(value)) { "请输入 32 位高德 Android SDK Key" }
        if (value.isEmpty()) prefs.edit().remove("key").apply() else prefs.edit().putString("key", value).apply()
    }
    fun initialize() {
        check(consent) { "请先阅读并同意高德地图隐私说明" }
        check(valid(key)) { "尚未配置高德 Android SDK Key，请到地图设置中配置" }
        MapsInitializer.updatePrivacyShow(activity, true, true)
        MapsInitializer.updatePrivacyAgree(activity, true)
        AMapUtilCoreApi.setCollectInfoEnable(false)
        MapsInitializer.setApiKey(key)
        MapsInitializer.setProtocol(MapsInitializer.HTTPS)
        ServiceSettings.updatePrivacyShow(activity, true, true)
        ServiceSettings.updatePrivacyAgree(activity, true)
        ServiceSettings.getInstance().apply {
            setApiKey(key); setProtocol(ServiceSettings.HTTPS)
            setConnectionTimeOut(10000); setSoTimeOut(15000)
        }
        initialized = true
    }
    @Suppress("DEPRECATION")
    private fun sha1(): String = runCatching {
        val certificate = if (android.os.Build.VERSION.SDK_INT >= 28) activity.packageManager.getPackageInfo(activity.packageName, android.content.pm.PackageManager.GET_SIGNING_CERTIFICATES).signingInfo!!.apkContentsSigners.first()
            else activity.packageManager.getPackageInfo(activity.packageName, android.content.pm.PackageManager.GET_SIGNATURES).signatures!!.first()
        MessageDigest.getInstance("SHA-1").digest(certificate.toByteArray()).joinToString(":") { "%02X".format(it) }
    }.getOrDefault("无法读取签名")
}
