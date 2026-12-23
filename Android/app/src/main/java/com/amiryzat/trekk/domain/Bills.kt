package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.YearMonth

// Port of Subscription.swift and Bills.swift; change both.

enum class BillingCycle(val title: String, val chargesPerYear: Int) {
    WEEKLY("Weekly", 52), MONTHLY("Monthly", 12), QUARTERLY("3 Months", 4), SEMIANNUAL("6 Months", 2), YEARLY("Yearly", 1);

    /** A short month clamps the date without changing the chosen day. */
    fun next(date: LocalDate, billingDay: Int): LocalDate =
        if (this == WEEKLY) date.plusDays(7) else YearMonth.from(date).plusMonths(12L / chargesPerYear).on(billingDay)
}

enum class BillPayment(val title: String) { AUTOMATIC("Automatically"), ON_CHECK("When I tick it"), REMINDER("Reminder only") }

data class Subscription(
    override val id: String,
    val name: String = "",
    val amountSen: Long = 0,
    val logo: String? = null,
    val cycle: BillingCycle = BillingCycle.MONTHLY,
    /** The next cycle that hasn't been handled. Reopened cycles can be earlier: see [nextDate]. */
    val scheduled: LocalDate,
    val billingDay: Int = scheduled.dayOfMonth,
    val showsInBills: Boolean = false,
    val payment: BillPayment = BillPayment.REMINDER,
    val accountId: String? = null,
    val method: PaymentMethod? = null,
    val categoryId: String? = null,
    val latestPaymentId: String? = null,
    val reminderDates: List<LocalDate> = emptyList(),
    val reopenedDates: List<LocalDate> = emptyList(),
) : Record {
    val nextDate: LocalDate get() = reopenedDates.minOrNull()?.let { minOf(it, scheduled) } ?: scheduled

    fun billingDates(through: LocalDate): List<LocalDate> =
        (reopenedDates.filter { it <= through } + generateSequence(scheduled) { cycle.next(it, billingDay) }.takeWhile { it <= through }).distinct().sorted()

    companion object {
        /** Summed per year first, so the monthly total is rounded once. */
        fun monthlyTotal(all: List<Subscription>): Long = (all.sumOf { it.amountSen * it.cycle.chargesPerYear } + 6) / 12
    }
}

data class BillOccurrence(val subscription: Subscription, val date: LocalDate, val transaction: Transaction? = null, val reminderDone: Boolean = false) {
    val key get() = "${subscription.id}#$date"
    val isPaid get() = transaction != null || reminderDone
    val amountSen get() = transaction?.amountSen ?: subscription.amountSen
    val accountId get() = transaction?.accountId ?: subscription.accountId
}

data class Coverage(val accountId: String?, val totalSen: Long, val moneyInSen: Long)

class BillsMonth(val month: YearMonth, subscriptions: List<Subscription>, transactions: List<Transaction>) {
    val bills: List<BillOccurrence>
    /** Income and refunds. */
    val moneyInSen: Long
    /** Income, refunds and transfers in, per account. */
    val inflows: Map<String, Long>

    init {
        val end = month.atEndOfMonth()
        val confirmed = transactions.filter { it.status == Status.CONFIRMED }
        val paid = confirmed.filter { it.subscription != null }.groupBy { it.subscription!!.subscriptionId }
        bills = subscriptions.filter { it.showsInBills }.flatMap { s ->
            val byDate = mutableMapOf<LocalDate, BillOccurrence>()
            for (date in s.billingDates(end)) byDate[date] = BillOccurrence(s, date)
            for (date in s.reminderDates) byDate[date] = BillOccurrence(s, date, reminderDone = true)
            for (t in paid[s.id].orEmpty()) byDate[t.subscription!!.date] = BillOccurrence(s, t.subscription.date, t)
            byDate.values.filter { YearMonth.from(it.date) == month }
        }.sortedWith(compareBy({ it.date }, { it.subscription.name }, { it.subscription.id }))
        var outside = 0L
        val perAccount = mutableMapOf<String, Long>()
        for (t in confirmed) {
            if (YearMonth.from(Ledger.day(t.occurredAt)) != month) continue
            val sen = t.amountSen ?: continue
            when (t.type) {
                TransactionType.INCOME, TransactionType.REFUND -> { outside += sen; perAccount.merge(t.accountId, sen, Long::plus) }
                TransactionType.TRANSFER -> t.destinationId?.let { perAccount.merge(it, sen, Long::plus) }
                else -> {}
            }
        }
        moneyInSen = outside
        inflows = perAccount
    }

    val totalSen get() = bills.sumOf { it.amountSen }
    val paidSen get() = bills.filter { it.isPaid }.sumOf { it.amountSen }
    val remainingSen get() = totalSen - paidSen
    val coverage get() = bills.groupBy { it.accountId }.map { (id, mine) -> Coverage(id, mine.sumOf { it.amountSen }, inflows[id] ?: 0) }
}
