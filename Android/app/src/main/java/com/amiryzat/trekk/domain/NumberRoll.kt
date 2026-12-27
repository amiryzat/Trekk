package com.amiryzat.trekk.domain

import kotlin.math.exp
import kotlin.math.abs
import kotlin.math.sign

/** How a text with numbers turns into the next one: every digit is a wheel that turns through the digits in between, up when
 *  the number grows and down when it shrinks, while the signs and words beside it slide along. The twin of NumberRoll.swift. */
class NumberRoll private constructor(private val start: Look, val goal: Look, private val moves: List<Pair<Piece, Piece>>) {
    /** One digit, or the characters between them. [run]: the number it belongs to, counted from the left. [text] is empty for a digit.
     *  [wheel]: where a digit's wheel stands. 3.5 is halfway between 3 and 4, and 12 shows 2. */
    data class Piece(val key: String, val run: Int, val text: String, val x: Float, val alpha: Float = 1f, val wheel: Float? = null)

    /** What is on screen at one moment. [values]: each number without its point, only to tell which way it goes. */
    class Look(val pieces: List<Piece>, val width: Float, val values: List<Long>)

    /** [at] goes evenly from 0 to 1. */
    fun look(at: Float): Look {
        if (at >= 1) return goal
        val moved = moved(at)
        val faded = faded(at)
        return Look(moves.map { (from, to) ->
            from.copy(x = between(from.x, to.x, moved), alpha = between(from.alpha, to.alpha, faded), wheel = from.wheel?.let { between(it, to.wheel ?: it, moved) })
        }, width(at), goal.values)
    }

    fun width(at: Float) = if (at >= 1) goal.width else between(start.width, goal.width, moved(at))

    companion object {
        /** Milliseconds for the whole turn. */
        const val time = 900

        private fun between(a: Float, b: Float, part: Float) = a + (b - a) * part

        /** Null when there is nothing to turn: a text without a number simply changes. */
        fun of(start: Look, goal: Look): NumberRoll? {
            if (start.values.isEmpty() || goal.values.isEmpty() || start.pieces == goal.pieces) return null
            val old = start.pieces.associateBy { it.key }
            val new = goal.pieces.associateBy { it.key }
            fun turned(wheel: Float?, digit: Float, run: Int) =
                stop(wheel ?: 0f, digit, (abs(goal.values.getOrNull(run) ?: 0) - abs(start.values.getOrNull(run) ?: 0)).sign) // or -220 goes almost all the way round to -300
            val moves = mutableListOf<Pair<Piece, Piece>>()
            // From right to left: a new piece comes out from under the one beside it, and an old one goes there.
            var beside = start.width
            for (to in goal.pieces.asReversed()) {
                // Words change at once, or both are read through each other.
                val from = old[to.key]?.copy(text = to.text) ?: to.copy(x = beside, alpha = 0f, wheel = to.wheel?.let { 0f })
                beside = from.x
                moves += from to to.copy(wheel = to.wheel?.let { turned(from.wheel, it, to.run) })
            }
            beside = goal.width
            for (from in start.pieces.asReversed()) {
                val to = new[from.key]
                if (to != null) beside = to.x
                else moves += from to from.copy(x = beside, alpha = 0f, wheel = from.wheel?.let { turned(it, 0f, from.run) })
            }
            return NumberRoll(start, goal, moves)
        }

        /** A spring without a bounce: quick at first, then slowly into place. */
        fun moved(at: Float): Float = if (at >= 1) 1f else maxOf(at, 0f).let { 1 - (1 + 9.3f * it) * exp(-9.3f * it) }

        /** Colours and what comes or goes are done halfway. */
        fun faded(at: Float): Float { val left = 1 - (at * 2).coerceIn(0f, 1f); return 1 - left * left }

        /** Where a wheel comes to rest on [digit]. One that is nearly there, because it was interrupted, doesn't go all the way round. */
        fun stop(wheel: Float, digit: Float, direction: Int): Float {
            val up = (digit - wheel).mod(10f)
            if (up < 0.5f || up > 9.5f || direction == 0) return wheel + (if (up < 5) up else up - 10)
            return wheel + (if (direction > 0) up else up - 10)
        }

        /** A text at rest. [offsets]: where each character starts, and where the last one ends. */
        fun still(text: String, offsets: List<Float>): Look {
            fun isDigit(i: Int) = i < text.length && text[i] in '0'..'9'
            val pieces = mutableListOf<Piece>()
            val values = mutableListOf<Long>()
            var i = 0
            var isNegative = false
            while (i < text.length) {
                val run = values.size
                if (isDigit(i)) {
                    var end = i
                    while (isDigit(end) || end < text.length && text[end] in ",." && isDigit(end + 1)) end++
                    val point = (i until end).lastOrNull { text[it] == '.' } ?: end
                    // Counted from the point, so that the ones stay the ones when the number gets longer.
                    var place = (i until point).count(::isDigit)
                    var value = 0L
                    var decimals = 0
                    for (k in i until end) {
                        if (isDigit(k)) {
                            place--
                            val digit = text[k] - '0'
                            pieces += Piece("${run}d$place", run, "", offsets[k], wheel = digit.toFloat())
                            if (k > point) decimals++
                            if (decimals <= 2 && value < 1_000_000_000_000_000) value = value * 10 + digit
                        } else pieces += Piece("$run${text[k]}$place", run, text[k].toString(), offsets[k])
                    }
                    repeat(2 - minOf(decimals, 2)) { value *= 10 }
                    values += if (isNegative) -value else value
                    isNegative = false
                    i = end
                } else {
                    // Words, with each sign on its own: "-RM" becomes "+RM" and only the sign changes.
                    var words = 0
                    var signs = 0
                    while (i < text.length && !isDigit(i)) {
                        val first = i
                        val isSign = text[i] in "+-−"
                        if (isSign) isNegative = text[i] != '+'
                        i++
                        while (!isSign && i < text.length && !isDigit(i) && text[i] !in "+-−") i++
                        val part = text.substring(first, i)
                        if (' ' in part) isNegative = false
                        pieces += Piece(if (isSign) "${run}s${signs++}$part" else "${run}w${words++}", run, part, offsets[first])
                    }
                }
            }
            return Look(pieces, offsets.lastOrNull() ?: 0f, values)
        }
    }
}
