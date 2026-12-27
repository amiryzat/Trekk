package com.amiryzat.trekk.domain

import java.time.LocalDate

// Port of CashForecast.swift; change both.

/** Money expected to move on one day. Negative is money out. [estimated]: worked out by Trekk, not entered by the user. */
data class CashEvent(val date: LocalDate, val amountSen: Long, val label: String, val estimated: Boolean = false)
data class CashDay(val date: LocalDate, val balanceSen: Long)

/** Day by day from today: the start balance, each day's events and an even share of monthly essential spending. */
class CashForecast(today: LocalDate, val startBalanceSen: Long, events: List<CashEvent>, essentialMonthlySen: Long, val bufferSen: Long, horizonDays: Int) {
    val events = events.sortedBy { it.date }
    val days: List<CashDay>
    val assumesIncome = events.any { it.amountSen > 0 }

    init {
        val byDay = events.groupBy { maxOf(it.date, today) }
        var balance = startBalanceSen
        days = (0L until maxOf(horizonDays, 1)).map { offset ->
            val day = today.plusDays(offset)
            balance += byDay[day].orEmpty().sumOf { it.amountSen }
            // The exact share for this day, so a month's shares add up to the monthly amount.
            if (essentialMonthlySen > 0) balance -= essentialMonthlySen * day.dayOfMonth / day.lengthOfMonth() -
                essentialMonthlySen * (day.dayOfMonth - 1) / day.lengthOfMonth()
            CashDay(day, balance)
        }
    }

    val lowest: CashDay get() = days.minWith(compareBy({ it.balanceSen }, { it.date }))
    val endBalanceSen get() = days.last().balanceSen
    val bufferBreaches get() = days.filter { it.balanceSen < bufferSen }.map { it.date }
    /** Days that end below zero, even if the month ends positive. */
    val shortfalls get() = days.filter { it.balanceSen < 0 }.map { it.date }

    companion object {
        /** Money the user holds now: every account except PayLater and credit cards. */
        fun cashAccounts(accounts: List<Account>) = accounts.filter { it.provider != Provider.PAYLATER && it.provider != Provider.CREDIT_CARD }
        fun cashBalanceSen(accounts: List<Account>, transactions: List<Transaction>) = cashAccounts(accounts).sumOf { Ledger.balanceSen(it, transactions) }

        fun events(today: LocalDate, end: LocalDate, recurring: List<RecurringItem>, subscriptions: List<Subscription>, payLater: PayLaterLedger): List<CashEvent> =
            recurring.filter { it.isRunning && (it.type == TransactionType.INCOME || it.type == TransactionType.EXPENSE) }.flatMap { item ->
                val income = item.type == TransactionType.INCOME
                val label = item.merchant ?: item.note ?: if (income) "Income" else "Recurring expense"
                generateSequence(item.nextDue) { item.nextDate(it) }.takeWhile { it <= end }.filter { it >= today }
                    .map { CashEvent(it, if (income) item.amountSen else -item.amountSen, label) }.toList()
            } + subscriptions.filter { it.amountSen > 0 }.flatMap { s -> s.billingDates(end).filter { it >= today }.map { CashEvent(it, -s.amountSen, s.name) } } +
                // Overdue amounts are still owed, so they count from today.
                payLater.lines.filter { it.remainingSen > 0 && it.due <= end }.map { CashEvent(maxOf(it.due, today), -it.remainingSen, it.item, it.isEstimate) }
    }
}
