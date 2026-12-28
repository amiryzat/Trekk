package com.amiryzat.trekk.domain

import java.time.LocalDate
import java.time.temporal.ChronoUnit

// Port of BudgetPlan.swift; change both. Budgets with a period, when to warn about them, and savings goals with a
// deadline or automatic saving.

val budgetPeriods = listOf(RepeatCycle.DAILY, RepeatCycle.WEEKLY, RepeatCycle.FORTNIGHTLY, RepeatCycle.MONTHLY, RepeatCycle.YEARLY)

fun budgetExtra(period: RepeatCycle, days: List<Int>? = null) = BudgetExtra(period.takeIf { it != RepeatCycle.MONTHLY && it != RepeatCycle.DAILY },
    if (period == RepeatCycle.DAILY) true else null, days?.takeIf { period == RepeatCycle.DAILY && it.size != 7 })

/** Daily when the limit is for one day. Anything this version doesn't offer is monthly. */
val BudgetExtra.period: RepeatCycle get() = if (perDay == true) RepeatCycle.DAILY else cycle?.takeIf { it in budgetPeriods } ?: RepeatCycle.MONTHLY

/** How a budget is doing in the period around one date. */
data class BudgetStatus(
    val period: RepeatCycle,
    val start: LocalDate,
    /** The first day after it. */
    val end: LocalDate,
    val limitSen: Long,
    /** Net of refunds. Can be negative. */
    val spentSen: Long,
    /** Without taking refunds off. */
    val paidSen: Long,
    /** Days left to spend on, with today. */
    val daysLeft: Int,
    /** Today isn't one of the chosen days of a daily budget, so nothing counts. */
    val isRestDay: Boolean = false,
    /** When the newest payment in it was recorded or changed. */
    val lastEdit: Long? = null,
) {
    val remainingSen get() = limitSen - spentSen
    /** What is safe to spend per remaining day. */
    val perDaySen get() = maxOf(0, remainingSen) / maxOf(1, daysLeft)

    operator fun contains(day: LocalDate) = day >= start && day < end

    /** "this month" */
    val `when` get() = when (period) {
        RepeatCycle.DAILY -> "today"
        RepeatCycle.WEEKLY -> "this week"
        RepeatCycle.FORTNIGHTLY -> "these 2 weeks"
        RepeatCycle.YEARLY -> "this year"
        else -> "this month"
    }

    /** Near from the first warning on. */
    enum class Health { FINE, NEAR, OVER }
    val health get() = if (remainingSen < 0) Health.OVER else if (!isRestDay && BudgetPlan.level(spentSen, limitSen) > 0) Health.NEAR else Health.FINE

    /** What a budget's card says below the amount spent. The longer one, where there is room, adds the limit or the period. */
    val line get() = if (isRestDay) "No limit today" else "${Money.format(kotlin.math.abs(remainingSen))} ${if (remainingSen < 0) "over" else "left"}"
    val longLine get() = when {
        isRestDay -> line
        period != RepeatCycle.MONTHLY -> "$line $`when`"
        else -> "$line${if (remainingSen < 0) "" else " of"} ${Money.format(limitSen).removeSuffix(".00")}"
    }

    /** The same in one sentence, for screen readers. */
    val note: String get() {
        if (isRestDay) return "No limit today"
        val place = if (period == RepeatCycle.MONTHLY) "" else `when`.replaceFirstChar(Char::uppercase) + " · "
        return place + when {
            remainingSen < 0 -> "Over by ${Money.format(-remainingSen)}"
            period == RepeatCycle.DAILY -> "${Money.format(remainingSen)} left"
            daysLeft == 1 -> "${Money.format(remainingSen)} left for the last day"
            else -> "${Money.format(perDaySen)} a day for $daysLeft days"
        }
    }
}

/** What was last seen of a budget, so each warning is given once. [setup]: the limit and period it was seen with; a changed budget starts again. */
data class BudgetMemory(val setup: String, val start: LocalDate, val level: Int)

data class BudgetOrder(val ids: List<String>) : Record {
    override val id get() = BudgetOrder.id

    companion object { val id = stableId("budgetOrder") }
}

object BudgetPlan {
    /** A payment counts as new this long after it was recorded. Older ones came with a sync, and the phone that recorded them warned. */
    const val freshMs = 10 * 60_000L
    /** More budgets than this fold behind Show more. */
    const val shownFirst = 3

    /** How many stand beside each other in each row, for this many budgets: three share one row, else two. A last single one is as wide as the card. */
    fun rows(count: Int, atMost: Int = 3): List<Int> = minOf(if (count == 3) 3 else 2, atMost).let { each -> (0 until count step each).map { minOf(each, count - it) } }

