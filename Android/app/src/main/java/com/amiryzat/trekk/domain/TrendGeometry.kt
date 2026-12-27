package com.amiryzat.trekk.domain

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.hypot
import kotlin.math.sqrt

data class Pt(val x: Float, val y: Float)

/** Port of TrendGeometry.swift: the drawn curve of the spending trend, and where its readout fits without covering it. */
object TrendGeometry {
    /** Points along a monotone cubic curve (Fritsch-Carlson) through [points], about [step] apart. */
    fun curve(points: List<Pt>, step: Float = 3f): List<Pt> {
        if (points.size < 2) return points
        val n = points.size
        val d = FloatArray(n - 1) { (points[it + 1].y - points[it].y) / maxOf(points[it + 1].x - points[it].x, Float.MIN_VALUE) }
        val m = FloatArray(n) { k -> when (k) { 0 -> d[0]; n - 1 -> d[n - 2]; else -> if (d[k - 1] * d[k] <= 0) 0f else (d[k - 1] + d[k]) / 2 } }
        for (k in 0 until n - 1) {
            if (d[k] == 0f) { m[k] = 0f; m[k + 1] = 0f; continue }
            val a = m[k] / d[k]
            val b = m[k + 1] / d[k]
            val s = a * a + b * b
            if (s > 9) { val t = 3 / sqrt(s); m[k] = t * a * d[k]; m[k + 1] = t * b * d[k] }
        }
        return (0 until n - 1).flatMap { k ->
            val h = points[k + 1].x - points[k].x
            val steps = maxOf(ceil(h / step).toInt(), 1)
            (0..steps).map { i ->
                val t = i.toFloat() / steps
                val t2 = t * t
                val t3 = t2 * t
                Pt(points[k].x + h * t, (2 * t3 - 3 * t2 + 1) * points[k].y + (t3 - 2 * t2 + t) * h * m[k] +
                    (-2 * t3 + 3 * t2) * points[k + 1].y + (t3 - t2) * h * m[k + 1])
            }
        }
    }

    /** Height of the drawn [curve] at [x]. */
    fun height(curve: List<Pt>, x: Float): Float {
        val next = curve.indexOfFirst { it.x >= x }
        if (next < 0) return curve.last().y
        val b = curve[next]
        val a = curve.getOrNull(next - 1) ?: return b.y
        return if (b.x - a.x < 0.001f) b.y else a.y + (b.y - a.y) * (x - a.x) / (b.x - a.x)
    }

    /** The line on its way [from] one range [to] the next. Every point goes from the old line's height to its own, and is never outside the two.
     *  A single day has no line, only its dot: there the other line grows out of the dot, up from zero, or goes back into it. */
    fun between(from: List<Pt>, to: List<Pt>, at: Float, fromZero: Float, toZero: Float): List<Pt> {
        if (at >= 1 || from.isEmpty() || to.isEmpty()) return to
        // The line with more points keeps its shape best.
        val base = if (to.size >= from.size) to else from
        val width = base.last().x - base.first().x
        val ends = ChartDrawing.point(0f, at * 0.6f) // the ends glide over the whole time, so the points keep their order
        return base.map { p ->
            val u = if (width == 0f) 1f else (p.x - base.first().x) / width
            fun on(line: List<Pt>, zero: Float) = if (line === base) p else if (line.size == 1) Pt(line[0].x, zero + (line[0].y - zero) * u * u) else (line.first().x + (line.last().x - line.first().x) * u).let { Pt(it, height(line, it)) }
            val a = on(from, fromZero)
            val b = on(to, toZero)
            Pt(a.x + (b.x - a.x) * ends, a.y + (b.y - a.y) * ChartDrawing.point(u, at))
        }
    }

    /** Where the readout goes while a finger moves: x from the scrub line, y in the plot. It keeps its [place] right beside the line until something is in the way.
     *  Then it looks for a spot close by, then on the other side, and only then further away. */
    fun follow(place: Pt?, width: Float, height: Float, plotWidth: Float, plotHeight: Float, scrub: Pt, curve: List<Pt>, gap: Float, clear: Float, step: Float): Pt {
        val sides = if (place == null || place.x > 0) listOf(true, false) else listOf(false, true)
        if (place != null && (place.x == gap || place.x == -gap - width)) {
            val x = scrub.x + place.x
            if (x >= 0 && x + width <= plotWidth && room(x, place.y, width, height, curve + scrub) >= clear) return place
        }
        fun from(at: Pt) = (at.x - scrub.x).let { x -> Pt(listOf(gap, -gap - width).find { abs(it - x) < 0.01f } ?: x, at.y) }
        for (right in sides) search(width, height, plotWidth, plotHeight, scrub, curve, gap, clear, step, right, reach = 8 * step)?.takeIf { it.room >= clear }?.let { return from(it.at) }
        return from(readout(width, height, plotWidth, plotHeight, scrub, curve, gap, clear, step))
    }

    /** Distance from a box to the nearest of [points], 0 when one is inside. */
    private fun room(x: Float, y: Float, width: Float, height: Float, points: List<Pt>) =
        points.minOf { p -> hypot(maxOf(x - p.x, 0f, p.x - x - width), maxOf(y - p.y, 0f, p.y - y - height)) }

    /** Top left corner for a box near [scrub], at least [clear] from the curve, or the roomiest spot when nothing is. */
    fun readout(width: Float, height: Float, plotWidth: Float, plotHeight: Float, scrub: Pt, curve: List<Pt>, gap: Float, clear: Float, step: Float): Pt =
        listOf(true, false).mapNotNull { search(width, height, plotWidth, plotHeight, scrub, curve, gap, clear, step, it) }
            .reduceOrNull { a, b -> if (b.beats(a, clear)) b else a }?.at ?: Pt(0f, 0f)

    private class Spot(val at: Pt, val room: Float, val distance: Float) {
        fun beats(old: Spot, clear: Float) = if (room >= clear) old.room < clear || distance < old.distance else old.room < clear && room > old.room
    }

    /** The best spot on one side of the scrub line, at most [reach] away from the nearest place to it. */
    private fun search(width: Float, height: Float, plotWidth: Float, plotHeight: Float, scrub: Pt, curve: List<Pt>, gap: Float, clear: Float, step: Float, right: Boolean, reach: Float = plotWidth): Spot? {
        val obstacles = curve + scrub
        var best: Spot? = null
        val first = if (right) scrub.x + gap else scrub.x - gap - width
        var x = first
        while (x >= 0 && x + width <= plotWidth && abs(x - first) <= reach) {
            var y = 0f
            while (y + height <= plotHeight) {
                val spot = Spot(Pt(x, y), room(x, y, width, height, obstacles), hypot(x + width / 2 - scrub.x, y + height / 2 - scrub.y))
                if (best?.let { spot.beats(it, clear) } != false) best = spot
                y += step
            }
            x += if (right) step else -step
        }
        return best
    }
}
