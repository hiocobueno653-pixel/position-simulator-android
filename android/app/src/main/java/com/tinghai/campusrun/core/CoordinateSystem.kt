package com.tinghai.campusrun.core

/** Route storage and AMap use GCJ-02; system locations and GPX use WGS-84. */
enum class CoordinateSystem(val title: String) {
    WGS84("WGS-84 · GPS／GPX"), GCJ02("GCJ-02 · 高德"), BD09("BD-09 · 百度坐标");

    fun toMap(value: Coord): Coord {
        requireValid(value)
        return when (this) {
            WGS84 -> Geo.wgsToGCJ(value)
            GCJ02 -> value
            BD09 -> Geo.bdToGCJ(value)
        }.also { requireValid(it) }
    }
    fun fromMap(value: Coord): Coord {
        requireValid(value)
        return when (this) {
            WGS84 -> Geo.gcjToWGS(value)
            GCJ02 -> value
            BD09 -> Geo.gcjToBD(value)
        }.also { requireValid(it) }
    }
    fun convert(value: Coord, destination: CoordinateSystem): Coord {
        requireValid(value)
        return if (this == destination) value else destination.fromMap(toMap(value))
    }
    companion object {
        fun from(value: String?): CoordinateSystem = entries.firstOrNull { it.name == value } ?: WGS84
        fun requireValid(value: Coord) {
            require(value.lat.isFinite() && value.lat in -85.0..85.0 && value.lng.isFinite() && value.lng in -180.0..180.0) { "纬度须在 -85～85，经度须在 -180～180" }
        }
        fun parse(latitude: String, longitude: String): Coord {
            val lat = latitude.trim().toDoubleOrNull() ?: error("请输入有效纬度")
            val lng = longitude.trim().toDoubleOrNull() ?: error("请输入有效经度")
            return Coord(lat, lng).also { requireValid(it) }
        }
        private val number = "[+-]?(?:\\d+(?:\\.\\d*)?|\\.\\d+)"
        private val pair = Regex("^\\s*($number)\\s*(?:[,，;；]|\\s+)\\s*($number)\\s*$")
        /** Parse only an entire coordinate pair; do not discard words from an address. */
        fun parsePair(value: String): Coord? {
            val match = pair.matchEntire(value) ?: return null
            return parse(match.groupValues[1], match.groupValues[2])
        }
    }
}
