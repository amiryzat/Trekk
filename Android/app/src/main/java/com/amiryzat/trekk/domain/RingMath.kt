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
        // Tuned swatches for the light tile and chart. Custom RGB keeps the contrast fallback.
        when (hex) {
            0x4ADE80 -> return 0x269055
            0x60A5FA -> return 0x397FC6
            0xA78BFA -> return 0x8066CB
            0xF472B6 -> return 0xC14491
            0xFACC15 -> return 0xBB8200
            0x2DD4BF -> return 0x168D82
            0xA3E635 -> return 0x718B22
            0x22D3EE -> return 0x108BA4
            0x818CF8 -> return 0x626BD1
            0xFB7185 -> return 0xD34D68
            0xE879F9 -> return 0xB948C4
            0xFDBA74 -> return 0xC57519
            0xF87171 -> return 0xD54D47
            0x34D399 -> return 0x0B906D
            0x94A3B8 -> return 0x667994
        }
        fun light(value: Int): Double { val v = value / 255.0; return if (v <= 0.04045) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4) }
        for (part in 100 downTo 4 step 4) {
            val (r, g, b) = listOf(16, 8, 0).map { (hex shr it and 255) * part / 100 }
            if (1.05 / (0.2126 * light(r) + 0.7152 * light(g) + 0.0722 * light(b) + 0.05) >= 3.4) return (r shl 16) or (g shl 8) or b
        }
        return 0
    }
}
