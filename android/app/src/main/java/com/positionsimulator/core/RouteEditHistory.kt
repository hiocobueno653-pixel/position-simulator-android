package com.positionsimulator.core

/** Bounded, immutable snapshots: one gesture or explicit edit is one undo step. */
class RouteEditHistory(initial: List<Coord>, private val capacity: Int = 40) {
    init { require(capacity > 0); validate(initial) }
    private var current = initial.toList()
    private val past = ArrayDeque<List<Coord>>()
    private val future = ArrayDeque<List<Coord>>()
    val canUndo: Boolean get() = past.isNotEmpty()
    val canRedo: Boolean get() = future.isNotEmpty()
    val points: List<Coord> get() = current.toList()

    fun record(next: List<Coord>): Boolean {
        validate(next)
        if (next == current) return false
        past.addLast(current)
        if (past.size > capacity) past.removeFirst()
        current = next.toList(); future.clear()
        return true
    }
    fun undo(): List<Coord>? {
        if (!canUndo) return null
        future.addLast(current); current = past.removeLast()
        return points
    }
    fun redo(): List<Coord>? {
        if (!canRedo) return null
        past.addLast(current); current = future.removeLast()
        return points
    }
    private fun validate(value: List<Coord>) {
        require(value.size <= 2000) { "路线最多支持 2000 个点" }
        value.forEach { CoordinateSystem.requireValid(it) }
    }
}
