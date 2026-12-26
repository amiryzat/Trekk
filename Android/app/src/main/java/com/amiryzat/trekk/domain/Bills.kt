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

enum class BillPayment(val title: String) {
    AUTOMATIC("Automatically"), ON_CHECK("When I tick it"), REMINDER("Reminder only");

    /** The one line under the choice. */
    fun note(hasAccount: Boolean) = when {
        this == REMINDER -> "No expense is recorded. Good when your bank alert logs it."
        !hasAccount -> "Choose an account to record the expense."
        this == AUTOMATIC -> "Recorded on its due date, once Trekk is open."
        else -> "Recorded when you tick it in Bills."
    }
}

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
    val extra: SubscriptionExtra = SubscriptionExtra(),
) : Record {
    val nextDate: LocalDate get() = reopenedDates.minOrNull()?.let { minOf(it, scheduled) } ?: scheduled

    /** Records its own payments. Never when the amount has to be asked for. */
    val isAutomatic get() = showsInBills && payment == BillPayment.AUTOMATIC && accountId != null && extra.varies != true
    /** Ticking it needs an amount first. */
    val asksAmount get() = extra.varies == true && payment != BillPayment.REMINDER
    fun hasEnded(today: LocalDate = Ledger.today()): Boolean = extra.endsOn?.let { it < today || nextDate > it } ?: false
    /** The usual amount, when there is one. */
    val amountText get() = if (extra.varies != true) Money.format(amountSen) else if (amountSen > 0) "About ${Money.format(amountSen)}" else "Changes"

    fun billingDates(limit: LocalDate): List<LocalDate> {
        val through = minOf(limit, extra.endsOn ?: limit)
        return (reopenedDates.filter { it <= through } + generateSequence(scheduled) { cycle.next(it, billingDay) }.takeWhile { it <= through }).distinct().sorted()
    }

    companion object {
        /** Summed per year first, so the monthly total is rounded once. */
        fun monthlyTotal(all: List<Subscription>, today: LocalDate = Ledger.today()): Long = (all.filter { !it.hasEnded(today) }.sumOf { it.amountSen * it.cycle.chargesPerYear } + 6) / 12
    }
}

// MARK: Recurring items

/** What every app version understands. Anything else is stored as not active, see RecurringExtra. */
val RecurringItem.isPlainMonthly get() = (extra.cycle ?: RepeatCycle.MONTHLY) == RepeatCycle.MONTHLY && (type == TransactionType.EXPENSE || type == TransactionType.INCOME)
/** Read this, never isActive. */
val RecurringItem.isRunning get() = if (isPlainMonthly) isActive else extra.active == true
fun RecurringItem.running(on: Boolean) = copy(isActive = isPlainMonthly && on, extra = extra.copy(active = on.takeIf { !isPlainMonthly }))
/** Whether a daily item leaves this day out. */
fun RecurringItem.skips(date: LocalDate) = extra.cycle == RepeatCycle.DAILY && extra.skipDays?.let { it.size < 7 && date.dayOfWeek.value in it } == true
fun RecurringItem.nextDate(after: LocalDate): LocalDate = generateSequence((extra.cycle ?: RepeatCycle.MONTHLY).next(after, dayOfMonth)) { it.plusDays(1) }.first { !skips(it) }
/** The average for one month, rounded once. */
val RecurringItem.monthlySen: Long get() {
    val perYear = when (extra.cycle) {
        RepeatCycle.DAILY -> 365; RepeatCycle.WEEKLY -> 52; RepeatCycle.FORTNIGHTLY -> 26; RepeatCycle.QUARTERLY -> 4
        RepeatCycle.SEMIANNUAL -> 2; RepeatCycle.YEARLY -> 1; RepeatCycle.MONTHLY, null -> 12
    }
    val kept = if (extra.cycle == RepeatCycle.DAILY) 7 - (extra.skipDays?.size ?: 0) else 7
    return (amountSen * perYear * kept + 42) / 84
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
                TransactionType.INCOME, TransactionType.REFUND -> { if (t.counts) outside += sen; perAccount.merge(t.accountId, sen, Long::plus) }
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
