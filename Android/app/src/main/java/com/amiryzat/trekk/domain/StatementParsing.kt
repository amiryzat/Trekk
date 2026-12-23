package com.amiryzat.trekk.domain

import java.time.DateTimeException
import java.time.LocalDate
import java.time.YearMonth
import java.time.temporal.ChronoUnit
import kotlin.math.abs

/** One payment read from a statement. A suggestion: the user checks each one before it is saved. [guess]: nothing on the statement said which way the money went. */
data class StatementRow(val id: Int, val day: LocalDate, val text: String, val amountSen: Long, val incoming: Boolean = false, val guess: Boolean = false)

/**
 * Port of StatementParsing.swift; change both. Reads any statement the same way: a line with a date, a description and an
 * amount. It knows no bank's own format.
 */
object StatementParser {
    /** [undated]: lines with a description and an amount that no date belongs to. */
    data class Result(val rows: List<StatementRow>, val undated: Int)

    private class Amount(val sen: Long, val incoming: Boolean?)
    private class Line(val day: LocalDate, var text: String, val amounts: List<Amount>, val isBalance: Boolean = false)
    private class Cut(val day: LocalDate?, val startsWithDate: Boolean, val rest: String) {
        val dateOnly get() = day != null && rest.none { it.isLetterOrDigit() }
    }

    // MARK: Patterns

    private fun pattern(text: String) = Regex(text, RegexOption.IGNORE_CASE)
    private val months = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
    private val malay = mapOf("mac" to 3, "mei" to 5, "ogo" to 8, "okt" to 10, "dis" to 12)
    private const val MONTH = "(jan(?:uary|uari)?|feb(?:ruary|ruari)?|mac|mar(?:ch)?|apr(?:il)?|mei|may|june?|julai|july?|ogos?|aug(?:ust)?|sept?(?:ember)?|o[kc]t(?:ober)?|nov(?:ember)?|dis(?:ember)?|dec(?:ember)?)(?![a-z])"
    private const val CODES = "USD|SGD|EUR|GBP|AUD|NZD|JPY|CNY|HKD|TWD|KRW|THB|IDR|VND|PHP|INR|SAR|AED|CHF|CAD"
    private val numeric = pattern("""(?<![\d.])(\d{1,2})([/\-.])(\d{1,2})\2(\d{4}|\d{2})(?!\d)""")
    private val iso = pattern("""(?<!\d)(\d{4})([/\-])(\d{1,2})\2(\d{1,2})(?!\d)""")
    // A two-digit year must not be the start of an amount or of a second date.
    private val named = pattern("""(?<!\d)(\d{1,2})[\s\-/.]*$MONTH\.?(?:[\s\-/,.']*(\d{4}(?!\d)|\d{2}(?![\d.,:])(?!\s*[\-/]?\s*$MONTH)))?""")
    private val monthFirst = pattern("""(?<![a-z])$MONTH\.?\s+(\d{1,2}),?\s+(\d{4})(?!\d)""")
    private val dayMonth = pattern("""(\d{2})/(\d{2})(?=\s|$)""")
    private val monthYear = pattern("""(?<![a-z])$MONTH\.?[\s\-/,']*(\d{4})(?!\d)""")
    private val weekday = pattern("""(?:mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?|sun)(?:day)?(?![a-z])[,.]?\s*""")
    private val time = pattern("""(?<![\d.])\d{1,2}(?::\d{2}(?::\d{2})?(?:\s*[ap]m\b)?|\.\d{2}\s*[ap]m\b)""")
    private val foreign = pattern("""\b(?:$CODES)\s?[\d,]+(?:\.\d+)?|(?<![\d.,])[\d,]+\.\d{2}\s?(?:$CODES)\b""")
    private val amount = pattern("""(?<![\w.,])(?:([+\-−–(])\s?)?(?:(RM|MYR)\s?)?([+\-−])?(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{2}))?(?![\d%]|[.,]\d)(?:\s?(CR|DR)\b|([+\-−)]))?""")
    private val period = pattern("statement|period|penyata|tempoh")
    private val balance = pattern("""\b(?:opening|closing|beginning|ending|previous|available|ledger|current)\s+balance|balance\s*(?:b/?f|c/?f|brought|carried)|\bbaki\s+(?:awal|akhir|permulaan|penutup)""")
    private val summary = pattern("""\b(?:sub\s?-?total|grand total|total (?:debit|credit|deposit|withdrawal)s?|jumlah (?:debit|kredit))\b""")
    /** Words that make a line without its own date part of the page, not a payment. */
    private val pageWords = pattern("""\b(?:total|jumlah|balance|baki|statement|penyata|period|tempoh|due|limit|page|muka)\b""")
    private val spaces = Regex("""\s+""")

