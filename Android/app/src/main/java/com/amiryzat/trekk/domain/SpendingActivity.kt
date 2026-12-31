package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.sqrt

/** The report owns the financial selection; surrounding calendar dates are just context. */
class SpendingActivity(report: Report, filtered: List<Transaction>, all: List<Transaction>, private val today: LocalDate) {
    data class Day(val date: LocalDate, val column: Int, val row: Int, val selected: Boolean, val future: Boolean,
        val tracked: Boolean, val sen: Long, val count: Int, val level: Float)
    data class Page(val start: LocalDate, val end: LocalDate, val monthly: Boolean, val columns: Int, val rows: Int,
        val days: List<Day>, val labels: List<Pair<Int, LocalDate>>)
    private data class Amount(var sen: Long = 0, var count: Int = 0)

    val period = report.period
    val total = report.totals.spendingSen
    private val start = period.start.withDayOfMonth(1)
    private val last = period.lastDay.withDayOfMonth(1)
    private val end = last.plusMonths(1)
    private val months = ChronoUnit.MONTHS.between(start, end).toInt()
    private val monthly = months == 1 || months == 2 && period.days <= 35
    val starts = (0 until months step 12).map { start.plusMonths(it.toLong()) }
    private val tracking = all.asSequence().filter { it.status == Status.CONFIRMED }.minOfOrNull { it.occurredAt }?.let(Ledger::day)
    private val daily = buildMap {
        for (entry in filtered) {
            val sen = Ledger.spendingSen(entry)
            if (sen == 0L) continue
            val date = Ledger.day(entry.occurredAt)
            if (date < start || date >= end) continue
            val day = getOrPut(date) { Amount() }
            day.sen += sen
            day.count++
        }
    }
    // Keep the colour scale steady when only the highlighted range changes within this context.
    private val peak = (daily.values.maxOfOrNull { it.sen } ?: 0).coerceAtLeast(1)

    val title: String get() =
        if (period.kind in listOf(ReportPeriod.Kind.DATES, ReportPeriod.Kind.WEEK) && period.days > 1 && start == last)
            "${period.start.dayOfMonth}–${period.lastDay.format(DateTimeFormatter.ofPattern("d MMM yyyy", Locale.ENGLISH))}"
        else period.title

    fun page(index: Int): Page {
        val start = starts[index]
        val until = starts.getOrNull(index + 1) ?: end
        fun day(date: LocalDate, x: Int, y: Int): Day {
            val amount = daily[date]
            val sen = amount?.sen ?: 0
            return Day(date, x, y, date in period, date > today, tracking != null && date >= tracking, sen, amount?.count ?: 0,
                if (sen < 0) -0.24f else sqrt(minOf(1.0, sen.toDouble() / peak)).toFloat())
        }
        if (monthly) {
            var month = start
            var rows = 0
            val days = mutableListOf<Day>()
            val labels = mutableListOf<Pair<Int, LocalDate>>()
            while (month < until) {
                val next = month.plusMonths(1)
                if (rows > 0) { labels += rows to month; rows++ }
                val leading = month.dayOfWeek.value - 1
                val length = ChronoUnit.DAYS.between(month, next).toInt()
                for (number in 0 until length) {
                    val slot = leading + number
                    days += day(month.plusDays(number.toLong()), slot % 7, rows + slot / 7)
                }
                rows += (leading + length + 6) / 7
                month = next
            }
            return Page(start, until, true, 7, rows, days, labels)
        }

        val leading = start.dayOfWeek.value - 1
        val length = ChronoUnit.DAYS.between(start, until).toInt()
        val days = List(length) { number ->
            val slot = leading + number
            day(start.plusDays(number.toLong()), slot / 7, slot % 7)
        }
        return Page(start, until, false, (leading + length + 6) / 7, 7, days,
            days.filter { it.date.dayOfMonth == 1 }.map { it.column to it.date })
    }
}
