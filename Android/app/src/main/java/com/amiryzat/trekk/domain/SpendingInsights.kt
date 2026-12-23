package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.YearMonth
import kotlin.math.abs

enum class InsightKind { RISING_CATEGORY, UNUSUAL_PURCHASE, BILL_CLUSTER, RECURRING_EXPENSE, LOW_CASH }

/** A pattern found by plain code. Every figure in it comes from the user's own records. */
data class Insight(val kind: InsightKind, val title: String, val figures: List<String>, val period: String, val assumptions: List<String>)

/** Port of SpendingInsights.swift; change both. The thresholds are the ones shown to the user. */
object SpendingInsights {
    private const val risingPercent = 25
    private const val risingMinimumSen = 5_000L
    private const val unusualMultiple = 3
    private const val unusualMinimumSen = 5_000L
    private const val unusualSampleSize = 10

    /** [notEnoughData]: what could not be checked, and why. */
    data class Result(val insights: List<Insight>, val notEnoughData: List<String>)

    fun build(transactions: List<Transaction>, categories: List<Category>, upcoming: List<CashEvent>, forecast: CashForecast?, today: LocalDate): Result {
        val confirmed = transactions.filter { it.status == Status.CONFIRMED && it.amountSen != null }
        val tomorrow = today.plusDays(1)
        fun ago(days: Long) = tomorrow.minusDays(days)
        fun range(from: LocalDate, to: LocalDate) = "${from.short} – ${to.minusDays(1).short}"
        fun List<Transaction>.between(from: LocalDate, to: LocalDate) = filter { it.occurredAt >= from.startMs && it.occurredAt < to.startMs }
        val f = Money::format
        val found = mutableListOf<Insight>()
        val missing = mutableListOf<String>()
        val earliest = confirmed.minOfOrNull { it.occurredAt }?.let(Ledger::day)

        // Rising categories: last 30 days against the 30 before.
        if (earliest != null && earliest < ago(60)) {
            val names = categories.associate { it.id to it.name }
            fun net(rows: List<Transaction>) = rows.groupBy { names[it.categoryId] ?: "Uncategorised" }.mapValues { (_, all) -> all.sumOf(Ledger::spendingSen) }
            val before = net(confirmed.between(ago(60), ago(30)))
            net(confirmed.between(ago(30), tomorrow)).mapNotNull { (name, now) ->
                val old = before[name] ?: 0
                Triple(name, old, now).takeIf { old > 0 && now - old >= risingMinimumSen && now * 100 >= old * (100 + risingPercent) }
            }.sortedByDescending { it.third - it.second }.take(3).forEach { (name, old, now) ->
                found += Insight(InsightKind.RISING_CATEGORY, "$name spending is up",
                    listOf("Last 30 days: ${f(now)}", "30 days before: ${f(old)}", "Change: +${f(now - old)} (+${(now - old) * 100 / old}%)"),
                    range(ago(60), tomorrow), listOf("Net of refunds. Flagged when up at least $risingPercent% and ${f(risingMinimumSen)}."))
            }
        } else missing += "Rising categories need at least 60 days of history."

        // Unusually high purchases: last 30 days against the median of the 90 days before.
        val expenses = confirmed.filter { it.type == TransactionType.EXPENSE && it.counts }
        val sample = expenses.between(ago(120), ago(30)).map { it.amountSen!! }.sorted()
        if (sample.size >= unusualSampleSize) {
            val median = if (sample.size % 2 == 1) sample[sample.size / 2] else (sample[sample.size / 2 - 1] + sample[sample.size / 2]) / 2
            val threshold = maxOf(median * unusualMultiple, unusualMinimumSen)
            expenses.filter { it.occurredAt >= ago(30).startMs && it.amountSen!! >= threshold }.sortedByDescending { it.amountSen }.take(3).forEach { t ->
                found += Insight(InsightKind.UNUSUAL_PURCHASE, "${t.merchant ?: t.note ?: "An expense"} was unusually high",
                    listOf("Amount: ${f(t.amountSen!!)} on ${Ledger.day(t.occurredAt).short}", "Typical expense: ${f(median)} (median of ${sample.size})"),
                    range(ago(120), tomorrow), listOf("Flagged at $unusualMultiple× the typical expense and at least ${f(unusualMinimumSen)}."))
            }
        } else missing += "Unusual purchases need at least $unusualSampleSize expenses from 30 to 120 days ago."

        // The busiest 7 days of payments in the next 30.
        val outgoing = upcoming.filter { it.amountSen < 0 && it.date >= today && it.date < today.plusDays(30) }
        outgoing.map { first -> first.date to outgoing.filter { it.date >= first.date && it.date < first.date.plusDays(7) } }
            .filter { it.second.size >= 3 }.maxByOrNull { (_, events) -> -events.sumOf { it.amountSen } }?.let { (from, events) ->
                val estimated = -events.filter { it.estimated }.sumOf { it.amountSen }
                found += Insight(InsightKind.BILL_CLUSTER, "${events.size} payments fall within one week",
                    listOf("Total: ${f(-events.sumOf { it.amountSen })}") + listOfNotNull("Of which estimated: ${f(estimated)}".takeIf { estimated > 0 }) +
                        events.map { "${it.label}: ${f(-it.amountSen)} on ${it.date.short}" },
                    range(from, from.plusDays(7)), listOf("From recurring items, subscriptions and PayLater instalments in Trekk."))
            }

        // Same merchant in at least 3 of the last 4 months, amounts within 10%.
        if (earliest != null && earliest < ago(90)) {
            val first = today.withDayOfMonth(1).minusMonths(3)
            expenses.filter { it.occurredAt >= first.startMs }.groupBy { CategoryRules.merchantKey(it.merchant).orEmpty() }.mapNotNull { (key, items) ->
                val amounts = items.map { it.amountSen!! }.sorted()
                val median = amounts[amounts.size / 2]
                val months = items.map { YearMonth.from(Ledger.day(it.occurredAt)) }.toSet().size
                Triple(items[0].merchant ?: key, median, months).takeIf { key.isNotEmpty() && months >= 3 && amounts.all { abs(it - median) * 10 <= median } }
            }.sortedByDescending { it.second }.take(5).forEach { (name, median, months) ->
                found += Insight(InsightKind.RECURRING_EXPENSE, "$name looks recurring", listOf("About ${f(median)} each time", "Seen in $months of the last 4 months"),
                    range(first, tomorrow), listOf("Same merchant name with amounts within 10% of the typical amount."))
            }
        } else missing += "Recurring expenses need at least 90 days of history."

        forecast?.bufferBreaches?.firstOrNull()?.let { first ->
            val low = forecast.lowest
            found += Insight(InsightKind.LOW_CASH, if (low.balanceSen < 0) "Cash may run out" else "Cash may dip below your buffer",
                listOf("First below buffer: ${first.short}", "Lowest: ${f(low.balanceSen)} on ${low.date.short}", "Buffer: ${f(forecast.bufferSen)}"),
                range(today, today.plusDays(forecast.days.size.toLong())),
                listOf("Starts from your bank, cash and e-wallet balances.",
                    if (forecast.assumesIncome) "Includes income from More → Recurring." else "No expected income is set up.",
                    "Estimated instalments are included; possible late fees are not."))
        }
        if (confirmed.isEmpty()) missing.add(0, "There are no confirmed transactions yet.")
        return Result(found, missing)
    }
}