    // MARK: Reading

    /** [text] has one row of the page per line and a form feed between pages. */
    fun read(text: String, today: LocalDate = Ledger.today()): Result {
        val pages = text.split('\u000C').map { page -> page.lines().map { it.trim() }.filter { it.isNotEmpty() } }
        val reference = yearReference(pages.flatten(), today)
        val lines = mutableListOf<Line>()
        var undated = 0
        val cut = pages.map { page -> page.map { cutDates(it, reference) } }
        // A date alone on its line belongs to the payments under it, or above it when the page starts with a payment.
        val isBelow = datesAreBelow(cut.flatten())
        for (page in cut) {
            var header: LocalDate? = null
            var waiting: Pair<LocalDate, String>? = null
            var more = 0
            for ((index, line) in page.withIndex()) {
                val amounts = amounts(line.rest)
                val words = description(line.rest)
                val hasLetters = words.any { it.isLetter() }
                if (amounts.isEmpty()) {
                    if (line.day != null) {
                        if (!hasLetters) header = line.day
                        waiting = if (words.count { it.isLetter() } > 2) line.day to words else null
                        more = 0
                    } else if (hasLetters && words.length <= 40 && !isPageText(words)) {
                        // The rest of a description often runs on under its first line.
                        val first = waiting
                        if (first != null) waiting = first.first to "${first.second} $words"
                        else if (more > 0) { lines.last().let { it.text = "${it.text} $words".trim() }; more-- }
                    } else more = 0
                    continue
                }
                val first = waiting
                waiting = null
                more = 0
                if (balance.containsMatchIn(line.rest)) { lines += Line(line.day ?: LocalDate.MIN, words, amounts, true); continue }
                if (summary.containsMatchIn(line.rest) || NotificationFilter.isOtp(line.rest)) continue
                if (line.day != null && (line.startsWithDate || !isPageText(line.rest))) { lines += Line(line.day, words, amounts); more = 2 }
                else if (line.day == null && !isPageText(line.rest)) {
                    val day = if (isBelow) page.getOrNull(index + 1)?.takeIf { it.dateOnly }?.day else header
                    if (first != null) { lines += Line(first.first, "${first.second} $words".trim(), amounts); more = 2 }
                    else if (hasLetters) { if (day != null) lines += Line(day, words, amounts) else undated++ }
                }
            }
        }
        return Result(rows(lines), undated)
    }

    private fun isPageText(text: String) = pageWords.containsMatchIn(text)

    private fun description(text: String) = amount.replace(text) { if (isAmount(it)) " " else it.value }.trim().split(spaces).joinToString(" ").trim { it in " -–−|:;,.*/()" || it.isWhitespace() }

    /** Plain whole numbers are references, not amounts. */
    private fun isAmount(match: MatchResult) = match.groupValues[2].isNotEmpty() || match.groupValues[5].isNotEmpty()

    private fun amounts(text: String): List<Amount> = amount.findAll(text).filter(::isAmount).mapNotNull { match ->
        val g = match.groupValues
        val digits = g[4].replace(",", "")
        if (digits.length > 10) return@mapNotNull null
        val signs = listOf(g[1], g[3], g[6].uppercase(), g[7]).filter { it.isNotEmpty() }
        Amount(digits.toLong() * 100 + g[5].ifEmpty { "0" }.toLong(), if (signs.isEmpty()) null else signs.all { it == "+" || it == "CR" })
    }.toList()

