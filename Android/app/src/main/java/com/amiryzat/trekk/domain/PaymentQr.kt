package com.amiryzat.trekk.domain

import kotlin.math.abs
import kotlin.math.pow

/** Port of PaymentQR.swift. A bank's QR as Trekk keeps it: what it says and its colour, never the picture. It is drawn anew from that, so it is sharp at any size. */
object PaymentQr {
    /** The name inside a payment QR (EMVCo, which DuitNow QR follows: two digits of tag, two of length, then the value; 59 is the name). Null for any other QR. */
    fun name(text: String): String? {
        if (!text.startsWith("0002")) return null
        var at = 0
        while (at + 4 <= text.length) {
            val length = text.substring(at + 2, at + 4).toIntOrNull() ?: return null
            if (length < 0 || at + 4 + length > text.length) return null
            if (text.startsWith("59", at)) return text.substring(at + 4, at + 4 + length).trim().ifEmpty { null }
            at += 4 + length
        }
        return null
    }

    /** The picture's own colour while it can be scanned on white, else black. */
    fun color(red: Int, green: Int, blue: Int): Int {
        fun light(part: Int) = (part / 255.0).pow(2.2)
        val luminance = 0.2126 * light(red) + 0.7152 * light(green) + 0.0722 * light(blue)
        return if (1.05 / (luminance + 0.05) >= 3) (red shl 16) or (green shl 8) or blue else 0
    }
}

/**
 * Works out a QR's squares, by ISO/IEC 18004: text as bytes, error correction level M. iOS does this itself, Android has nothing for it.
 * [dark] is by row, then column.
 */
class QrCode private constructor(private val version: Int, bytes: ByteArray) {
    val size = version * 4 + 17
    private val squares = Array(size) { BooleanArray(size) }
    /** Patterns that belong to every QR and carry no text. */
    private val fixed = Array(size) { BooleanArray(size) }

    fun dark(x: Int, y: Int) = y in 0..<size && x in 0..<size && squares[y][x]

    init {
        drawPatterns()
        drawWords(withCorrection(words(bytes)))
        val mask = (0..7).minBy { flip(it); drawFormat(it); val cost = cost(); flip(it); cost }
        flip(mask)
        drawFormat(mask)
    }

    private fun words(bytes: ByteArray): IntArray {
        val room = capacity(version)
        val bits = ArrayList<Boolean>(room * 8)
        fun put(value: Int, count: Int) { for (i in count - 1 downTo 0) bits += value shr i and 1 == 1 }
        put(4, 4)
        put(bytes.size, countBits(version))
        for (byte in bytes) put(byte.toInt() and 255, 8)
        put(0, minOf(4, room * 8 - bits.size))
        put(0, (8 - bits.size % 8) % 8)
        return IntArray(room) { i ->
            if (i * 8 < bits.size) (0..7).fold(0) { word, bit -> word shl 1 or if (bits[i * 8 + bit]) 1 else 0 }
            else if ((i - bits.size / 8) % 2 == 0) 0xEC else 0x11
        }
    }

    /** Splits the words into blocks, adds each block's correction words and weaves them together. */
    private fun withCorrection(words: IntArray): IntArray {
        val count = BLOCKS[version]
        val extra = CORRECTION[version]
        val all = rawBits(version) / 8
        val short = count - all % count
        val length = all / count - extra
        val divisor = divisor(extra)
        var at = 0
        val blocks = List(count) { k -> val size = length + if (k < short) 0 else 1; words.copyOfRange(at, at + size).also { at += size } }
        val corrections = blocks.map { remainder(it, divisor) }
        return ((0..length).flatMap { i -> blocks.mapNotNull { it.getOrNull(i) } } + (0..<extra).flatMap { i -> corrections.map { it[i] } }).toIntArray()
    }

    private fun set(x: Int, y: Int, dark: Boolean) { squares[y][x] = dark; fixed[y][x] = true }

    private fun drawPatterns() {
        for (i in 0..<size) { set(6, i, i % 2 == 0); set(i, 6, i % 2 == 0) }
        for ((cx, cy) in listOf(3 to 3, size - 4 to 3, 3 to size - 4)) for (dy in -4..4) for (dx in -4..4) {
            val x = cx + dx
            val y = cy + dy
            if (x in 0..<size && y in 0..<size) maxOf(abs(dx), abs(dy)).let { set(x, y, it != 2 && it != 4) }
        }
        val places = alignment(version)
        for (i in places.indices) for (j in places.indices) {
            val last = places.lastIndex
            if (i == 0 && j == 0 || i == 0 && j == last || i == last && j == 0) continue
            for (dy in -2..2) for (dx in -2..2) set(places[i] + dx, places[j] + dy, maxOf(abs(dx), abs(dy)) != 1)
        }
        drawFormat(0) // takes its room
        if (version >= 7) {
            var rest = version
            repeat(12) { rest = rest shl 1 xor (rest ushr 11) * 0x1F25 }
            val bits = version shl 12 or rest
            for (i in 0..17) { val dark = bits shr i and 1 == 1; val a = size - 11 + i % 3; val b = i / 3; set(a, b, dark); set(b, a, dark) }
        }
    }

