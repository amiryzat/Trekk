package com.amiryzat.trekk.domain

/** For new passwords only. Older, shorter ones keep working. Length is what counts (NIST), so letters, digits and signs
 *  are nobody's business. Ported from the iPhone app. */
object PasswordRules {
    const val minimum = 15

    fun length(password: String) = password.codePointCount(0, password.length)

    /** Why a new password can't be used, or null when it can. The server ignores everything after 72 bytes. */
    fun problem(password: String, again: String, username: String = "", email: String = ""): String? = when {
        length(password) < minimum -> "Use at least $minimum characters. A few random words work well."
        password.toByteArray().size > 72 -> "That password is too long. Use at most 72 characters."
        isEasy(password.lowercase(), listOf(username, email, email.substringBefore('@')).map(String::lowercase)) -> "That password is too easy to guess. Try a few random words."
        password != again -> "The passwords aren't the same."
        else -> null
    }

    /** Long, but the first thing anyone would try: a word or a sign repeated, a row of keys, or the login itself. */
    private fun isEasy(password: String, names: List<String>): Boolean {
        val signs = password.codePoints().toArray()
        if ((1..signs.size / 2).any { size -> signs.indices.all { signs[it] == signs[it % size] } }) return true
        val rows = listOf("abcdefghijklmnopqrstuvwxyz", "012345678901234567890123456789", "qwertyuiopasdfghjklzxcvbnm", "1q2w3e4r5t6y7u8i9o0p", "1qaz2wsx3edc4rfv5tgb6yhn7ujm")
        return password in names || rows.any { password in it || password in it.reversed() }
    }
}
