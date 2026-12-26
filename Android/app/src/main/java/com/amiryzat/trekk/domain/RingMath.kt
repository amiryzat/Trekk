package com.amiryzat.trekk.domain

import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.pow
import kotlin.math.sqrt

/** The ring of categories: which part a finger is on, and its colours. The twin of RingMath.swift. */
object RingMath {
    /** The part under a finger, which is [x] and [y] radii from the middle. Null in the hole and outside the ring. */
    fun part(x: Double, y: Double, amounts: List<Long>): Int? {
        val total = amounts.sum()
        val far = sqrt(x * x + y * y)
        if (total <= 0 || far <= 0.5 || far >= 1.2) return null
        // Clockwise from the top, from 0 to 1.
        val turn = atan2(x, -y) / (2 * PI)
        val at = (if (turn < 0) turn + 1 else turn) * total
        var end = 0L
        amounts.forEachIndexed { i, amount -> end += amount; if (at < end) return i }
        return amounts.lastIndex
    }

    /** A category's colour, only as dark as it must be to stand out from a white card. */
    fun onWhite(hex: Int): Int {
        fun light(value: Int): Double { val v = value / 255.0; return if (v <= 0.04045) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4) }
        for (part in 100 downTo 4 step 4) {
            val (r, g, b) = listOf(16, 8, 0).map { (hex shr it and 255) * part / 100 }
            if (1.05 / (0.2126 * light(r) + 0.7152 * light(g) + 0.0722 * light(b) + 0.05) >= 3.4) return (r shl 16) or (g shl 8) or b
        }
        return 0
    }
}
