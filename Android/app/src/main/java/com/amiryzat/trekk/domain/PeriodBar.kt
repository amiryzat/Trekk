package com.amiryzat.trekk.domain

import com.amiryzat.trekk.*
import java.time.LocalDate

// Port of PeriodBar.swift; change both. The period bar under Transactions and Statistics, and the balance line.

/** The pages of the bar. Each keeps its own choice, and swiping to a page shows it. */
enum class PeriodPage {
    /** The last 7 days, 30 days and so on. */
    ROLLING,
    /** Today, this week, month or year, with an arrow to the ones before. */
    CALENDAR,
    /** From one day to another. */
    CUSTOM
}

/** This filter with the dates of another. */
fun TransactionFilter.withDates(of: TransactionFilter) = copy(period = of.period, from = of.from, to = of.to)
fun TransactionFilter.hasDates(of: TransactionFilter) = period == of.period && from == of.from && to == of.to

/** The dates as a week, month, year or any days. Null is all time. */
fun TransactionFilter.span(today: LocalDate): ReportPeriod? {
    val (first, last) = days(today) ?: return null
    return listOf(ReportPeriod.Kind.WEEK, ReportPeriod.Kind.MONTH, ReportPeriod.Kind.YEAR).map { ReportPeriod.of(it, first) }.find { it.start == first && it.lastDay == last }
        ?: ReportPeriod.of(first, last)
}

/** What the menu of the calendar page offers, with all time as the last. */
val currentPeriods = listOf(DatePeriod.TODAY, DatePeriod.THIS_WEEK, DatePeriod.THIS_MONTH, DatePeriod.THIS_YEAR)
private fun current(span: ReportPeriod, today: LocalDate) = currentPeriods.find { TransactionFilter(period = it).span(today) == span }

/** Shows a period. The current one moves along with today. */
fun TransactionFilter.showing(span: ReportPeriod, today: LocalDate): TransactionFilter =
    current(span, today)?.let { withDates(TransactionFilter(period = it)) } ?: withDates(TransactionFilter(from = span.start, to = span.lastDay))

/** The page that shows these dates. */
fun TransactionFilter.page(today: LocalDate): PeriodPage {
    if (period in DatePeriod.rolling) return PeriodPage.ROLLING
    val span = span(today) ?: return PeriodPage.CALENDAR
    return if (span.kind != ReportPeriod.Kind.DATES || span.days == 1) PeriodPage.CALENDAR else PeriodPage.CUSTOM
}

/** "This month", "November 2026" or "All time". */
fun TransactionFilter.spanTitle(today: LocalDate): String = span(today)?.let { current(it, today)?.title ?: it.title } ?: "All time"

/** The period before or after. Null when there is none: before all time, or later than [latest]. */
fun TransactionFilter.moved(count: Int, latest: LocalDate, today: LocalDate): TransactionFilter? =
    span(today)?.moved(count)?.takeIf { count < 0 || it.start <= maxOf(latest, today) }?.let { showing(it, today) }

/** The days a report covers. All time runs from the first payment to the last, or today. */
fun TransactionFilter.reportPeriod(transactions: Collection<Transaction>, today: LocalDate): ReportPeriod {
    span(today)?.let { return it }
    val days = transactions.filter { it.status == Status.CONFIRMED }.map { it.occurredAt }
    return ReportPeriod.of(minOf(days.minOrNull()?.let(Ledger::day) ?: today, today), maxOf(days.maxOrNull()?.let(Ledger::day) ?: today, today))
}

/**
 * What bank, cash and e-wallet accounts held together at the end of each day or month. Like Net Worth, it only shows
 * what is known: a balance the user set says nothing about the time before it.
 * [days]: the first day of each step, as in a report's bars.
 */
class BalanceHistory(accounts: List<Account>, transactions: Collection<Transaction>, days: List<LocalDate>, end: LocalDate, now: Long = System.currentTimeMillis()) {
    /** Oldest first. Days that haven't come yet aren't there. */
    val points: List<DailySpend>
    /** At the end of the period, or now while it runs. Null when it isn't known. */
    val sen: Long? get() = points.lastOrNull()?.amountSen

    init {
        val known = accounts.maxOfOrNull { it.baselineAt ?: if (it.startingSen != 0L) it.createdAt else Long.MIN_VALUE } ?: Long.MIN_VALUE
        val changes = accounts.flatMap { a -> transactions.mapNotNull { t -> Ledger.change(a, t).takeIf { it != 0L }?.let { t.occurredAt to it } } }.sortedBy { it.first }
        var total = accounts.sumOf { it.startingSen }
        var next = 0
        points = if (accounts.isEmpty()) emptyList() else days.mapIndexedNotNull { i, day ->
            if (day.startMs > now) return@mapIndexedNotNull null
            val until = (days.getOrNull(i + 1) ?: end).startMs
            // Now is what Home shows, with payments dated ahead.
            while (next < changes.size && (until > now || changes[next].first < until)) total += changes[next++].second
            if (known < until) DailySpend(day, total) else null
        }
    }

    companion object {
        /** The accounts that make up the available funds on Home, or the [chosen] ones among them. */
        fun accounts(all: List<Account>, chosen: Set<String>) = all.filter {
            it.provider != Provider.PAYLATER && it.provider != Provider.CREDIT_CARD && it.extra.leftOutOfNetWorth != true && (chosen.isEmpty() || it.id in chosen)
        }
    }
}
