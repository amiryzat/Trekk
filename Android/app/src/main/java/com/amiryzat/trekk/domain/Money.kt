package com.amiryzat.trekk.domain

/** Money is whole sen (RM12.50 = 1250). Nothing here uses floating point. */
object Money {
    const val maxSen = 1_000_000_000L // RM10,000,000.00
    private val shape = Regex("""([0-9]+|[0-9]{1,3}(?:,[0-9]{3})+)?(?:\.([0-9]{1,2}))?""")

    /** "12.5", "RM1,250.00", ".50". Null when invalid, zero, too large or with more than 2 decimals (never rounds). */
    fun parse(input: String): Long? = parseMagnitude(input)?.takeIf { it > 0 }

    /** A balance: zero and negative are fine. */
    fun parseBalance(input: String): Long? {
        val text = input.trim()
        return if (text.startsWith("-")) parseMagnitude(text.drop(1))?.let { -it } else parseMagnitude(text)
    }

    private fun parseMagnitude(input: String): Long? {
        var text = input.trim()
        if (text.startsWith("rm", ignoreCase = true)) text = text.drop(2).trim()
        val match = shape.matchEntire(text)?.takeIf { text.isNotEmpty() } ?: return null
        val ringgit = match.groupValues[1].replace(",", "").trimStart('0')
        if (ringgit.length > 10) return null // avoids overflow
        val sen = (ringgit.ifEmpty { "0" }).toLong() * 100 + match.groupValues[2].padEnd(2, '0').toLong()
        return sen.takeIf { it <= maxSen }
    }

    /** Why [parse] said no. */
    fun problem(input: String): String {
        val text = input.trim().let { if (it.startsWith("rm", ignoreCase = true)) it.drop(2).trim() else it }
        return when {
            text.isEmpty() -> "Enter an amount."
            Regex("""[0-9,]*\.[0-9]{3,}""").matches(text) -> "Use at most 2 decimal places."
            !shape.matches(text) -> "Use digits with an optional decimal point, like 12.50."
            parseMagnitude(text) == 0L -> "Amount must be above RM0.00."
            else -> "Amount is too large."
        }
    }

    /** Typing guard for every amount and rate field: only a number can be typed or pasted, with at most two decimals
     *  ("12.345" → "12.34", "RM 5a" → "5"). [parse] still decides whether it is a valid amount. */
    fun limitDecimals(input: String): String = buildString {
        var decimals: Int? = null
        for (ch in input) {
            val count = decimals
            when {
                ch in '0'..'9' -> if (count == 2) break else if (count != null) decimals = count + 1
                ch == '.' -> if (count != null) break else decimals = 0
                !(ch == ',' && count == null) && !(ch == '-' && isEmpty()) -> continue
            }
            append(ch)
        }
    }

    /** The same for a whole number, such as a percentage. */
    fun wholeNumber(input: String): String = input.filter { it in '0'..'9' }

    /** "RM1,250.50", negative as "-RM12.00". */
    fun format(sen: Long): String {
        val (sign, text) = plain(sen).let { if (it.startsWith("-")) "-" to it.drop(1) else "" to it }
        val grouped = text.dropLast(3).reversed().chunked(3).joinToString(",").reversed()
        return "${sign}RM$grouped${text.takeLast(3)}"
    }

    /** "1250.50", for editing. */
    fun plain(sen: Long): String {
        val m = kotlin.math.abs(sen)
        return (if (sen < 0) "-" else "") + "${m / 100}." + (m % 100).toString().padStart(2, '0')
    }
}
