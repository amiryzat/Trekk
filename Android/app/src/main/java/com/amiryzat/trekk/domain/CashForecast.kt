package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.YearMonth
import java.time.temporal.ChronoUnit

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
            recurring.filter { it.isActive && (it.type == TransactionType.INCOME || it.type == TransactionType.EXPENSE) }.flatMap { item ->
                val income = item.type == TransactionType.INCOME
                val label = item.merchant ?: item.note ?: if (income) "Income" else "Recurring expense"
                generateSequence(item.nextDue) { nextMonthly(it, item.dayOfMonth) }.takeWhile { it <= end }.filter { it >= today }
                    .map { CashEvent(it, if (income) item.amountSen else -item.amountSen, label) }.toList()
            } + subscriptions.flatMap { s -> s.billingDates(end).filter { it >= today }.map { CashEvent(it, -s.amountSen, s.name) } } +
                // Overdue amounts are still owed, so they count from today.
                payLater.lines.filter { it.remainingSen > 0 && it.due <= end }.map { CashEvent(maxOf(it.due, today), -it.remainingSen, it.item, it.isEstimate) }

        fun nextMonthly(date: LocalDate, day: Int): LocalDate = YearMonth.from(date).plusMonths(1).on(day)
    }
}

enum class Verdict(val title: String) {
    AFFORDABLE("Affordable with buffer"), TIGHT("Tight"), SHORTFALL("Shortfall projected"), UNKNOWN("Insufficient information")
}

data class Proposal(val priceSen: Long = 0, val provider: PayLaterProvider = PayLaterProvider.SPAYLATER, val tenure: Int = 3,
    /** Fees and tax shown at checkout. They replace the estimate. */ val checkoutFeesSen: Long? = null,
    val customMonthlyRateBasisPoints: Int = 0,
    /** 3-month plans at Shopee marketplace checkout can show 0% profit. */ val shopeeZeroProfit: Boolean = false,
    val firstDue: LocalDate) {
    val isEstimate get() = checkoutFeesSen == null
    val feeSen: Long get() {
        checkoutFeesSen?.let { return it }
        val rule = provider.rule ?: return PayLaterMath.estimatedCharges(priceSen, tenure, customMonthlyRateBasisPoints, 0, false).feeSen
        val free = tenure in rule.freeTenures || (provider == PayLaterProvider.SPAYLATER && tenure == 3 && shopeeZeroProfit)
        return PayLaterMath.estimatedCharges(priceSen, tenure, rule.monthlyRateBasisPoints, rule.taxBasisPoints, free).totalSen
    }
    val schedule get() = PayLaterMath.schedule(priceSen + feeSen, tenure, firstDue)
}

class Affordability(proposal: Proposal, today: LocalDate, cashBalanceSen: Long, hasCashAccount: Boolean, existing: List<CashEvent>,
    essentialMonthlySen: Long, bufferSen: Long) {
    val schedule = proposal.schedule
    val extraCostSen = proposal.feeSen
    val feesAreEstimate = proposal.isEstimate
    val baseline: CashForecast
    val withProposal: CashForecast
    val verdict: Verdict
    /** Each reason states the numbers behind the verdict. */
    val reasons: List<String>

    init {
        // Past the last instalment, so a shortfall right after it still shows.
        val last = schedule.maxOfOrNull { it.due } ?: today
        val horizon = (ChronoUnit.DAYS.between(today, last) + 31).coerceIn(90, 800).toInt()
        val known = existing.filter { it.date <= today.plusDays(horizon.toLong()) }
        val added = schedule.map { CashEvent(it.due, -it.amountSen, "Proposed instalment ${it.number}", feesAreEstimate) }
        baseline = CashForecast(today, cashBalanceSen, known, essentialMonthlySen, bufferSen, horizon)
        withProposal = CashForecast(today, cashBalanceSen, known + added, essentialMonthlySen, bufferSen, horizon)
        val low = withProposal.lowest
        val f = Money::format
        val why = mutableListOf(
            "Cash now: ${f(cashBalanceSen)} across bank, cash and e-wallet accounts. PayLater and credit limits are not counted as money you have.",
            "Proposal: ${schedule.size} instalment${if (schedule.size == 1) "" else "s"} totalling ${f(proposal.priceSen + extraCostSen)}, including ${f(extraCostSen)} in fees (${if (feesAreEstimate) "estimated" else "from checkout"}).",
            "Lowest projected balance: ${f(low.balanceSen)} on ${low.date.short}, against a buffer of ${f(bufferSen)}.",
            "Without this purchase the lowest balance would be ${f(baseline.lowest.balanceSen)}; the proposal lowers it by ${f(baseline.lowest.balanceSen - low.balanceSen)}.")
        if (!withProposal.assumesIncome) why += "No expected income is set up (More → Recurring), so the forecast assumes none arrives."
        why += if (essentialMonthlySen > 0) "Essential spending of ${f(essentialMonthlySen)} a month is spread evenly across each day."
            else "No essential spending is set, so day-to-day spending outside recurring items is not included."
        val (result, first) = when {
            proposal.priceSen <= 0 || schedule.isEmpty() -> Verdict.UNKNOWN to "Enter a price and tenure to check."
            !hasCashAccount -> Verdict.UNKNOWN to "Add a bank, cash or e-wallet account with its balance first."
            low.balanceSen >= bufferSen -> Verdict.AFFORDABLE to null
            // Without known income, a dip below the buffer may just be missing payday data.
            !withProposal.assumesIncome -> Verdict.UNKNOWN to "The balance falls below your buffer, but no income dates are known, so Trekk can't tell whether payday covers it."
            low.balanceSen < 0 -> Verdict.SHORTFALL to "Balance first goes below RM0.00 on ${withProposal.shortfalls.first().short}."
            else -> Verdict.TIGHT to "Balance first drops below your buffer on ${withProposal.bufferBreaches.first().short}."
        }
        verdict = result
        reasons = listOfNotNull(first) + why
    }
}
