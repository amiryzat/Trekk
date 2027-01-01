package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.YearMonth

/**
 * One TikTok PayLater plan read from screenshots. Ported from TikTokPlan.swift; change both.
 *
 * Text recognition can be wrong and still be sure of itself, so figures count only when they add up.
 */
data class TikTokPlan(
    val name: String?, /** The screen or Trekk's own limit cut the name short. */ val nameIsCut: Boolean = false, val purchased: LocalDate?, val tenure: Int, val totalSen: Long,
    /** Empty when no due date was shown. */ val schedule: List<Instalment> = emptyList(),
    /** All instalments were seen, without a total to compare them with, and they aren't even. */ val amountsAreUnproven: Boolean = false,
    /** What the on-device model calls the purchase, when it can. The form falls back on [ProductName.short]. */ val shortName: String? = null) {
    /** Equal amounts and monthly dates, which the form works out by itself. */
    val isRegular get() = schedule.isEmpty() || schedule == PayLaterMath.schedule(totalSen, tenure, schedule.first().due)
    /** Whether these can be the screenshots of a saved plan whose figures may be wrong. */
    fun mayBe(saved: Purchase) = tenure == saved.schedule.size || totalSen == saved.agreedTotalSen || purchased == Ledger.day(saved.purchasedAt)
}

enum class TikTokProblem(val text: String) {
    CODE("One image shows a verification code, so nothing was read."),
    STATEMENT("This is a monthly statement. Open the plan's Installment details instead."),
    NOTHING("No TikTok PayLater plan was found in these screenshots."),
    NO_TOP("Choose the screenshots again, with the top of the plan's page."),
    AMOUNTS("The amounts don't add up. Add screenshots of every instalment."),
    DATES("The due dates don't fit together. Add screenshots of every instalment."),
    OTHER_PLAN("These screenshots are of another plan."),
    TWO_PLANS("One screenshot could belong to two plans. Choose the screenshots of one plan."),
}

object TikTokParser {
    /** [problem] says why nothing was read; otherwise there is one plan for each one found, in the order they were bought. */
    data class Result(val plans: List<TikTokPlan> = emptyList(), val problem: TikTokProblem? = null)

    private class Failed(val problem: TikTokProblem) : Exception()
    private fun no(problem: TikTokProblem): Nothing = throw Failed(problem)

    /** [pages]: the text of each image. */
    fun read(pages: List<String>): Result {
        if (pages.any(NotificationFilter::isOtp)) return Result(problem = TikTokProblem.CODE)
        return try {
            val kinds = pages.map(::page)
            val found = kinds.filterIsInstance<Page>()
            if (found.isEmpty()) no(if (Statement in kinds) TikTokProblem.STATEMENT else TikTokProblem.NOTHING)
            Result(joined(found).map(::plan).sortedWith(compareBy({ it.purchased ?: LocalDate.MIN }, { it.name.orEmpty() })))
        } catch (e: Failed) { Result(problem = e.problem) }
    }

    // MARK: One image

    private data class MonthDay(val month: Int, val day: Int)
    private data class Row(val sen: Long, val due: MonthDay?)
    private data class Moment(val day: LocalDate, val minute: Int?)
    private object Statement
    private data class Page(val count: Int, val total: Long?, val bought: Moment?, val name: String?, /** From Order details, where it is never cut. */ val nameIsFull: Boolean, val rows: Map<Int, Row>) {
        /** The same for the same content, so that the order of the images doesn't matter. */
        val order get() = "${bought?.day} ${bought?.minute} $total ${rows.toSortedMap()} $name"
    }