    /** Which number is the payment, and which way it went. A running balance proves both. */
    private fun rows(lines: List<Line>): List<StatementRow> {
        fun balanceAfter(i: Int): Long? = lines.getOrNull(i)?.takeIf { it.isBalance || it.amounts.size > 1 }?.amounts?.last()?.let { if (it.incoming == false) -it.sen else it.sen }
        /** [step] -1: the oldest payment is first. 1: the newest is. */
        fun proven(i: Int, step: Int): Pair<Amount, Boolean>? {
            if (lines[i].isBalance) return null
            val after = balanceAfter(i) ?: return null
            val before = balanceAfter(i + step) ?: return null
            return lines[i].amounts.dropLast(1).lastOrNull { it.sen > 0 && abs(after - before) == it.sen }?.let { it to (after > before) }
        }
        val payments = lines.indices.filter { !lines[it].isBalance }
        val oldestFirst = payments.count { proven(it, -1) != null }
        val newestFirst = payments.count { proven(it, 1) != null }
        val step = if (oldestFirst >= newestFirst) -1 else 1
        val hasBalance = maxOf(oldestFirst, newestFirst) > 0 || payments.all { lines[it].amounts.size > 1 }
        // Card statements only mark what comes in.
        val marksIncoming = payments.any { i -> lines[i].amounts.any { it.incoming == true } }
        val rows = mutableListOf<StatementRow>()
        for (i in payments) {
            val line = lines[i]
            val proof = proven(i, step)
            val candidates = if (hasBalance && line.amounts.size > 1) line.amounts.dropLast(1) else line.amounts
            val amount = (proof?.first ?: candidates.lastOrNull { it.sen > 0 })?.takeIf { it.sen <= Money.maxSen } ?: continue
            val known = amount.incoming ?: proof?.second
            rows += StatementRow(rows.size, line.day, line.text, amount.sen, known ?: false, known == null && !marksIncoming)
        }
        return rows
    }

    // MARK: Dates

    private fun datesAreBelow(lines: List<Cut>): Boolean {
        val first = lines.indexOfFirst { it.day == null && amounts(it.rest).isNotEmpty() && !isPageText(it.rest) && description(it.rest).any(Char::isLetter) }
        return first >= 0 && lines.take(first + 1).none { it.day != null } && lines.getOrNull(first + 1)?.dateOnly == true
    }

    /** Takes the dates and times out of a line. Of a posting and a transaction date, the earlier one is kept. */
    private fun cutDates(line: String, reference: LocalDate): Cut {
        var rest = weekday.matchAt(line, 0)?.let { line.drop(it.value.length) } ?: line
        val dates = mutableListOf<LocalDate>()
        while (dates.size < 2) {
            val (day, length) = leadingDate(rest, reference) ?: break
            dates += day
            rest = rest.drop(length).trim { it in " ,|" || it.isWhitespace() }
        }
        val starts = dates.isNotEmpty()
        if (!starts) fullDates(rest).firstOrNull()?.let(dates::add)
        for (pattern in listOf(numeric, iso, monthFirst)) rest = pattern.replace(rest, " ")
        rest = named.replace(rest) { if (it.groupValues[3].isNotEmpty()) " " else it.value }
        return Cut(dates.minOrNull(), starts, foreign.replace(time.replace(rest, " "), " ").trim())
    }

