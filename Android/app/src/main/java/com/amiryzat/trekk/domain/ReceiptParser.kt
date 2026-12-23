package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.time.format.ResolverStyle

/** Port of ReceiptParsing.swift; change both. Suggestions only: an ambiguous total stays empty for the user to enter. */
data class Receipt(val merchant: String?, val amountSen: Long?, val day: LocalDate?, val items: List<ReceiptLine> = emptyList())

object ReceiptParser {
    private val total = Regex("""(?:RM\s*)?(\d[\d,]*\.\d{2})\s*$""", RegexOption.IGNORE_CASE)
    private val date = Regex("""\b(\d{1,2}[/\-]\d{1,2}[/\-]\d{4}|\d{4}-\d{2}-\d{2})\b""")
    private val formats = listOf("d/M/uuuu", "d-M-uuuu", "uuuu-MM-dd").map { DateTimeFormatter.ofPattern(it).withResolverStyle(ResolverStyle.STRICT) }
    private val notNames = listOf("receipt", "resit", "invoice", "tax", "tel", "www", "http")

    /** Null for a verification code, which is never kept. */
    fun read(text: String): Receipt? {
        if (NotificationFilter.isOtp(text)) return null
        val lines = text.lines().map { it.trim() }.filter { it.isNotEmpty() }
        val totals = lines.filter { line ->
            val lower = line.lowercase()
            ("total" in lower || "jumlah" in lower) && listOf("subtotal", "sub total", "tax", "cukai").none { it in lower }
        }.mapNotNull { total.find(it)?.groupValues?.get(1)?.let(Money::parse) }.toSet()
        val merchant = lines.take(5).firstOrNull { line -> line.any { it.isLetter() } && notNames.none { it in line.lowercase() } }
        val day = lines.firstNotNullOfOrNull { line -> date.find(line)?.value?.let { found ->
            formats.firstNotNullOfOrNull { try { LocalDate.parse(found, it) } catch (_: DateTimeParseException) { null } } } }
        return Receipt(merchant, totals.singleOrNull(), day, items(lines))
    }

    // MARK: Items

    private val end = Regex("""^\W*(?:(?:grand|nett?|sub)[\s\-]*)?total\b|^\W*(?:jumlah|amount due|balance due)\b""", RegexOption.IGNORE_CASE)
    private val notItems = Regex("""\b(?:s\.?s\.?t|g\.?s\.?t|tax|cukai|service (?:charge|tax)|caj perkhidmatan|rounding|round(?:ed)? adj\w*|pembundaran|pelarasan|cash|tunai|change|baki|visa|mastercard|payment|bayaran|paid|tendered|duitnow)\b""", RegexOption.IGNORE_CASE)
    private val moment = Regex("""\d{1,4}[/\-]\d{1,2}[/\-]\d{2,4}|\d:\d{2}""")
    private val priced = Regex("""^(.*?)([\-(]\s?)?(?:RM\s*)?(-)?(\d[\d,]*\.\d{2})([\-)])?(?:\s*(?:[A-Z]{1,2}|\*))?$""")
    private val unit = Regex("""(?:^|\s)@?\s*(?:RM\s*)?(\d[\d,]*\.\d{2})$""")
    private val times = Regex("""(?:^|\s)(\d{1,3})\s*[x*@]$|(?:^|\s)x\s*(\d{1,3})$|^(\d{1,3})\s*x\s+""", RegexOption.IGNORE_CASE)
    private val bare = Regex("""(?:^|\s)(\d{1,3})$|^(\d{1,3})\s+""")
    private val units = Regex("""\b(?:kg|g|pcs?|unit|ea|x)\b""", RegexOption.IGNORE_CASE)
    private val discount = Regex("""\b(?:disc(?:ount)?|diskaun|less|voucher|rebate)\b""", RegexOption.IGNORE_CASE)
    private val onlyTimes = Regex("""\d\s*[x@*]\s*$""", RegexOption.IGNORE_CASE)
    private val cents = Regex("""\d\.\d{2}""")
    private val code = Regex("""^\W*\d{5,}\s+""")
    private val spaces = Regex("""\s+""")

    /** What was bought: lines above the total that end in a price. Left out when unsure; the user checks them in the form. */
    private fun items(lines: List<String>): List<ReceiptLine> {
        val items = mutableListOf<ReceiptLine>()
        // The line just before, when it was only a name.
        var name: String? = null
        // The line just before was an item, so "2 x 2.50" under it belongs to it.
        var followsItem = false
        for (line in lines) {
            // Everything from here on is totals, tax and payment.
            if (end.containsMatchIn(line)) break
            val before = name
            name = null
            if (notItems.containsMatchIn(line) || moment.containsMatchIn(line)) { followsItem = false; continue }
            val match = priced.find(line)
            val price = match?.groupValues?.get(4)?.let(Money::parse)
            if (match == null || price == null) {
                name = clean(line).takeIf { text -> text.count { it.isLetter() } > 1 && !cents.containsMatchIn(line) }
                followsItem = false
                continue
            }
            var text = match.groupValues[1].trim()
            var each: Long? = null
            unit.find(text)?.let { found -> Money.parse(found.groupValues[1])?.let { each = it; text = text.take(found.range.first) } }
            // A bare number is only a quantity when the sum proves it: "100 PLUS" is a drink.
            val found = times.find(text) ?: bare.find(text)?.takeIf { q -> (q.number == 1 && q.groupValues[2].isNotEmpty()) || each?.let { it * q.number == price } == true }
            val count = found?.number
            if (found != null) text = text.removeRange(found.range)
            text = clean(text)
            val quantity = count?.takeIf { it > 1 }
            if (units.replace(text, "").count { it.isLetter() } < 2) {
                if (before != null) {
                    // "2 x 2.50" alone gives the price of one.
                    val total = if (each == null && onlyTimes.containsMatchIn(match.groupValues[1])) price * (count ?: 1).coerceAtLeast(1) else price
                    items += ReceiptLine(before, total, quantity)
                    followsItem = true
                } else if (followsItem && quantity != null && items.last().quantity == null && items.last().amountSen == quantity * (each ?: price)) items[items.lastIndex] = items.last().copy(quantity = quantity)
                continue
            }
            val isDiscount = listOf(2, 3, 5).any { match.groupValues[it].isNotEmpty() } || discount.containsMatchIn(text)
            items += ReceiptLine(text, if (isDiscount) -price else price, quantity)
            followsItem = true
        }
        return items
    }

    private val MatchResult.number get() = groupValues.drop(1).first { it.isNotEmpty() }.toInt()

    /** Without the shop's product code and stray marks. */
    private fun clean(text: String) = code.replace(text, "").trim().split(spaces).joinToString(" ").trim { it in " -–:;,.*#|@" }
}
