package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.DayOfWeek
import java.time.temporal.TemporalAdjusters
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.sqrt

/** The report owns the financial selection; surrounding calendar dates are just context. */
class SpendingActivity(report: Report, all: List<Transaction>, private val today: LocalDate) {
    data class Day(val date: LocalDate, val column: Int, val row: Int, val selected: Boolean, val future: Boolean,
        val tracked: Boolean, val sen: Long, val count: Int, val level: Float)
    data class Page(val start: LocalDate, val end: LocalDate, val columns: Int,
        val days: List<Day>, val labels: List<Pair<Int, LocalDate>>) {
        fun bands(width: Float): List<Page> {
            if (columns <= 32 || (width - 26) / columns >= 9) return listOf(this)
            val split = (columns + 1) / 2
            val boundary = start.plusWeeks(split.toLong())
            return listOf(band(0 until split, start, boundary), band(split until columns, boundary, end))
        }

        private fun band(range: IntRange, from: LocalDate, to: LocalDate): Page {
            val cells = days.filter { it.column in range }.map { it.copy(column = it.column - range.first) }
            return Page(from, to, (columns + 1) / 2, cells, monthLabels(cells))
        }
    }
    private data class Amount(var sen: Long = 0, var count: Int = 0)

    val period = report.period
    val total = report.totals.spendingSen
    private val firstMonth = period.start.withDayOfMonth(1)
    private val lastMonth = period.lastDay.withDayOfMonth(1)
    private val context = period.days <= 7 && firstMonth == lastMonth
    private val padding = if (period.days <= 7 && !context) 7L else 0L
    private val start = (if (context) firstMonth else period.start.minusDays(padding))
        .with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
    private val end = (if (context) lastMonth.plusMonths(1).minusDays(1) else period.lastDay.plusDays(padding))
        .with(TemporalAdjusters.next(DayOfWeek.MONDAY))
    private val weeks = ChronoUnit.WEEKS.between(start, end).toInt()
    private val pages = (weeks + 53) / 54
    val starts = List(pages) { start.plusWeeks((it * weeks / pages).toLong()) }
    private val tracking = all.asSequence().filter { it.status == Status.CONFIRMED }.minOfOrNull { it.occurredAt }?.let(Ledger::day)
    private val daily = buildMap {
        for (entry in report.rows) {
            val sen = Ledger.spendingSen(entry)
            if (sen == 0L) continue
            val date = Ledger.day(entry.occurredAt)
            val day = getOrPut(date) { Amount() }
            day.sen += sen
            day.count++
        }
    }
    private val peak = (daily.values.maxOfOrNull { it.sen } ?: 0).coerceAtLeast(1)

    val title: String get() =
        if (period.kind in listOf(ReportPeriod.Kind.DATES, ReportPeriod.Kind.WEEK) && period.days > 1 && firstMonth == lastMonth)
            "${period.start.dayOfMonth}–${period.lastDay.format(DateTimeFormatter.ofPattern("d MMM yyyy", Locale.ENGLISH))}"
        else period.title

    fun page(index: Int): Page {
        val start = starts[index]
        val until = starts.getOrNull(index + 1) ?: end
        val length = ChronoUnit.DAYS.between(start, until).toInt()
        val days = List(length) { slot ->
            val date = start.plusDays(slot.toLong())
            val amount = daily[date]
            val sen = amount?.sen ?: 0
            Day(date, slot / 7, slot % 7, date in period, date > today, tracking != null && date >= tracking, sen, amount?.count ?: 0,
                if (sen < 0) -0.24f else sqrt(minOf(1.0, sen.toDouble() / peak)).toFloat())
        }
        return Page(start, until, length / 7, days, monthLabels(days))
    }

    companion object {
        private fun monthLabels(days: List<Day>): List<Pair<Int, LocalDate>> {
            val dates = days.filter { it.date.dayOfMonth == 1 }.map { it.column to it.date }
            return if (dates.firstOrNull()?.first == 0 || days.isEmpty()) dates else listOf(0 to days.first().date) + dates
        }
    }
}
