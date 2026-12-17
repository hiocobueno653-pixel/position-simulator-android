package com.tinghai.campusrun.core

import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * 经纬度与坐标转换 / 距离计算。
 *
 * 对应 iOS libSystemSettings.dylib 中匿名工具类（class methods）：
 * isInChina / wgsToGCJ / gcjToWGS / gcjToBD / bdToGCJ / wgsToBD /
 * mapToSystem / mapFromSystem / distanceFrom:to:
 *
 * mapToSystem: 地图坐标（GCJ-02，高德/苹果地图） -> 系统坐标（WGS-84，CLLocationManager 输出）
 * mapFromSystem: 系统坐标（WGS-84） -> 地图坐标（GCJ-02）
 */
data class Coord(val lat: Double, val lng: Double) {
    companion object {
        val ZERO = Coord(0.0, 0.0)
    }
}

data class SimLocation(
    val lat: Double,
    val lng: Double,
    val altitude: Double,
    val horizontalAccuracy: Double,
    val verticalAccuracy: Double,
    val course: Double,
    val speed: Double,
    val timestampMillis: Long
)

object Geo {
    private const val EARTH_RADIUS_M = 6_371_000.0
    private const val PI = Math.PI
    private const val A = 6378245.0
    private const val EE = 0.00669342162296594323

    fun distance(a: Coord, b: Coord): Double {
        val dLat = Math.toRadians(b.lat - a.lat)
        val dLng = Math.toRadians(b.lng - a.lng)
        val lat1 = Math.toRadians(a.lat)
        val lat2 = Math.toRadians(b.lat)
        val h = sin(dLat / 2) * sin(dLat / 2) +
            cos(lat1) * cos(lat2) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * EARTH_RADIUS_M * asin(sqrt(h).coerceIn(0.0, 1.0))
    }

    fun bearing(a: Coord, b: Coord): Double {
        val lat1 = Math.toRadians(a.lat)
        val lat2 = Math.toRadians(b.lat)
        val dLng = Math.toRadians(b.lng - a.lng)
        val y = sin(dLng) * cos(lat2)
        val x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLng)
        return (Math.toDegrees(atan2(y, x)) + 360.0) % 360.0
    }

    fun isInChina(c: Coord): Boolean =
        c.lng in 73.66..135.05 && c.lat in 3.86..53.55

    private fun transformLat(x: Double, y: Double): Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y +
            0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * PI) + 20.0 * sin(2.0 * x * PI)) * 2.0 / 3.0
        ret += (20.0 * sin(y * PI) + 40.0 * sin(y / 3.0 * PI)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * PI) + 320.0 * sin(y * PI / 30.0)) * 2.0 / 3.0
        return ret
    }

    private fun transformLng(x: Double, y: Double): Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * PI) + 20.0 * sin(2.0 * x * PI)) * 2.0 / 3.0
        ret += (20.0 * sin(x * PI) + 40.0 * sin(x / 3.0 * PI)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * PI) + 300.0 * sin(x / 30.0 * PI)) * 2.0 / 3.0
        return ret
    }

    private fun delta(c: Coord): Coord {
        val dLat = transformLat(c.lng - 105.0, c.lat - 35.0)
        val dLng = transformLng(c.lng - 105.0, c.lat - 35.0)
        val radLat = c.lat / 180.0 * PI
        var magic = sin(radLat)
        magic = 1 - EE * magic * magic
        val sqrtMagic = sqrt(magic)
        val mLat = (dLat * 180.0) / ((A * (1 - EE)) / (magic * sqrtMagic) * PI)
        val mLng = (dLng * 180.0) / (A / sqrtMagic * cos(radLat) * PI)
        return Coord(mLat, mLng)
    }

    fun wgsToGCJ(c: Coord): Coord {
        if (!isInChina(c)) return c
        val d = delta(c)
        return Coord(c.lat + d.lat, c.lng + d.lng)
    }

    fun gcjToWGS(c: Coord): Coord {
        if (!isInChina(c)) return c
        // 反解：正向迭代逼近（与常见高德反解同解）。
        var w = c
        repeat(3) {
            val g = wgsToGCJ(w)
            w = Coord(w.lat + (c.lat - g.lat), w.lng + (c.lng - g.lng))
        }
        return w
    }

    fun gcjToBD(c: Coord): Coord {
        val z = sqrt(c.lng * c.lng + c.lat * c.lat) + 0.00002 * sin(c.lat * PI * 3000.0 / 180.0)
        val theta = atan2(c.lat, c.lng) + 0.000003 * cos(c.lng * PI * 3000.0 / 180.0)
        return Coord(z * sin(theta) + 0.006, z * cos(theta) + 0.0065)
    }

    fun bdToGCJ(c: Coord): Coord {
        val x = c.lng - 0.0065
        val y = c.lat - 0.006
        val z = sqrt(x * x + y * y) - 0.00002 * sin(y * PI * 3000.0 / 180.0)
        val theta = atan2(y, x) - 0.000003 * cos(x * PI * 3000.0 / 180.0)
        return Coord(z * sin(theta), z * cos(theta))
    }

    fun wgsToBD(c: Coord): Coord = gcjToBD(wgsToGCJ(c))

    /** 地图坐标（GCJ-02）→ 系统坐标（WGS-84） */
    fun mapToSystem(c: Coord): Coord = gcjToWGS(c)

    /** 系统坐标（WGS-84）→ 地图坐标（GCJ-02） */
    fun mapFromSystem(c: Coord): Coord = wgsToGCJ(c)

    /** 在 center 的北/东方向偏移 meters 米后的坐标（局部平面近似）。 */
    fun offset(center: Coord, northMeters: Double, eastMeters: Double): Coord {
        val dLat = northMeters / 111_320.0
        val dLng = eastMeters / (111_320.0 * cos(Math.toRadians(center.lat)).coerceAtLeast(1e-6))
        return Coord(center.lat + dLat, center.lng + dLng)
    }
}
