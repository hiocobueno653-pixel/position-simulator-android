package com.tinghai.campusrun.core

/** Names remain stable across the migration to AMap SDK. */
enum class MapLayer(val title: String) {
    ROAD("标准"), SATELLITE("卫星");
    companion object { fun from(value: String?) = entries.firstOrNull { it.name == value } ?: ROAD }
}
