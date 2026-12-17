package com.tinghai.campusrun

import com.tinghai.campusrun.core.CampusRunEngine
import com.tinghai.campusrun.core.Coord
import com.tinghai.campusrun.core.Geo
import com.tinghai.campusrun.core.NfcSimulator
import com.tinghai.campusrun.core.RouteGeometry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class EngineTest {
    @Test fun geoDistanceOneDegreeLatitude() {
        val d = Geo.distance(Coord(0.0, 0.0), Coord(1.0, 0.0))
        assertEquals(111_195.0, d, 500.0)
    }

    @Test fun geoConversionsRoundTrip() {
        val w = Coord(31.230416, 121.473701)
        val g = Geo.wgsToGCJ(w)
        assertTrue(Geo.distance(w, g) > 100.0) // 上海在偏移区
        val back = Geo.gcjToWGS(g)
        assertTrue(Geo.distance(w, back) < 1.0)
    }

    @Test fun routeGeometrySquare() {
        val pts = listOf(Coord(0.0, 0.0), Coord(0.0, 0.001), Coord(0.001, 0.001), Coord(0.001, 0.0))
        val g = RouteGeometry.build(pts)
        assertTrue(g.closedLength > 300.0)
        assertEquals(pts[0].lat, g.coordinateAt(0.0).lat, 1e-8)
        assertNotNull(g.coordinateAt(g.closedLength * 0.25))
    }

    @Test fun engineDefaultsAndRing() {
        val e = CampusRunEngine()
        assertEquals(2.49, e.speed, 1e-9)
        assertEquals(170.0, e.cadence, 1e-9)
        assertEquals(1, e.loopCount)
        assertTrue(e.fusionEnabled)
        assertTrue(e.checkpointEnabled)
        assertFalse(e.hideNfc)
        e.buildDefaultRouteAround(Coord(31.230416, 121.473701), 40.0)
        assertEquals(36, e.routeSize)
        assertTrue(e.routeLength > 200.0)
    }

    @Test fun engineTicksAndCountsSteps() {
        var now = 0L
        val e = CampusRunEngine { now }
        e.checkpointEnabled = false
        e.buildDefaultRouteAround(Coord(31.230416, 121.473701), 40.0)
        assertTrue(e.start(0L))
        now = 1000L; e.tick(now)
        assertTrue(e.traveled > 0.0)
        assertTrue(e.totalStepsIntValue() > 0)
        assertTrue(e.totalDistance > 0.0)
        e.stop()
        assertFalse(e.running)
        assertEquals("手动停止", e.lastStopReason)
    }

    @Test fun engineStopsAtLoopCount() {
        var now = 0L
        val e = CampusRunEngine { now }
        e.checkpointEnabled = false
        e.buildDefaultRouteAround(Coord(31.230416, 121.473701), 40.0)
        e.loopCount = 1
        e.start(0L)
        for (i in 1..2000) { now += 1000L; e.tick(now); if (!e.running) break }
        assertFalse(e.running)
        assertEquals("已跑满设定圈数", e.lastStopReason)
    }

    @Test fun nfcNdefTextRecord() {
        val n = NfcSimulator()
        val b = n.ndefBytesForText("CAMPUS-RUN")
        assertEquals(0xD1.toByte(), b[0])
        assertEquals('T'.code.toByte(), b[3])
        assertTrue(String(b, Charsets.ISO_8859_1).contains("CAMPUS-RUN"))
    }
}
