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

    /** Real domains, so they are never "corrected", even where two look alike (mail.com and gmail.com). */
    private val known = setOf("gmail.com", "googlemail.com", "yahoo.com", "yahoo.com.my", "ymail.com", "hotmail.com", "outlook.com", "outlook.my", "live.com",
        "live.com.my", "msn.com", "icloud.com", "me.com", "mac.com", "mail.com", "proton.me", "protonmail.com", "aol.com", "gmx.com", "zoho.com")
    private val common = listOf("gmail.com", "yahoo.com", "hotmail.com", "outlook.com", "icloud.com", "live.com", "proton.me", "protonmail.com")

    /** The whole address with the domain that was probably meant, one typing slip away. Only offered, never filled in. */
    fun suggestion(typed: String): String? {
        val text = clean(typed)
        val at = text.lastIndexOf('@')
        val domain = text.substring(at + 1).lowercase()
        if (at < 1 || domain in known) return null
        return common.filter { isOneSlip(domain, it) }.singleOrNull()?.let { text.substring(0, at + 1) + it }
    }

    /** One letter missing, extra or different, or two neighbours swapped. */
    private fun isOneSlip(a: String, b: String): Boolean {
        if (a == b || abs(a.length - b.length) > 1) return false
        val start = a.commonPrefixWith(b).length
        val restA = a.drop(start); val restB = b.drop(start)
        if (a.length != b.length) return if (a.length > b.length) restA.drop(1) == restB else restA == restB.drop(1)
        return restA.drop(1) == restB.drop(1) || restA.length > 1 && restA.take(2) == restB.take(2).reversed() && restA.drop(2) == restB.drop(2)
    }
}