    private val rowLine = Regex("(?i)^\\W*(\\d{1,2}) ?/ ?(\\d{1,2}) instal+ments?\\b(.*)$")
    private val dueLine = Regex("(?i)^\\W*due date:? ([a-z]{3,9})\\.? (\\d{1,2})\\b")
    private val timeLine = Regex("(?i)^\\W*(?:instal+ment|transaction) time (.+)$")
    private val totalLine = Regex("(?i)^\\W*total amount\\b")
    private val payLaterLine = Regex("(?i)^\\W*tiktok paylater\\W*$")
    private val orderLine = Regex("(?i)^\\W*order details (.+)$")
    private val tenorLine = Regex("(?i)^\\W*instal+ment tenor (\\d{1,2})\\b")
    private val productLine = Regex("(?i)^\\W*product name (.+)$")
    private val afterProduct = Regex("(?i)^\\W*(?:instal+ment tenor|transaction time|order number)\\b")
    /** "[3/12]" opens a line of a statement whose title has scrolled away. */
    private val statementLine = Regex("(?i)^\\W*(?:(?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]* statement\\W*$|total statement\\b|statement period\\b|\\[\\d{1,2}/\\d{1,2}\\])")
    private val money = Regex("(?i)\\W*R[il1|]?M ?(\\d{1,3}(?:,\\d{3})+\\.\\d{2}|\\d+\\.\\d{2})\\W*")
    private val momentText = Regex("(?i)^\\W*([a-z]{3,9})\\.? (\\d{1,2}),? ?(\\d{4})(?:,? ?(\\d{1,2}):(\\d{2}) ?([ap]m)?)?")
    private val months = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")

    /** A [Page], [Statement] or null. */
    private fun page(text: String): Any? {
        val lines = text.lineSequence().take(200).map { line -> line.take(300).map { if (it.isWhitespace()) ' ' else it }.joinToString("").split(' ').filter { it.isNotEmpty() }.let(::labelled) }.filter { it.isNotEmpty() }.toList()
        var count: Int? = null
        var total: Long? = null
        var bought: Moment? = null
        var name: String? = null
        var full = false
        var last: Int? = null
        val rows = mutableMapOf<Int, Row>()
        fun count(n: Int) { if (n !in 1..60 || (count != null && count != n)) no(TikTokProblem.AMOUNTS); count = n }
        lines.forEachIndexed { index, line ->
            val next = lines.getOrElse(index + 1) { "" }
            rowLine.find(line)?.let { row ->
                val k = row.groupValues[1].toInt()
                val n = row.groupValues[2].toInt()
                count(n)
                if (k !in 1..n) no(TikTokProblem.AMOUNTS)
                last = null
                // A row cut off by the edge of the screen has no amount and says nothing.
                val sen = amount(row.groupValues[3]) ?: return@forEachIndexed
                if (rows[k]?.let { it.sen != sen } == true) no(TikTokProblem.AMOUNTS)
                rows[k] = Row(sen, rows[k]?.due)
                last = k
                return@forEachIndexed
            }
            val k = last
            val due = if (k != null) dueLine.find(line)?.let { monthDay(it.groupValues[1], it.groupValues[2]) } else null
            if (k != null && due != null) { rows[k] = rows.getValue(k).copy(due = due); last = null; return@forEachIndexed }
            timeLine.find(line)?.let { bought = moment(it.groupValues[1]); return@forEachIndexed }
            if (totalLine.containsMatchIn(line)) { total = amount(totalLine.replace(line, "")) ?: amount(next); return@forEachIndexed }
            if (payLaterLine.containsMatchIn(line)) { total = amount(next); return@forEachIndexed }
            orderLine.find(line)?.let { name = it.groupValues[1]; return@forEachIndexed }
            tenorLine.find(line)?.let { count(it.groupValues[1].toInt()); return@forEachIndexed }
            productLine.find(line)?.let { first ->
                name = (listOf(first.groupValues[1]) + lines.drop(index + 1).takeWhile { !afterProduct.containsMatchIn(it) }).joinToString(" ")
                full = true
            }
        }
        count?.let { return Page(it, total, bought, name, full, rows) }
        return if (lines.any(statementLine::containsMatchIn)) Statement else null
    }

