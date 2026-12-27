package com.amiryzat.trekk.domain

/** How a chart draws itself when its page has opened. The twin of ChartDrawing.swift. */
object ChartDrawing {
    /** Milliseconds for the whole chart. */
    const val time = 900

    /** How much of bar [i] of [count] stands at [at] (0 to 1). One starts after the other, and each slows down at its height. */
    fun bar(i: Int, count: Int, at: Float): Float {
        val left = 1 - ((at - 0.5f * i / maxOf(count - 1, 1)) / 0.5f).coerceIn(0f, 1f)
        return 1 - left * left * left
    }

    /** How far a line has come, from left to right. */
    fun line(at: Float): Float { val p = (at / 0.85f).coerceIn(0f, 1f); return p * p * (3 - 2 * p) }

    /** Milliseconds for a line to become another one: Android's spending trend between week, month and year. */
    const val change = 650

    /** How far a point is on the way to its new height. The left ones ([place] 0) go first, the right ones ([place] 1) last. */
    fun point(place: Float, at: Float): Float { val left = 1 - ((at - 0.4f * place) / 0.6f).coerceIn(0f, 1f); return 1 - left * left * left }

    /** The size of the dot at the end of the line, which comes last. */
    fun dot(at: Float): Float = ((at - 0.75f) / 0.25f).coerceIn(0f, 1f)
}
