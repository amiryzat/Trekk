package com.amiryzat.trekk.domain

import kotlin.math.*

/**
 * The moving logo of the sign-in page: small dashes drift in a round swirl, gather into the Trekk logo and drift apart
 * again. Everything follows from the time, so nothing is stored between frames. Port of LogoDots.swift; change both.
 */
class LogoDots(cells: Int = 30) {
    /** Position from -1 to 1 in both directions, y downwards. [angle] in radians, [length] in the same unit. */
    data class Dash(val x: Double, val y: Double, val angle: Double, val length: Double, val alpha: Double)

    private class Point(val x: Double, val y: Double) { val away get() = x * x + y * y }
    private class Place(val radius: Double, val turn: Double)
    private class Dot(val logoX: Double, val logoY: Double, val radius: Double, val turn: Double, val bend: Double, val jitter: Double, val side: Double)
    private val dots: List<Dot>
    val count get() = dots.size

    init {
        val at = (0 until cells).map { (it + 0.5) / cells }
        // Outermost first, each to the nearest free place in the swirl, so the dashes don't all cross the middle.
        val logo = at.flatMap { y -> at.filter { x -> isLogo(x, y) }.map { x -> Point(x * 2 - 1, y * 2 - 1) } }
            .sortedWith(compareByDescending<Point> { it.away }.thenByDescending { it.x }.thenByDescending { it.y })
        val golden = PI * (3 - sqrt(5.0))
        val places = logo.indices.mapTo(mutableListOf()) { Place(sqrt((it + 0.5) / logo.size), it * golden) }
        dots = logo.mapIndexed { i, point ->
            val place = places.minBy { Point(it.radius * cos(it.turn) - point.x, it.radius * sin(it.turn) - point.y).away }
            places.remove(place)
            // The shortest way to turn a dash: it looks the same after half a turn.
            val bend = (-PI / 4 - (place.turn + PI / 2)).IEEErem(PI)
            val noise = sin(i * 12.9898) * 43758.5453
            Dot(point.x * logoSize, point.y * logoSize, place.radius * 0.95, place.turn, bend, noise - floor(noise), if (i % 2 == 0) 1.0 else -1.0)
        }
    }

    /** The finished logo, for people who don't want movement. */
    val still: List<Dash> get() = dots.map { dash(it, 1.0, 0.0) }

    /** [called] from 0 to 1 brings every dash into the logo from wherever it is, and keeps it there. */
    fun dashes(time: Double, called: Double = 0.0): List<Dash> {
        val t = time % round
        return dots.map { dot ->
            // They leave in a wave from the top left, and come together from the bottom right.
            val wave = 0.5 + 0.36 * (dot.logoX + dot.logoY) / logoSize + 0.2 * (dot.jitter - 0.5)
            val gathered = part(t - gatherAt, 1 - wave) - part(t - scatterAt, wave)
            dash(dot, gathered + (1 - gathered) * called, time, 1 - called)
        }
    }

    /** How far one dash is, 0 to 1, [since] its movement began. The last one leaves when the first is half-way. */
    private fun part(since: Double, delay: Double): Double {
        val p = ((since / move - delay.coerceIn(0.0, 1.0) * 0.5) / 0.5).coerceIn(0.0, 1.0)
        return p * p * p * (p * (p * 6 - 15) + 10)
    }

    private fun dash(dot: Dot, p: Double, time: Double, light: Double = 1.0): Dash {
        val drift = time * 0.1
        val radius = dot.radius * (1 + 0.025 * sin(time * 1.3 + dot.turn * 2))
        val x = radius * cos(dot.turn + drift); val y = radius * sin(dot.turn + drift)
        val away = sin(PI * p) // off the straight line on the way
        val dx = dot.logoX - x; val dy = dot.logoY - y
        val curl = away * dot.side * (0.1 + 0.25 * dot.jitter)
        // A light runs over the finished logo.
        val shine = light * p * max(0.0, 1 - abs(dot.logoX + dot.logoY - (time % round - 3.4) * 1.6) * 2.6)
        return Dash(x + dx * p - dy * curl, y + dy * p + dx * curl,
            dot.turn + PI / 2 + dot.bend * p + drift * (1 - p) + away * dot.side * 0.9,
            0.05 + (0.026 - 0.05) * p, min(1.0, 0.4 + 0.4 * p + 0.2 * shine))
    }

    companion object {
        /** One round: swirl, gather, logo, scatter. */
        const val gatherAt = 0.5
        const val scatterAt = 4.6
        const val move = 1.7
        const val round = 6.6
        /** How much of the page the logo itself takes. */
        const val logoSize = 0.64
        // The way into Trekk: the dashes are called together, then the logo comes closer until it is past.
        const val callTime = 0.45
        const val zoomTime = 0.95

        /** Whether the logo is complete at this moment, so there is nothing to wait for. */
        fun isComplete(time: Double) = (time % round).let { it >= gatherAt + move && it < scatterAt }

        fun ease(at: Double): Double { val p = at.coerceIn(0.0, 1.0); return p * p * (3 - 2 * p) }

        /** How large the logo is [s] seconds after it starts to come closer: a small step back, then faster and faster. */
        fun zoom(s: Double): Double {
            val near = ((s - 0.2) / (zoomTime - 0.2)).coerceIn(0.0, 1.0)
            return exp(ln(0.9) * ease(s / 0.3) + ln(18.0) * near * near)
        }

        /** The dashes are gone before the last of them would stand still in front of Home. */
        fun zoomAlpha(s: Double) = 1 - ease((s - 0.62) / 0.3)

        val shared by lazy { LogoDots() }

        /** The logo's shape in a square from 0 to 1, as in ic_trekk: two bars, and two corners filled up to a curve. */
        fun isLogo(x: Double, y: Double): Boolean {
            val side = 0.396; val top = 0.4051
            if (abs(x - 0.5) <= 0.5 - side || abs(y - 0.5) <= 0.5 - top) return true
            if ((x < 0.5) != (y < 0.5)) return false
            val dx = min(x, 1 - x) / side; val dy = min(y, 1 - y) / top
            return dx * dx + dy * dy > 1
        }
    }
}
