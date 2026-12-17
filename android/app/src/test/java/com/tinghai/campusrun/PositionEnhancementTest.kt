package com.tinghai.campusrun

import com.tinghai.campusrun.core.*
import org.junit.Assert.*
import org.junit.Test
import java.io.IOException

class PositionEnhancementTest {
    @Test fun oneWayRouteStopsAtLastPointWithoutTeleportingToStart() {
        var now = 1000L; val e = CampusRunEngine { now }; e.closedRoute = false; e.checkpointEnabled = false; e.loopCount = 0
        val points = listOf(Coord(31.0, 121.0), Coord(31.001, 121.0)); e.replaceRoute(points); val length = e.routeLength
        e.start(now); repeat(200) { now += 1000; e.tick(now) }
        assertFalse(e.running); assertEquals("已到达路线终点", e.lastStopReason); assertEquals(points.last(), e.currentCoordinate())
        assertEquals(length, e.totalDistance, .00001); assertEquals(1, e.laps)
    }
    @Test fun openGeometryClampsBothEndsAndHandlesHeading() {
        val p = listOf(Coord(0.0, 0.0), Coord(0.0, .001)); val geometry = RouteGeometry.build(p, false)
        assertEquals(p.first(), geometry.coordinateAt(-50.0)); assertEquals(p.last(), geometry.coordinateAt(500.0))
        assertEquals(90.0, geometry.headingAt(500.0), .01)
    }
    @Test fun crossingDatelineInterpolatesNearDateline() {
        val g = RouteGeometry.build(listOf(Coord(0.0, 179.9), Coord(0.0, -179.9)), false)
        assertTrue(kotlin.math.abs(g.coordinateAt(g.length / 2).lng) > 179.99)
    }
    @Test fun batchReplacingPointsResetsSessionAndRejectsBadCoordinatesAtomically() {
        val e = CampusRunEngine(); val valid = listOf(Coord(31.0, 121.0), Coord(31.001, 121.0)); e.replaceRoute(valid)
        runCatching { e.replaceRoute(listOf(Coord(Double.NaN, 0.0))) }; assertEquals(valid, e.snapshotRoute()); assertEquals(0, e.elapsedMillis)
    }
    @Test(expected = IllegalStateException::class) fun liveRouteCannotBeReplaced() { val e = CampusRunEngine(); e.start(); e.replaceRoute(listOf(Coord(0.0, 0.0))) }
    @Test fun zeroJitterGivesExactRouteAndConfiguredAltitudeAccuracy() {
        val e = CampusRunEngine(); e.replaceRoute(listOf(Coord(31.0, 121.0), Coord(31.001, 121.0))); e.altitudeMeters = -20.0; e.accuracyMeters = 3.0
        e.start(); val loc = e.makeLocation(); val w = Geo.gcjToWGS(e.currentCoordinate())
        assertEquals(w.lat, loc.lat, 1e-10); assertEquals(w.lng, loc.lng, 1e-10); assertEquals(-20.0, loc.altitude, 0.0); assertEquals(3.0, loc.horizontalAccuracy, 0.0)
    }
    @Test fun enabledJitterStaysWithinChosenRadius() {
        var now = 1000L; val e = CampusRunEngine { now }; e.jitterMeters = 2.0; e.loopCount = 0; e.start(now)
        repeat(100) { now += 1000; e.tick(now); assertTrue(Geo.distance(e.currentCoordinate(), e.jitteredMapCoordinate()) <= 2.1) }
    }
    @Test fun mapTemplatesUseCorrectEsriCoordinateOrder() {
        assertTrue(MapLayer.SATELLITE.tileUrl(3, 4, 2).endsWith("/3/2/4")); assertTrue(MapLayer.ROAD.tileUrl(3, 4, 2).endsWith("/3/4/2.png"))
        assertEquals(MapLayer.ROAD, MapLayer.from("old-invalid-layer"))
    }
    private class Storage(override val capacity: Int, override val writable: Boolean = true, val corrupt: Boolean = false) : NdefStorage {
        var writes = 0; var value: ByteArray? = null
        override fun write(bytes: ByteArray) { writes++; value = bytes }
        override fun read(): ByteArray? = if (corrupt) byteArrayOf() else value
    }
    @Test fun writingExactCapacitySucceedsAndReadsBack() { val message = NdefCodec.text("测试"); val s = Storage(message.size); NdefWriter.writeAndVerify(s, message); assertEquals(1, s.writes); assertArrayEquals(message, s.value) }
    @Test fun readonlyOrUndersizedTagsAreNeverWritten() {
        val message = NdefCodec.text("测试")
        for (s in listOf(Storage(message.size, false), Storage(message.size - 1))) { assertTrue(runCatching { NdefWriter.writeAndVerify(s, message) }.isFailure); assertEquals(0, s.writes) }
    }
    @Test(expected = IOException::class) fun writeVerificationMismatchIsReported() { NdefWriter.writeAndVerify(Storage(200, corrupt = true), NdefCodec.text("测试")) }
}
