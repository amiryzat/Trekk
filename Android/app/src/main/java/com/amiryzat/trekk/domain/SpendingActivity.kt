package com.amiryzat.trekk.domain

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters
import kotlin.math.sqrt

/** A rolling year on Trekk's Monday-first Kuala Lumpur calendar. Twin of SpendingActivity.swift. */
class SpendingActivity(filtered: List<Transaction>, all: List<Transaction>, val today: LocalDate) {
    data class Day(val date: LocalDate, val inRange: Boolean, val tracked: Boolean, val sen: Long, val count: Int, val level: Float)
    private data class Amount(var sen: Long = 0, var count: Int = 0)

    val start: LocalDate = today.plusDays(1).minusYears(1)
    val total: Long
    val days: List<Day>
    val highest: Day?
    val months: List<Pair<Int, LocalDate>>
    val weeks get() = days.size / 7

    init {
        val tracking = all.asSequence().filter { it.status == Status.CONFIRMED }.minOfOrNull { it.occurredAt }?.let(Ledger::day)
        val first = start.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        val end = today.with(TemporalAdjusters.next(DayOfWeek.MONDAY))
        val daily = mutableMapOf<LocalDate, Amount>()
        var total = 0L
        for (entry in filtered) {
            val sen = Ledger.spendingSen(entry)
            if (sen == 0L) continue
            val date = Ledger.day(entry.occurredAt)
            if (date < start || date > today) continue
            val day = daily.getOrPut(date) { Amount() }
            day.sen += sen
            day.count++
            total += sen
        }
        val peak = (daily.values.maxOfOrNull { it.sen } ?: 0).coerceAtLeast(1)
        days = List(ChronoUnit.DAYS.between(first, end).toInt()) { offset ->
            val date = first.plusDays(offset.toLong())
            val inRange = date in start..today
            val amount = daily[date]
            val sen = amount?.sen ?: 0
            Day(date, inRange, inRange && tracking != null && date >= tracking, sen, amount?.count ?: 0,
                sqrt(sen.coerceAtLeast(0).toDouble() / peak).toFloat())
        }
        this.total = total
        highest = days.filter { it.sen > 0 }.maxByOrNull { it.sen }
        months = days.mapIndexedNotNull { index, day ->
            (index / 7 to day.date).takeIf { day.inRange && (day.date == start || day.date.dayOfMonth == 1) }
        }
    }
}
