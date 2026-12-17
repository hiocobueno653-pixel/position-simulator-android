package com.tinghai.campusrun.core

enum class MapLayer(val title: String, val template: String, val attribution: String, val copyrightUrl: String) {
    ROAD("标准", "https://tile.openstreetmap.org/{z}/{x}/{y}.png", "© OpenStreetMap contributors", "https://www.openstreetmap.org/copyright"),
    SATELLITE("卫星", "https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}", "影像 © Esri · Vantor · Earthstar", "https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer");

    fun tileUrl(z: Int, x: Int, y: Int): String {
        require(z in 0..23 && x in 0 until (1 shl z) && y in 0 until (1 shl z))
        return template.replace("{z}", z.toString()).replace("{x}", x.toString()).replace("{y}", y.toString())
    }
    companion object { fun from(value: String?) = entries.firstOrNull { it.name == value } ?: ROAD }
}
