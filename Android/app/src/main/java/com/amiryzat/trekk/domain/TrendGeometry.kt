package com.amiryzat.trekk.domain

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

    /** Top left corner for a box near [scrub], at least [clear] from the curve, or the roomiest spot when nothing is. */
    fun readout(width: Float, height: Float, plotWidth: Float, plotHeight: Float, scrub: Pt, curve: List<Pt>, gap: Float, clear: Float, step: Float): Pt {
        val obstacles = curve + scrub
        var best: Triple<Pt, Float, Float>? = null
        for (right in listOf(true, false)) {
            var x = if (right) scrub.x + gap else scrub.x - gap - width
            while (x >= 0 && x + width <= plotWidth) {
                var y = 0f
                while (y + height <= plotHeight) {
                    val room = obstacles.minOf { p -> hypot(maxOf(x - p.x, 0f, p.x - x - width), maxOf(y - p.y, 0f, p.y - y - height)) }
                    val distance = hypot(x + width / 2 - scrub.x, y + height / 2 - scrub.y)
                    val old = best
                    if (old == null || (if (room >= clear) old.second < clear || distance < old.third else old.second < clear && room > old.second))
                        best = Triple(Pt(x, y), room, distance)
                    y += step
                }
                x += if (right) step else -step
            }
        }
        return best?.first ?: Pt(0f, 0f)
    }
}