    private val labels = listOf("total amount", "tiktok paylater", "installment time", "transaction time", "order details", "product name", "installment tenor", "order number", "due date").map { it.split(' ') }

    /** The line with its label as the page writes it: text recognition turns "amount" into "amnount". Figures are never corrected. */
    private fun labelled(words: List<String>): String {
        fun means(word: String, label: String) = word.lowercase().let { it == label || EmailAddress.isOneSlip(it, label) }
        if (words.size < 2) return words.firstOrNull().orEmpty()
        if ('/' in words[0] && means(words[1], "installment")) return (listOf(words[0], "installment") + words.drop(2)).joinToString(" ")
        return ((labels.firstOrNull { means(words[0], it[0]) && means(words[1], it[1]) } ?: words.take(2)) + words.drop(2)).joinToString(" ")
    }

    /** An amount that stands alone, or null. Android reads a large bold "RM" as "RIM" at times. */
    private fun amount(text: String): Long? = money.matchEntire(text)?.let { Money.parse(it.groupValues[1]) }

    private fun monthDay(month: String, day: String): MonthDay? = (months.indexOf(month.take(3).lowercase()) + 1).takeIf { it > 0 && day.toInt() in 1..31 }?.let { MonthDay(it, day.toInt()) }

    private fun date(year: Int, it: MonthDay): LocalDate? = YearMonth.of(year, it.month).let { month -> if (month.isValidDay(it.day)) month.atDay(it.day) else null }

    private fun moment(text: String): Moment? {
        val (month, number, year, hour, minute, half) = momentText.find(text)?.destructured ?: return null
        val day = date(year.toInt(), monthDay(month, number) ?: return null) ?: return null
        if (hour.isEmpty()) return Moment(day, null)
        return Moment(day, (if (half.isEmpty()) hour.toInt() else hour.toInt() % 12 + if (half.lowercase() == "pm") 12 else 0) * 60 + minute.toInt())
    }

    // MARK: Images of one plan

    /** Pages that know when it was bought and the total come first, then those with a time; a scrolled page needs one it fits. */
    private fun joined(pages: List<Page>): List<Page> {
        fun tier(page: Page) = if (page.bought == null) 2 else if (page.total == null) 1 else 0
        val plans = mutableListOf<Page>()
        for (page in pages.sortedWith(compareBy(::tier, Page::order))) {
            var fits = plans.indices.filter { agree(plans[it], page) }
            // Nothing they share tells them apart: the sums may.
            if (fits.size > 1) fits = fits.filter { try { amounts(merged(plans[it], page)); true } catch (_: Failed) { false } }
            if (fits.size > 1) no(TikTokProblem.TWO_PLANS)
            val index = fits.firstOrNull()
            if (index != null) { plans[index] = merged(plans[index], page); continue }
            // Only the rows differ: one plan with a figure read wrongly, and not a second one.
            if (plans.any { agree(it, page.copy(rows = emptyMap())) }) no(TikTokProblem.AMOUNTS)
            plans += page
        }
        return plans
    }

    private fun same(a: Any?, b: Any?) = a == null || b == null || a == b

    private fun agree(a: Page, b: Page) = a.count == b.count && same(a.total, b.total) && same(a.bought?.day, b.bought?.day) && same(a.bought?.minute, b.bought?.minute) &&
        a.rows.all { (k, row) -> b.rows[k]?.let { it.sen == row.sen && same(it.due, row.due) } ?: true }

    private fun merged(a: Page, b: Page): Page {
        val own = a.name
        val other = b.name
        // The full name, else the longer of two cut ones.
        val takes = other != null && (own == null || (b.nameIsFull && !a.nameIsFull) || (a.nameIsFull == b.nameIsFull && other.length > own.length))
        return a.copy(total = a.total ?: b.total, bought = if (a.bought?.minute == null) b.bought ?: a.bought else a.bought, name = if (takes) other else own, nameIsFull = if (takes) b.nameIsFull else a.nameIsFull,
            rows = a.rows + b.rows.mapValues { (k, row) -> row.copy(due = a.rows[k]?.due ?: row.due) })
    }

