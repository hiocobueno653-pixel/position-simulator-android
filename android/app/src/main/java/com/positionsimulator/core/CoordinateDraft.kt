package com.positionsimulator.core

import java.util.Locale

/** Preserve a precise canonical point when switching display systems repeatedly. */
class CoordinateDraft(initialMapPoint: Coord, initialSystem: CoordinateSystem) {
    private var anchor = initialMapPoint.also { CoordinateSystem.requireValid(it) }
    var system = initialSystem
        private set
    var latitudeText = ""
        private set
    var longitudeText = ""
        private set
    init { display(system.fromMap(anchor)) }

    fun mapPoint(latitude: String, longitude: String): Coord {
        val entered = CoordinateSystem.parse(latitude, longitude)
        val shown = CoordinateSystem.parse(latitudeText, longitudeText)
        return if (entered == shown) anchor else system.toMap(entered)
    }
    fun switchSystem(next: CoordinateSystem, latitude: String, longitude: String) {
        val nextAnchor = mapPoint(latitude, longitude)
        val value = next.fromMap(nextAnchor)
        anchor = nextAnchor; system = next; display(value)
    }
    private fun display(value: Coord) {
        latitudeText = "%.7f".format(Locale.US, value.lat)
        longitudeText = "%.7f".format(Locale.US, value.lng)
    }
}
