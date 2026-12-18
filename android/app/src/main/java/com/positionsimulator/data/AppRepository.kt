package com.positionsimulator.data

import android.content.Context
import com.positionsimulator.core.*
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

data class SavedRoute(val id: String, val name: String, val points: List<Coord>, val updatedAt: Long) {
    val length: Double get() = RouteGeometry.build(points).closedLength
}

data class RunRecord(val id: Long, val endedAt: Long, val routeName: String, val distance: Double,
    val steps: Long, val laps: Int, val duration: Long, val reason: String)

class AppRepository(context: Context) {
    private val prefs = context.getSharedPreferences("position_app", Context.MODE_PRIVATE)
    var selectedId: String
        get() = prefs.getString("selected", "") ?: ""
        set(value) { prefs.edit().putString("selected", value).apply() }

    fun routes(): List<SavedRoute> = runCatching {
        val a = JSONArray(prefs.getString("routes", "[]"))
        (0 until a.length()).map { i ->
            val o = a.getJSONObject(i); val p = o.getJSONArray("points")
            SavedRoute(o.getString("id"), o.getString("name"), (0 until p.length()).map { j ->
                Coord(p.getJSONObject(j).getDouble("lat"), p.getJSONObject(j).getDouble("lng"))
            }, o.optLong("updatedAt"))
        }
    }.getOrDefault(emptyList())

    fun saveRoute(name: String, points: List<Coord>, id: String = UUID.randomUUID().toString()): SavedRoute {
        require(points.size in 1..2000 && points.all { it.lat.isFinite() && it.lng.isFinite() && it.lat in -85.0..85.0 && it.lng in -180.0..180.0 }) { "路线坐标无效或点位过多" }
        require(points.size == 1 || RouteGeometry.build(points).closedLength >= CampusRunConstants.MIN_ROUTE_LENGTH) { "路线至少需要 30 米" }
        val route = SavedRoute(id, name.trim().take(48).ifBlank { "未命名路线" }, points, System.currentTimeMillis())
        val routes = routes().filterNot { it.id == id }.toMutableList().apply { add(0, route) }
        writeRoutes(routes)
        return route
    }

    private fun writeRoutes(routes: List<SavedRoute>) {
        val a = JSONArray()
        routes.forEach { r ->
            val p = JSONArray(); r.points.forEach { p.put(JSONObject().put("lat", it.lat).put("lng", it.lng)) }
            a.put(JSONObject().put("id", r.id).put("name", r.name).put("updatedAt", r.updatedAt).put("points", p))
        }
        prefs.edit().putString("routes", a.toString()).apply()
    }

    fun deleteRoute(id: String) { writeRoutes(routes().filterNot { it.id == id }); if (selectedId == id) selectedId = "" }

    fun select(route: SavedRoute, engine: CampusRunEngine, store: ConfigStore) {
        check(!engine.running) { "请先停止模拟再切换路线" }
        engine.replaceRoute(route.points)
        engine.fixedMode = route.points.size == 1
        selectedId = route.id; store.saveRoute(engine); store.saveConfig(engine)
    }

    fun currentName(): String = routes().firstOrNull { it.id == selectedId }?.name ?: "当前路线"

    fun records(): List<RunRecord> = runCatching {
        val a = JSONArray(prefs.getString("records", "[]"))
        (0 until a.length()).map { i -> val o = a.getJSONObject(i)
            RunRecord(o.getLong("id"), o.optLong("end"), o.optString("route"), o.optDouble("distance"),
                o.optLong("steps"), o.optInt("laps"), o.optLong("duration"), o.optString("reason")) }
    }.getOrDefault(emptyList())

    fun record(engine: CampusRunEngine, reason: String, now: Long = System.currentTimeMillis()) {
        if (engine.startDate <= 0) return
        val r = RunRecord(engine.startDate, now, currentName(), engine.totalDistance, engine.totalStepsIntValue(),
            engine.laps, engine.elapsedMillis / 1000, reason)
        val list = listOf(r) + records().filterNot { it.id == r.id }
        val a = JSONArray()
        list.take(200).forEach { a.put(JSONObject().put("id", it.id).put("end", it.endedAt).put("route", it.routeName)
            .put("distance", it.distance).put("steps", it.steps).put("laps", it.laps).put("duration", it.duration).put("reason", it.reason)) }
        // Commit the periodic checkpoint so a killed service still leaves a record.
        prefs.edit().putString("records", a.toString()).commit()
    }

    fun clearRecords() { prefs.edit().remove("records").apply() }
}
