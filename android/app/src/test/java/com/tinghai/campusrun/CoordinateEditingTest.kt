package com.tinghai.campusrun

import com.tinghai.campusrun.core.*
import org.junit.Assert.*
import org.junit.Test

class CoordinateEditingTest {
    private val shanghai = Coord(31.230416, 121.473701)
    private val beijing = Coord(39.9042, 116.4074)
    private val a = Geo.wgsToGCJ(shanghai)
    private val b = Geo.wgsToGCJ(beijing)
    private val c = Geo.offset(a, 100.0, 20.0)

    @Test fun allInputSystemsProduceTheSameSystemMockLocation() {
        for (gps in listOf(shanghai, beijing, Coord(22.5431, 114.0579), Coord(30.5728, 104.0668))) {
            val encoded = mapOf(CoordinateSystem.WGS84 to gps, CoordinateSystem.GCJ02 to Geo.wgsToGCJ(gps), CoordinateSystem.BD09 to Geo.wgsToBD(gps))
            for ((system, value) in encoded) {
                val engine = CampusRunEngine(); engine.replaceRoute(listOf(system.toMap(value))); engine.fixedMode = true
                val location = engine.makeLocation()
                assertTrue("${system.name} should not introduce a second map offset", Geo.distance(gps, Coord(location.lat, location.lng)) < 1.0)
            }
        }
    }
    @Test fun gpsOutsideChinaIsNotShiftedByTheInputBoundary() {
        val gps = Coord(40.7128, -74.0060)
        assertEquals(gps, CoordinateSystem.WGS84.toMap(gps))
        assertEquals(gps, CoordinateSystem.WGS84.fromMap(gps))
    }
    @Test fun coordinatePairParserDoesNotStripWordsFromAddresses() {
        for (value in listOf("31.230416,121.473701", "31.230416，121.473701", " 31.230416 121.473701 ", "31.230416;121.473701")) assertEquals(shanghai, CoordinateSystem.parsePair(value))
        assertNull(CoordinateSystem.parsePair("门牌 31.230416 121.473701"))
        assertNull(CoordinateSystem.parsePair("31.230416,121.473701,3"))
        assertThrows(IllegalArgumentException::class.java) { CoordinateSystem.parsePair("91,0") }
        assertThrows(IllegalArgumentException::class.java) { CoordinateSystem.parse("NaN", "121") }
        assertThrows(IllegalArgumentException::class.java) { CoordinateSystem.parse("31", "Infinity") }
    }
    @Test fun repeatedDisplaySystemSwitchesDoNotAccumulatePositionDrift() {
        val draft = CoordinateDraft(a, CoordinateSystem.WGS84)
        repeat(100) {
            for (system in CoordinateSystem.entries) draft.switchSystem(system, draft.latitudeText, draft.longitudeText)
        }
        assertEquals(a, draft.mapPoint(draft.latitudeText, draft.longitudeText))
    }
    @Test fun typedBaiduCoordinatesCanBeSwitchedToGpsBeforeSaving() {
        val draft = CoordinateDraft(a, CoordinateSystem.BD09)
        val bd = Geo.wgsToBD(beijing)
        draft.switchSystem(CoordinateSystem.WGS84, bd.lat.toString(), bd.lng.toString())
        val gps = CoordinateSystem.parse(draft.latitudeText, draft.longitudeText)
        assertTrue(Geo.distance(beijing, gps) < 1.0)
        assertTrue(Geo.distance(b, draft.mapPoint(draft.latitudeText, draft.longitudeText)) < 1.0)
    }
    @Test fun invalidSystemSwitchLeavesTheDraftUnchanged() {
        val draft = CoordinateDraft(a, CoordinateSystem.GCJ02)
        val text = draft.latitudeText to draft.longitudeText
        assertThrows(IllegalArgumentException::class.java) { draft.switchSystem(CoordinateSystem.BD09, "999", text.second) }
        assertEquals(CoordinateSystem.GCJ02, draft.system)
        assertEquals(text, draft.latitudeText to draft.longitudeText)
        assertEquals(a, draft.mapPoint(text.first, text.second))
    }
    @Test fun openingAndConfirmingAnUnchangedPointDoesNotRoundItsStoredCoordinate() {
        val precise = Coord(a.lat + 0.000000012345, a.lng + 0.000000012345)
        for (system in CoordinateSystem.entries) {
            val draft = CoordinateDraft(precise, system)
            assertEquals(precise, draft.mapPoint(draft.latitudeText, draft.longitudeText))
        }
    }
    @Test fun editAndClearCanBeUndoneAndRedoneAsWholeActions() {
        val history = RouteEditHistory(listOf(a, b))
        history.record(listOf(a, c)); history.record(emptyList())
        assertEquals(listOf(a, c), history.undo()); assertEquals(listOf(a, b), history.undo())
        assertEquals(listOf(a, c), history.redo()); assertEquals(emptyList<Coord>(), history.redo())
        assertNull(history.redo())
    }
    @Test fun noOpGestureDoesNotConsumeUndoOrDiscardRedo() {
        val history = RouteEditHistory(listOf(a)); history.record(listOf(b)); history.undo()
        assertFalse(history.record(listOf(a))); assertFalse(history.canUndo); assertTrue(history.canRedo)
        assertEquals(listOf(b), history.redo())
    }
    @Test fun invalidEditDoesNotChangePointsOrLoseRedo() {
        val history = RouteEditHistory(listOf(a)); history.record(listOf(b)); history.undo()
        assertThrows(IllegalArgumentException::class.java) { history.record(listOf(Coord(Double.NaN, 1.0))) }
        assertThrows(IllegalArgumentException::class.java) { history.record(List(2001) { a }) }
        assertEquals(listOf(a), history.points); assertEquals(listOf(b), history.redo())
    }
    @Test fun callersCannotMutateStoredSnapshotsThroughTheirInputLists() {
        val initial = arrayListOf(a); val history = RouteEditHistory(initial); initial.add(b)
        assertEquals(listOf(a), history.points)
        val next = arrayListOf(b); history.record(next); next.add(c)
        assertEquals(listOf(b), history.points); assertEquals(listOf(a), history.undo())
    }
    @Test fun boundedUndoHistoryRetainsOnlyTheLatestActions() {
        val history = RouteEditHistory(emptyList(), 2)
        history.record(listOf(a)); history.record(listOf(a, b)); history.record(listOf(a, b, c))
        assertEquals(listOf(a, b), history.undo()); assertEquals(listOf(a), history.undo()); assertNull(history.undo())
    }
    @Test fun anEditAfterUndoCreatesANewBranch() {
        val history = RouteEditHistory(listOf(a)); history.record(listOf(b)); history.undo(); history.record(listOf(c))
        assertFalse(history.canRedo); assertEquals(listOf(a), history.undo())
    }
}
