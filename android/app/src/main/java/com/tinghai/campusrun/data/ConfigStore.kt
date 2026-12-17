package com.tinghai.campusrun.data

import android.content.Context
import com.tinghai.campusrun.core.CampusRunConstants
import com.tinghai.campusrun.core.CampusRunEngine
import com.tinghai.campusrun.core.EngineConfig
import org.json.JSONObject

/**
 * NSUserDefaults 对应物。所有键名沿用 iOS 版的原始 NSUserDefaults key，
 * 便于与 iOS 侧的配置相互迁移 / 对照。
 */
class ConfigStore(private val ctx: Context) {
    private val prefs = ctx.getSharedPreferences("tinghai_campusrun", Context.MODE_PRIVATE)

    fun loadConfig(): EngineConfig {
        val raw = prefs.getString(CampusRunConstants.CONFIG_KEY, null) ?: return EngineConfig()
        return try {
            val o = JSONObject(raw)
            EngineConfig(
                speed = o.optDouble("speed", 2.49),
                cadence = o.optDouble("cadence", 170.0),
                loopCount = o.optInt("loop", o.optInt("loopCount", 1)),
                hideNfc = o.optBoolean("nfc", false),
                fusionEnabled = o.optBoolean("fusion", true),
                checkpointEnabled = o.optBoolean("checkpoint", true),
                fixedMode = o.optBoolean("fixedMode", false),
                closedRoute = o.optBoolean("closedRoute", true),
                jitterMeters = o.optDouble("jitterMeters", 0.0),
                altitudeMeters = o.optDouble("altitudeMeters", 8.0),
                accuracyMeters = o.optDouble("accuracyMeters", 5.0)
            )
        } catch (e: Exception) { EngineConfig() }
    }

    fun saveConfig(engine: CampusRunEngine) {
        val o = JSONObject()
            .put("speed", engine.speed)
            .put("cadence", engine.cadence)
            .put("loop", engine.loopCount)
            .put("nfc", engine.hideNfc)
            .put("fusion", engine.fusionEnabled)
            .put("checkpoint", engine.checkpointEnabled)
            .put("fixedMode", engine.fixedMode)
            .put("closedRoute", engine.closedRoute).put("jitterMeters", engine.jitterMeters)
            .put("altitudeMeters", engine.altitudeMeters).put("accuracyMeters", engine.accuracyMeters)
        prefs.edit().putString(CampusRunConstants.CONFIG_KEY, o.toString()).apply()
    }

    fun saveRoute(engine: CampusRunEngine) {
        val arr = org.json.JSONArray()
        for (c in engine.snapshotRoute()) arr.put(JSONObject().put("lat", c.lat).put("lng", c.lng))
        prefs.edit().putString("THCampusRun.route.v1", arr.toString()).apply()
    }

    fun loadRoute(): List<com.tinghai.campusrun.core.Coord> {
        val raw = prefs.getString("THCampusRun.route.v1", null) ?: return emptyList()
        return try {
            val arr = org.json.JSONArray(raw); val out = ArrayList<com.tinghai.campusrun.core.Coord>()
            for (i in 0 until arr.length()) { val o = arr.getJSONObject(i); out.add(com.tinghai.campusrun.core.Coord(o.getDouble("lat"), o.getDouble("lng"))) }
            out.filter { it.lat.isFinite() && it.lng.isFinite() && it.lat in -85.0..85.0 && it.lng in -180.0..180.0 }.take(2000)
        } catch (e: Exception) { emptyList() }
    }

    fun getString(key: String, def: String? = null): String? = prefs.getString(key, def)
    fun putString(key: String, v: String) = prefs.edit().putString(key, v).apply()
    fun remove(key: String) = prefs.edit().remove(key).apply()
}
