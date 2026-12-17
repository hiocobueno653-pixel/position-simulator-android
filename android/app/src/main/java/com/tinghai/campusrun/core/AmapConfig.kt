package com.tinghai.campusrun.core

object AmapConfig {
    const val PRIVACY_URL = "https://lbs.amap.com/pages/privacy/"
    const val KEY_GUIDE_URL = "https://lbs.amap.com/api/android-sdk/guide/create-project/get-key/"
    fun validKey(value: String): Boolean = value.matches(Regex("[0-9a-fA-F]{32}"))
    fun searchError(code: Int): String = when (code) {
        1001, 1008 -> "高德 Key 与包名或签名不匹配，请检查本安装包的 SHA1"
        1002, 1013 -> "高德 Key 无效或已被回收，请检查 Android SDK Key"
        1009 -> "Key 平台不匹配，请使用 Android 平台 SDK Key"
        1004, 1005, 1010 -> "高德搜索调用额度或频率受限，请稍后重试"
        1003 -> "高德搜索服务暂不可用，请稍后重试"
        1012 -> "高德 Key 没有对应搜索服务权限，请检查控制台配置"
        1802, 1804, 1806 -> "高德搜索网络连接失败，请检查网络后重试"
        else -> "高德搜索失败（$code），请检查网络和 Key 的服务权限"
    }
}
