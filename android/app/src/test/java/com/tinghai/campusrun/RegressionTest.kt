package com.tinghai.campusrun

import com.tinghai.campusrun.core.*
import org.junit.Assert.*
import org.junit.Test

class RegressionTest {
    @Test fun distanceIsMetersRatherThanSteps() {
        var now = 1000L; val e = CampusRunEngine { now }
        e.checkpointEnabled = false; e.loopCount = 0; e.speed = 2.0; e.cadence = 240.0
        e.buildDefaultRouteAround(Coord(31.23, 121.47)); e.start(now)
        repeat(30) { now += 1000; e.tick(now) }
        assertEquals(60.0, e.totalDistance, 2.0)
        assertEquals(e.totalDistance, e.traveled, .0001)
        assertTrue(e.totalStepsIntValue() > e.totalDistance)
    }
    @Test fun completedRunHasExactDistanceIncludingFinalTick() {
        var now = 1000L; val e = CampusRunEngine { now }; e.checkpointEnabled = false
        e.loopCount = 2; e.buildDefaultRouteAround(Coord(31.23, 121.47)); val target = e.routeLength * 2; e.start(now)
        repeat(1000) { now += 1000; e.tick(now) }
        assertFalse(e.running); assertEquals(2, e.laps); assertEquals(target, e.totalDistance, .0001)
    }
    @Test fun unlimitedModeWrapsAcrossMultipleLaps() {
        var now = 1000L; val e = CampusRunEngine { now }; e.checkpointEnabled = false
        e.loopCount = 0; e.speed = 20.0; e.buildDefaultRouteAround(Coord(0.0, 0.0), 6.0); e.start(now)
        now += 10000; e.tick(now)
        assertTrue(e.running); assertTrue(e.laps >= 4); assertTrue(e.traveled >= 0 && e.traveled < e.routeLength)
    }
    @Test fun manualPauseFreezesDistanceStepsAndLocation() {
        var now = 1000L; val e = CampusRunEngine { now }; e.checkpointEnabled = false
        e.buildDefaultRouteAround(Coord(31.23, 121.47)); e.start(now); now += 1000; e.tick(now)
        e.togglePause(now); val d = e.totalDistance; val steps = e.totalStepsIntValue(); val c = e.makeLocation()
        repeat(20) { now += 1000; e.tick(now) }
        assertEquals(d, e.totalDistance, 0.0); assertEquals(steps, e.totalStepsIntValue()); assertEquals(0.0, e.makeLocation().speed, 0.0)
        assertEquals(c.lat, e.makeLocation().lat, 0.0); e.togglePause(now); now += 1000; e.tick(now)
        assertTrue(e.totalDistance > d); assertTrue(e.totalDistance - d < 4)
    }
    @Test fun checkpointsAreVisitedOnlyOncePerLap() {
        var now = 1000L; val e = CampusRunEngine { now }; e.buildDefaultRouteAround(Coord(31.23, 121.47)); e.start(now)
        repeat(400) { now += 1000; e.tick(now) }
        assertFalse(e.running); assertEquals(4, e.pauseCount); assertEquals(e.routeLength, e.totalDistance, .0001)
    }
    @Test fun cadenceDoesNotRampToMaximumOverTime() {
        var now = 1000L; val e = CampusRunEngine { now }; e.checkpointEnabled = false; e.loopCount = 0; e.cadence = 170.0
        e.buildDefaultRouteAround(Coord(31.23, 121.47)); e.start(now)
        repeat(120) { now += 1000; e.tick(now) }
        assertTrue(e.effectiveCadence() in 160.0..180.0)
    }
    @Test fun fixedPointOutputsStableWgsCoordinatesWithoutSteps() {
        var now = 1000L; val e = CampusRunEngine { now }; e.fixedMode = true; val point = Coord(31.23, 121.47)
        e.addPoint(point); assertTrue(e.start(now)); val initial = e.makeLocation()
        repeat(50) { now += 1000; e.tick(now) }
        assertEquals(initial.lat, e.makeLocation().lat, 0.0); assertEquals(initial.lng, e.makeLocation().lng, 0.0)
        assertEquals(0.0, e.totalDistance, 0.0); assertEquals(0L, e.totalStepsIntValue()); assertTrue(e.running)
        assertEquals(0.0, e.makeLocation().speed, 0.0)
    }
    @Test fun duplicateTickDoesNotInventDistance() {
        val e = CampusRunEngine { 1000 }; e.start(1000); e.tick(1000); assertEquals(0.0, e.totalDistance, 0.0)
    }
    @Test fun nonFiniteSettingsFallBackToValidDefaults() {
        val e = CampusRunEngine(); e.speed = Double.NaN; e.cadence = Double.POSITIVE_INFINITY
        assertTrue(e.speed.isFinite()); assertTrue(e.cadence.isFinite())
    }
    @Test(expected = IllegalArgumentException::class) fun invalidCoordinatesAreRejected() { CampusRunEngine().addPoint(Coord(Double.NaN, 0.0)) }
    @Test fun gpxRoundTripPreservesCoordinatesAndEscapesNames() {
        val points = listOf(Geo.wgsToGCJ(Coord(31.2, 121.4)), Geo.wgsToGCJ(Coord(31.201, 121.402)))
        val xml = GpxFiles.write("路线 <A> & B", points); val result = GpxFiles.read(xml)
        assertEquals("路线 <A> & B", result.first); assertEquals(points.size, result.second.size)
        assertTrue(Geo.distance(points[0], result.second[0]) < 1)
    }
    @Test(expected = IllegalArgumentException::class) fun gpxRejectsExternalEntities() { GpxFiles.read("<!DOCTYPE gpx [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><gpx/>") }
    @Test(expected = IllegalArgumentException::class) fun gpxRejectsInvalidCoordinateRange() { GpxFiles.read("<gpx><trk><trkseg><trkpt lat='99' lon='0'/><trkpt lat='1' lon='0'/></trkseg></trk></gpx>") }
    @Test fun longUtf8NdefUsesFourBytePayloadLength() {
        val text = "位置".repeat(100); val bytes = NfcSimulator().ndefBytesForText(text)
        assertEquals(0xC1.toByte(), bytes[0]); val length = (2..5).fold(0) { a, i -> (a shl 8) or (bytes[i].toInt() and 255) }
        assertEquals(text.toByteArray().size + 3, length); assertEquals(length + 7, bytes.size)
    }
}
