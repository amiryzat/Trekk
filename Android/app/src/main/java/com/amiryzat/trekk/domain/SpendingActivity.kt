package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.YearMonth
import kotlin.math.sqrt

/** Calendar view of Statistics' already filtered report. Twin of SpendingActivity.swift. */
class SpendingActivity(report: Report, val today: LocalDate = Ledger.today()) {
    data class Day(val date: LocalDate, val inPeriod: Boolean, val future: Boolean, val sen: Long, val count: Int, val level: Float)
    private data class Amount(var sen: Long = 0, var count: Int = 0)
    val period = report.period
    val total = report.totals.spendingSen
    private val daily = buildMap {
        for (payment in report.rows) {
            val sen = Ledger.spendingSen(payment)
            if (sen == 0L) continue
            val amount = getOrPut(Ledger.day(payment.occurredAt)) { Amount() }
            amount.sen += sen
            amount.count++
        }
    }
    private val peak = (daily.asSequence().filter { it.key <= today }.maxOfOrNull { it.value.sen } ?: 0).coerceAtLeast(1)
    val firstMonth: YearMonth = YearMonth.from(period.start)
    val lastMonth: YearMonth = YearMonth.from(period.lastDay)
    val defaultMonth: YearMonth = YearMonth.from(today.coerceIn(period.start, period.lastDay))

    fun days(month: YearMonth): List<Day> {
        val first = month.atDay(1)
        val lead = first.dayOfWeek.value - 1
        val start = first.minusDays(lead.toLong())
        val count = (lead + month.lengthOfMonth() + 6) / 7 * 7
        return List(count) { offset ->
            val date = start.plusDays(offset.toLong())
            val included = date >= first && date <= month.atEndOfMonth() && date in period
            val amounts = daily[date].takeIf { included }
            val sen = amounts?.sen ?: 0
            Day(date, included, date > today, sen, amounts?.count ?: 0, if (date > today) 0f else sqrt(sen.coerceAtLeast(0).toDouble() / peak).toFloat())
        }
    }
}