    private fun drawFormat(mask: Int) {
        var rest = mask // level M is 0
        repeat(10) { rest = rest shl 1 xor (rest ushr 9) * 0x537 }
        val bits = (mask shl 10 or rest) xor 0x5412
        fun bit(i: Int) = bits shr i and 1 == 1
        for (i in 0..5) set(8, i, bit(i))
        set(8, 7, bit(6)); set(8, 8, bit(7)); set(7, 8, bit(8))
        for (i in 9..14) set(14 - i, 8, bit(i))
        for (i in 0..7) set(size - 1 - i, 8, bit(i))
        for (i in 8..14) set(8, size - 15 + i, bit(i))
        set(8, size - 8, true)
    }

    private fun drawWords(words: IntArray) {
        var i = 0
        var right = size - 1
        while (right >= 1) {
            if (right == 6) right = 5
            for (step in 0..<size) for (j in 0..1) {
                val x = right - j
                val y = if (right + 1 and 2 == 0) size - 1 - step else step
                if (!fixed[y][x] && i < words.size * 8) { squares[y][x] = words[i shr 3] shr (7 - (i and 7)) and 1 == 1; i++ }
            }
            right -= 2
        }
    }

    private fun flip(mask: Int) {
        for (y in 0..<size) for (x in 0..<size) if (!fixed[y][x] && when (mask) {
            0 -> (x + y) % 2
            1 -> y % 2
            2 -> x % 3
            3 -> (x + y) % 3
            4 -> (x / 3 + y / 2) % 2
            5 -> x * y % 2 + x * y % 3
            6 -> (x * y % 2 + x * y % 3) % 2
            else -> ((x + y) % 2 + x * y % 3) % 2
        } == 0) squares[y][x] = !squares[y][x]
    }

    /** How hard it would be to scan: long runs, blocks, what looks like a corner, and too much of one colour. */
    private fun cost(): Int {
        var cost = 0
        for (across in listOf(true, false)) for (a in 0..<size) {
            fun at(b: Int) = if (across) dark(b, a) else dark(a, b)
            var run = 1
            for (b in 1..size) if (b < size && at(b) == at(b - 1)) run++ else { if (run >= 5) cost += run - 2; run = 1 }
            for (b in 0..size - 7) if (CORNER.indices.all { at(b + it) == CORNER[it] } && ((1..4).none { at(b - it) } || (7..10).none { at(b + it) })) cost += 40
        }
        for (y in 0..<size - 1) for (x in 0..<size - 1) if (squares[y][x] == squares[y][x + 1] && squares[y][x] == squares[y + 1][x] && squares[y][x] == squares[y + 1][x + 1]) cost += 3
        val share = squares.sumOf { row -> row.count { it } } * 100.0 / (size * size)
        return cost + (abs(share - 50) / 5).toInt() * 10
    }

    companion object {
        /** Null when it is too long for a QR. */
        fun of(text: String): QrCode? {
            val bytes = text.toByteArray()
            val version = (1..40).firstOrNull { 4 + countBits(it) + bytes.size * 8 <= capacity(it) * 8 } ?: return null
            return QrCode(version, bytes)
        }

        private val CORNER = booleanArrayOf(true, false, true, true, true, false, true)
        /** Of level M, by version: correction words in each block, and blocks. */
        private val CORRECTION = intArrayOf(0, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26, 26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28)
        private val BLOCKS = intArrayOf(0, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16, 17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49)

        private fun countBits(version: Int) = if (version < 10) 8 else 16
        private fun capacity(version: Int) = rawBits(version) / 8 - CORRECTION[version] * BLOCKS[version]
        private fun rawBits(version: Int): Int {
            val all = (16 * version + 128) * version + 64
            if (version < 2) return all
            val marks = version / 7 + 2
            return all - (25 * marks - 10) * marks + 55 - if (version >= 7) 36 else 0
        }
        private fun alignment(version: Int): List<Int> {
            if (version == 1) return emptyList()
            val count = version / 7 + 2
            val step = (version * 8 + count * 3 + 5) / (count * 4 - 4) * 2
            return listOf(6) + List(count - 1) { version * 4 + 10 - it * step }.reversed()
        }

        // Reed-Solomon over GF(2^8 / 0x11D).
        private fun times(x: Int, y: Int): Int {
            var z = 0
            for (i in 7 downTo 0) { z = z shl 1 xor (z ushr 7) * 0x11D; z = z xor (y ushr i and 1) * x }
            return z
        }
        private fun divisor(degree: Int): IntArray {
            val result = IntArray(degree)
            result[degree - 1] = 1
            var root = 1
            repeat(degree) {
                for (j in result.indices) { result[j] = times(result[j], root); if (j + 1 < degree) result[j] = result[j] xor result[j + 1] }
                root = times(root, 2)
            }
            return result
        }
        private fun remainder(words: IntArray, divisor: IntArray): IntArray {
            val result = IntArray(divisor.size)
            for (word in words) {
                val factor = word xor result[0]
                result.copyInto(result, 0, 1)
                result[result.lastIndex] = 0
                for (i in result.indices) result[i] = result[i] xor times(divisor[i], factor)
            }
            return result
        }
    }
}
