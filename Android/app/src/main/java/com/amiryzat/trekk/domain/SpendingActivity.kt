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
        val tracked: Boolean, val sen: Long, val count: Int, val level: Float, val placeholder: Boolean) {
        val inspectable get() = selected && !future
    }

    data class Label(val column: Int, val date: LocalDate, val emphasized: Boolean)
    data class Page(val start: LocalDate, val end: LocalDate, val columns: Int, val focused: Boolean,
        val days: List<Day>, val labels: List<Label>) {
        fun bands(width: Float): List<Page> {
            if (columns <= 32 || (width - 26) / columns >= 9) return listOf(this)
            val split = (columns + 1) / 2
            val boundary = start.plusWeeks(split.toLong())
            return listOf(band(0 until split, start, boundary), band(split until columns, boundary, end))
        }

        private fun band(range: IntRange, from: LocalDate, to: LocalDate): Page {
            val cells = days.filter { it.column in range }.map { it.copy(column = it.column - range.first) }
            return Page(from, to, (columns + 1) / 2, focused, cells, monthLabels(cells))
        }
    }
    private data class Amount(var sen: Long = 0, var count: Int = 0)

    val period = report.period
    val total = report.totals.spendingSen
    private val firstMonth = period.start.withDayOfMonth(1)
    private val lastMonth = period.lastDay.withDayOfMonth(1)
    private val focused = period.days <= 122
    private val month = period.start.plusDays((period.days - 1L) / 2).withDayOfMonth(1)
    private val contextStart = if (focused) minOf(period.start, month.minusMonths(2)) else period.start
    private val contextEnd = if (focused) maxOf(period.lastDay, month.plusMonths(3).minusDays(1)) else period.lastDay
    private val start = contextStart.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
    private val end = contextEnd.with(TemporalAdjusters.next(DayOfWeek.MONDAY))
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
    private val peak = (daily.asSequence().filter { it.key <= today }.maxOfOrNull { it.value.sen } ?: 0).coerceAtLeast(1)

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
            val selected = date in period
            val future = date > today
            val level = if (future) 0f else if (sen < 0) -0.24f else sqrt(minOf(1.0, sen.toDouble() / peak)).toFloat()
            Day(date, slot / 7, slot % 7, selected, future, tracking != null && date >= tracking, sen, amount?.count ?: 0, level,
                (period.kind == ReportPeriod.Kind.YEAR || focused) && date !in contextStart..contextEnd)
        }
        return Page(start, until, length / 7, focused, days, monthLabels(days))
    }

    companion object {
        private fun monthLabels(days: List<Day>): List<Label> {
            val visible = days.filterNot { it.placeholder }
            val months = visible.filter { it.selected }.map { it.date.withDayOfMonth(1) }.toSet()
            fun label(day: Day) = Label(day.column, day.date, day.date.withDayOfMonth(1) in months)
            val labels = visible.filter { it.date.dayOfMonth == 1 }.map(::label)
            val first = visible.firstOrNull() ?: return labels
            return if (labels.firstOrNull()?.column == first.column) labels else listOf(label(first)) + labels
        }
    }
}
