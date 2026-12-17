package com.tinghai.campusrun.core

/**
 * 路线几何缓存。对应 iOS 的 route geometry 对象
 * (initWithCoordinates:distances:openLength:closedLength:) 的只读快照。
 */
class RouteGeometry(
    val points: List<Coord>,
    val distances: List<Double>,
    val openLength: Double,
    val closedLength: Double,
    val closed: Boolean = true
) {
    val count: Int get() = points.size
    val length: Double get() = if (closed) closedLength else openLength

    /** distance 可以是任意实数；闭环绕回。返回按距离插值后的坐标。 */
    fun coordinateAt(distance: Double): Coord {
        if (points.isEmpty()) return Coord.ZERO
        if (points.size == 1 || closedLength <= 0.0) return points[0]
        if (!closed && distance >= openLength) return points.last()
        if (!closed && distance <= 0.0) return points.first()
        var d = distance % closedLength
        if (d < 0) d += closedLength
        var acc = 0.0
        for (i in points.indices) {
            val seg = distances[i]
            if (d <= acc + seg || i == points.lastIndex) {
                val t = if (seg <= 0.0) 0.0 else ((d - acc) / seg).coerceIn(0.0, 1.0)
                val a = points[i]
                val b = points[(i + 1) % points.size]
                val longitudeDelta = ((b.lng - a.lng + 540.0) % 360.0) - 180.0
                val longitude = ((a.lng + longitudeDelta * t + 540.0) % 360.0) - 180.0
                return Coord(a.lat + (b.lat - a.lat) * t, longitude)
            }
            acc += seg
        }
        return points[0]
    }

    fun headingAt(distance: Double): Double {
        if (points.size < 2) return 0.0
        if (closedLength <= 0.0) return 0.0
        if (!closed && distance >= openLength) return Geo.bearing(points[points.lastIndex - 1], points.last())
        if (!closed && distance <= 0.0) return Geo.bearing(points[0], points[1])
        var d = distance % closedLength
        if (d < 0) d += closedLength
        var acc = 0.0
        for (i in points.indices) {
            acc += distances[i]
            if (d <= acc) return Geo.bearing(points[i], points[(i + 1) % points.size])
        }
        return Geo.bearing(points[points.lastIndex], points[0])
    }

    /** 由航向在 ±4m 跨度的变化量估算曲率（1/m）。 */
    fun curvatureAt(distance: Double): Double {
        if (closedLength <= 0.0) return 0.0
        val h1 = headingAt(distance - 4.0)
        val h2 = headingAt(distance + 4.0)
        var dh = h2 - h1
        while (dh > 180.0) dh -= 360.0
        while (dh < -180.0) dh += 360.0
        return Math.toRadians(dh) / 8.0
    }

    companion object {
        fun build(points: List<Coord>, closed: Boolean = true): RouteGeometry {
            if (points.isEmpty()) return RouteGeometry(emptyList(), emptyList(), 0.0, 0.0)
            val dist = ArrayList<Double>(points.size)
            var open = 0.0
            for (i in points.indices) {
                val d = if (i == points.lastIndex && !closed) 0.0 else Geo.distance(points[i], points[(i + 1) % points.size])
                dist.add(d)
                if (i < points.size - 1) open += d
            }
            return RouteGeometry(points.toList(), dist, open, dist.sum(), closed)
        }
    }
}
