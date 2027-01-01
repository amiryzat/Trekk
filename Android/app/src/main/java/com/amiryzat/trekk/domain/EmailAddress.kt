package com.amiryzat.trekk.domain

import kotlin.math.abs

/** Only what is clearly not an address is refused: the code Trekk sends is the real check. Ported from the iPhone app. */
object EmailAddress {
    fun clean(text: String) = text.trim()

    /** For comparing and sending. What the user typed is never changed on screen. */
    fun key(text: String) = clean(text).lowercase()

    fun isValid(typed: String): Boolean {
        val text = clean(typed)
        val at = text.lastIndexOf('@')
        if (at < 1 || text.toByteArray().size > 254 || text.any { it.isWhitespace() || it.isISOControl() }) return false
        val parts = text.substring(at + 1).split('.')
        return text.substring(0, at).toByteArray().size <= 64 && parts.size > 1 && parts.none(String::isEmpty) && parts.last().run { length > 1 && all(Char::isLetter) }
    }

    /** One letter missing, extra or different, or two neighbours swapped. */
    fun isOneSlip(a: String, b: String): Boolean {
        if (a == b || abs(a.length - b.length) > 1) return false
        val start = a.commonPrefixWith(b).length
        val restA = a.drop(start); val restB = b.drop(start)
        if (a.length != b.length) return if (a.length > b.length) restA.drop(1) == restB else restA == restB.drop(1)
        return restA.drop(1) == restB.drop(1) || restA.length > 1 && restA.take(2) == restB.take(2).reversed() && restA.drop(2) == restB.drop(2)
    }
}
