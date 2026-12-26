package com.amiryzat.trekk.domain

import java.time.LocalDate

// Port of MoneyPlan.swift; change both, words included.

/** How the month's income is meant to be shared out. One for the whole account. [incomeSen]: the user's own figure for a month; null uses the income recorded in it. */
data class MoneyPlan(override val id: String = MoneyPlan.id, val needsPercent: Int = 50, val wantsPercent: Int = 30, val savingsPercent: Int = 20, val incomeSen: Long? = null) : Record {
    val isValid get() = minOf(needsPercent, wantsPercent, savingsPercent) >= 0 && needsPercent + wantsPercent + savingsPercent == 100

    companion object {
        val id = stableId("moneyPlan")

        /** Every phone picks the same one, should there ever be two. */
        fun current(plans: List<MoneyPlan>) = plans.filter { it.isValid }.minWithOrNull(compareBy({ it.id != id }, { it.id })) ?: MoneyPlan()

        /** What Trekk assumes for its own default categories until the user decides. Never stored. */
        fun suggestion(name: String): Boolean? = when (CategoryRules.categoryKey(name)) {
            "food", "groceries", "transport", "bills", "health", "home", "education", "family", "finance" -> true
            "subscriptions", "shopping", "entertainment", "personal care", "travel", "gifts donations" -> false
            else -> null
        }
    }
}

/** True a need, false a want, null not decided. */
val Category.countsAsNeed: Boolean? get() = extra.isNeed ?: MoneyPlan.suggestion(name)

/** One month measured against the plan. */
class MoneyPlanMonth(plan: MoneyPlan, month: LocalDate, transactions: Collection<Transaction>, categories: List<Category>) {
    val incomeSen: Long
    val needsSen: Long
    val wantsSen: Long
    /** Spending in categories that are neither yet, or without a category. */
    val undecidedSen: Long
    val needsTargetSen: Long
    val wantsTargetSen: Long
    val savingsTargetSen: Long
    /** Income minus all spending. */
    val savedSen get() = incomeSen - needsSen - wantsSen - undecidedSen

    init {
        val kinds = categories.associate { it.id to it.countsAsNeed }
        val period = ReportPeriod.of(ReportPeriod.Kind.MONTH, month)
        val rows = transactions.filter { it.occurredAt in period }
        val sums = rows.groupBy { kinds[it.categoryId] }.mapValues { (_, all) -> all.sumOf(Ledger::spendingSen) }
        incomeSen = plan.incomeSen ?: rows.sumOf { it.incomeSen }
        needsSen = sums[true] ?: 0
        wantsSen = sums[false] ?: 0
        undecidedSen = sums[null] ?: 0
        needsTargetSen = incomeSen * plan.needsPercent / 100
        wantsTargetSen = incomeSen * plan.wantsPercent / 100
        savingsTargetSen = incomeSen - needsTargetSen - wantsTargetSen // the odd sen goes here, so the three add up
    }
}