    // MARK: The sums

    private fun plan(page: Page): TikTokPlan {
        if (page.bought == null && page.rows.isNotEmpty()) no(TikTokProblem.NO_TOP)
        val sums = amounts(page)
        val (name, isCut) = name(page.name)
        val dates = page.bought?.let { bought -> dates(page.rows.mapNotNull { (k, row) -> row.due?.let { k to it } }.toMap(), page.count, bought.day) }
        return TikTokPlan(name, isCut, page.bought?.day, page.count, sums.sum(), dates?.mapIndexed { i, day -> Instalment(i + 1, day, sums[i]) }.orEmpty(),
            page.total == null && sums != PayLaterMath.split(sums.sum(), page.count))
    }

    /** Every instalment. Those that weren't seen are only worked out while the seen ones are what the total gives. */
    private fun amounts(page: Page): List<Long> {
        if (page.rows.size == page.count) {
            val all = (1..page.count).map { page.rows.getValue(it).sen }
            if (all.sum() <= 0 || !same(page.total, all.sum())) no(TikTokProblem.AMOUNTS)
            return all
        }
        val parts = PayLaterMath.split(page.total?.takeIf { it > 0 } ?: no(TikTokProblem.AMOUNTS), page.count)
        if (page.rows.any { (k, row) -> parts[k - 1] != row.sen }) no(TikTokProblem.AMOUNTS)
        return parts
    }

    /** The screen shows no year. Null when it showed no date at all. */
    private fun dates(seen: Map<Int, MonthDay>, count: Int, bought: LocalDate): List<LocalDate>? {
        val start = seen.keys.minOrNull() ?: return null
        val shown = seen.getValue(start)
        // The first one, going back from the first that was seen: the next such date after the purchase.
        val month = (shown.month - start + 120) % 12 + 1
        val first = listOf(bought.year, bought.year + 1).mapNotNull { year ->
            if (start == 1) date(year, shown) else YearMonth.of(year, month).let { it.atDay(minOf(seen.values.maxOf(MonthDay::day), it.lengthOfMonth())) }
        }.firstOrNull { it > bought } ?: no(TikTokProblem.DATES)
        val monthly = PayLaterMath.monthlyDates(first, count)
        if (seen.all { (k, it) -> monthly[k - 1].let { day -> day.monthValue == it.month && day.dayOfMonth == it.day } }) return monthly
        if (seen.size != count) no(TikTokProblem.DATES)
        // Not monthly: each one is the next such date after the one before it, and never most of a year later.
        val dates = mutableListOf(first)
        for (k in 2..count) {
            val before = dates.last()
            dates += listOf(before.year, before.year + 1).mapNotNull { date(it, seen.getValue(k)) }.firstOrNull { it > before }?.takeIf { it < before.plusMonths(6) } ?: no(TikTokProblem.DATES)
        }
        return dates
    }

    private val arrow = Regex("[\\s›>»]+$")
    private val promo = Regex("(?i)^\\W*promo\\] ?")
    private val dots = Regex("\\s*(?:\\.{2,}|…).*$")

    /** Without the arrow, "[Promo]" and the dots of a cut name, and short enough for Trekk. */
    private fun name(text: String?): Pair<String?, Boolean> {
        if (text == null) return null to false
        val plain = promo.replace(arrow.replace(text, ""), "")
        var name = dots.replace(plain, "")
        var isCut = name != plain
        if (name.length > 60) {
            val short = name.take(61)
            name = if (' ' in short) short.substringBeforeLast(' ') else short.dropLast(1)
            isCut = true
        }
        name = name.trim()
        return if (name.any { it.isLetter() }) name to isCut else null to false
    }
}