    /** First day, and the first day after it. */
    fun window(period: RepeatCycle, day: LocalDate): Pair<LocalDate, LocalDate> = when (period) {
        RepeatCycle.DAILY -> day to day.plusDays(1)
        RepeatCycle.WEEKLY -> Ledger.period(TrendRange.WEEK, day)
        RepeatCycle.FORTNIGHTLY -> {
            // Counted from Monday 1 January 2001, so every phone has the same two weeks.
            val monday = Ledger.period(TrendRange.WEEK, day).first
            val start = if (ChronoUnit.WEEKS.between(LocalDate.of(2001, 1, 1), monday) % 2 == 0L) monday else monday.minusDays(7)
            start to start.plusDays(14)
        }
        RepeatCycle.YEARLY -> Ledger.period(TrendRange.YEAR, day)
        else -> Ledger.period(TrendRange.MONTH, day)
    }

    fun status(budget: Budget, day: LocalDate, transactions: Collection<Transaction>): BudgetStatus {
        val period = budget.extra.period
        val (start, end) = window(period, day)
        val days = budget.extra.days.orEmpty()
        val status = BudgetStatus(period, start, end, budget.limitSen, 0, 0, ChronoUnit.DAYS.between(day, end).toInt(),
            period == RepeatCycle.DAILY && days.isNotEmpty() && day.dayOfWeek.value !in days)
        var spent = 0L
        var paid = 0L
        var last: Long? = null
        for (t in payments(budget, status, transactions)) {
            val sen = Ledger.spendingSen(t)
            spent += sen
            if (sen > 0) { paid += sen; last = maxOf(last ?: t.updatedAt, t.updatedAt) }
        }
        return status.copy(spentSen = spent, paidSen = paid, lastEdit = last)
    }

    /** What is in [status]: together these are what was spent. */
    fun payments(budget: Budget, status: BudgetStatus, transactions: Collection<Transaction>): List<Transaction> {
        if (status.isRestDay) return emptyList()
        val from = status.start.startMs
        val to = status.end.startMs
        return transactions.filter { Ledger.spendingSen(it) != 0L && (budget.categoryId == null || it.categoryId == budget.categoryId) && it.occurredAt in from until to }
    }

    fun level(sen: Long, limitSen: Long): Int = when {
        sen > limitSen -> 101
        sen == limitSen -> 100
        sen >= limitSen - limitSen / 5 -> 80
        else -> 0
    }

    /** What to remember, and whether to warn now. The first look at a budget, and at one that was changed, only remembers. */
    fun check(budget: Budget, status: BudgetStatus, memory: BudgetMemory?, now: Long): Pair<BudgetMemory, Boolean> {
        val setup = "${budget.categoryId.orEmpty()}|${budget.limitSen}|${status.period.wire}|${budget.extra.days.orEmpty().sorted()}"
        val level = level(status.spentSen, status.limitSen)
        if (memory?.setup != setup) return BudgetMemory(setup, status.start, level) to false
        // A refund doesn't bring an earlier warning back. A payment that was removed, or became a transfer, does.
        val given = if (memory.start == status.start) minOf(if (memory.level == 95) 80 else memory.level, level(status.paidSen, status.limitSen)) else 0
        return BudgetMemory(setup, status.start, maxOf(level, given)) to (level > given && status.lastEdit != null && status.lastEdit > now - freshMs)
    }

    /** Title and text. */
    fun warning(name: String, status: BudgetStatus): Pair<String, String> {
        val left = status.remainingSen
        if (left < 0) return "Budget exceeded" to "$name · ${Money.format(-left)} over"
        if (left == 0L) return "Budget limit reached" to "$name · ${Money.format(status.limitSen)} used"
        val percent = status.spentSen * 100 / status.limitSen
        return "Approaching budget limit" to "$name · $percent% used, ${Money.format(left)} left"
    }
}

object GoalPlan {
    /** Months to save in before the deadline, counting a part of a month as one. At least 1. */
    fun monthsLeft(deadline: LocalDate, today: LocalDate): Int =
        maxOf(1, (deadline.year - today.year) * 12 + deadline.monthValue - today.monthValue + if (deadline.dayOfMonth > today.dayOfMonth) 1 else 0)

    /** What to save each month to get there in time, rounded up. */
    fun monthlySen(targetSen: Long, savedSen: Long, deadline: LocalDate, today: LocalDate): Long {
        val months = monthsLeft(deadline, today)
        return (maxOf(0, targetSen - savedSen) + months - 1) / months
    }

    /**
     * The goal after every automatic saving that is due, or null when none is. It stops at the target; the dates move on,
     * so a target raised later doesn't bring the old ones back.
     */
    fun saved(goal: SavingsGoal, today: LocalDate): SavingsGoal? {
        val amount = goal.extra.autoSen?.takeIf { it > 0 } ?: return null
        val cycle = goal.extra.autoCycle ?: return null
        var next = goal.extra.autoNext?.takeIf { it <= today } ?: return null
        val day = goal.extra.autoDay ?: next.dayOfMonth
        var saved = goal.savedSen
        while (next <= today) {
            saved += minOf(amount, maxOf(0, goal.targetSen - saved))
            next = cycle.next(next, day)
        }
        return goal.copy(savedSen = saved, extra = goal.extra.copy(autoNext = next))
    }
}