    private fun leadingDate(text: String, reference: LocalDate): Pair<LocalDate, Int>? {
        numeric.matchAt(text, 0)?.let { m -> date(m.groupValues[4], m.groupValues[3], m.groupValues[1])?.let { return it to m.value.length } }
        iso.matchAt(text, 0)?.let { m -> date(m.groupValues[1], m.groupValues[3], m.groupValues[4])?.let { return it to m.value.length } }
        monthFirst.matchAt(text, 0)?.let { m -> date(m.groupValues[3], m.groupValues[1], m.groupValues[2])?.let { return it to m.value.length } }
        named.matchAt(text, 0)?.let { m ->
            val (_, day, month, year) = m.groupValues
            if (year.isNotEmpty() && isYear(year, reference)) date(year, month, day)?.let { return it to m.value.length }
            // "12 Dec 99 SPEED": the number belongs to the name.
            latest(month, day, reference)?.let { return it to m.value.length - year.length }
        }
        dayMonth.matchAt(text, 0)?.let { m -> latest(m.groupValues[2], m.groupValues[1], reference)?.let { return it to m.value.length } }
        return null
    }

    private fun isYear(text: String, reference: LocalDate) = text.length != 2 || text.toInt() in reference.year - 2010..reference.year - 1999

    private fun fullDates(text: String): List<LocalDate> = (numeric.findAll(text).map { date(it.groupValues[4], it.groupValues[3], it.groupValues[1]) } +
        iso.findAll(text).map { date(it.groupValues[1], it.groupValues[3], it.groupValues[4]) } +
        named.findAll(text).filter { it.groupValues[3].length == 4 }.map { date(it.groupValues[3], it.groupValues[2], it.groupValues[1]) } +
        monthFirst.findAll(text).map { date(it.groupValues[3], it.groupValues[1], it.groupValues[2]) }).filterNotNull().toList()

    private fun date(year: String, month: String, day: String): LocalDate? {
        val key = month.lowercase().take(3)
        val m = month.toIntOrNull() ?: malay[key] ?: (months.indexOf(key) + 1)
        val y = year.toInt() + if (year.length == 2) 2000 else 0
        return try { if (y in 2000..2100) LocalDate.of(y, m, day.toInt()) else null } catch (_: DateTimeException) { null }
    }

    /** The last time this day and month came round. */
    private fun latest(month: String, day: String, reference: LocalDate) =
        (0..8).firstNotNullOfOrNull { back -> date("${reference.year - back}", month, day)?.takeIf { it <= reference } }

    /** The end of the period a statement says it covers, else the latest date on it, else today. */
    private fun yearReference(lines: List<String>, today: LocalDate): LocalDate {
        fun dates(line: String) = fullDates(line).ifEmpty { monthYear.findAll(line).mapNotNull { m -> date(m.groupValues[2], m.groupValues[1], "1")?.let { YearMonth.from(it).atEndOfMonth() } }.toList() }
        return lines.filter(period::containsMatchIn).flatMap(::dates).filter { it <= today }.maxOrNull() ?: lines.flatMap(::dates).filter { it <= today }.maxOrNull() ?: today
    }

    // MARK: Already in Trekk

    /**
     * Rows that look like something already recorded: the same account and amount, at most a day apart. Each record explains
     * one row, so two equal payments on a statement aren't both taken for the one in Trekk.
     */
    fun known(rows: List<StatementRow>, transactions: List<Transaction>, accountId: String): Set<Int> {
        val left = transactions.filter { it.status != Status.DISCARDED && (it.accountId == accountId || it.destinationId == accountId) && it.amountSen != null }.toMutableList()
        val known = mutableSetOf<Int>()
        for (distance in 0L..1L) for (row in rows) {
            if (row.id in known) continue
            val at = left.indexOfFirst { t ->
                val incoming = when (t.type) {
                    TransactionType.INCOME, TransactionType.REFUND, TransactionType.BALANCE_INCREASE -> true
                    TransactionType.EXPENSE, TransactionType.BALANCE_DECREASE -> false
                    TransactionType.TRANSFER -> t.accountId != accountId
                    null -> null
                }
                t.amountSen == row.amountSen && (row.guess || incoming == null || incoming == row.incoming) && abs(ChronoUnit.DAYS.between(row.day, Ledger.day(t.occurredAt))) == distance
            }
            if (at >= 0) { left.removeAt(at); known += row.id }
        }
        return known
    }
}
