package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** The same cases as BudgetPlanTests.swift. All data is synthetic. */
class BudgetPlanTest {
    private fun day(y: Int, m: Int, d: Int) = LocalDate.of(y, m, d)
    private fun budget(sen: Long, period: RepeatCycle, days: List<Int>? = null) = Budget("b", null, sen, 0, 0, budgetExtra(period, days))
    private var count = 0
    private fun spent(sen: Long, on: LocalDate, type: TransactionType = TransactionType.EXPENSE, hour: Int = 0) =
        (on.startMs + hour * 3_600_000L).let { Transaction("t${count++}", type, sen, it, "a", createdAt = it, updatedAt = it) }

    @Test fun periods() {
        val date = day(2026, 12, 23) // a Wednesday
        assertEquals(day(2026, 12, 21) to day(2026, 12, 28), BudgetPlan.window(RepeatCycle.WEEKLY, date))
        assertEquals(day(2026, 12, 14) to day(2026, 12, 28), BudgetPlan.window(RepeatCycle.FORTNIGHTLY, date))
        assertEquals(day(2026, 12, 1) to day(2027, 1, 1), BudgetPlan.window(RepeatCycle.MONTHLY, date))
        assertEquals(day(2026, 1, 1) to day(2027, 1, 1), BudgetPlan.window(RepeatCycle.YEARLY, date))
        assertEquals(day(2026, 12, 28), BudgetPlan.window(RepeatCycle.FORTNIGHTLY, day(2026, 12, 28)).first)
        assertEquals(BudgetExtra(), budgetExtra(RepeatCycle.MONTHLY)) // an ordinary budget is stored as before
    }

    @Test fun countsOnlyItsOwnPeriod() {
        val now = day(2026, 12, 23)
        val rows = listOf(spent(4_000, day(2026, 12, 21)), spent(500, day(2026, 12, 22), TransactionType.REFUND), spent(9_000, day(2026, 12, 20), hour = 23), spent(9_000, day(2026, 12, 28)))
        val week = BudgetPlan.status(budget(10_000, RepeatCycle.WEEKLY), now, rows)
        assertEquals(listOf(3_500L, 6_500L, 5L, 1_300L), listOf(week.spentSen, week.remainingSen, week.daysLeft.toLong(), week.perDaySen))
        assertEquals("This week · RM13.00 a day for 5 days", week.note)
        assertEquals(listOf("RM65.00 left", "RM65.00 left this week", BudgetStatus.Health.FINE), week.run { listOf(line, longLine, health) })
        assertEquals(BudgetStatus.Health.NEAR, week.copy(spentSen = week.limitSen * 8 / 10).health)
        assertEquals("RM65.00 left of RM100", week.copy(period = RepeatCycle.MONTHLY).longLine)
        val month = week.copy(period = RepeatCycle.MONTHLY, limitSen = 10_050)
        assertEquals("RM65.50 left of RM100.50", month.longLine)
        assertEquals(listOf("RM2.50 over", "RM2.50 over RM100.50", BudgetStatus.Health.OVER), month.copy(spentSen = month.limitSen + 250).run { listOf(line, longLine, health) })
        val used = month.copy(spentSen = month.limitSen)
        assertEquals(BudgetStatus.Health.NEAR to "RM0.00 left", used.health to used.line)
        assertEquals("No limit today" to BudgetStatus.Health.FINE, used.copy(isRestDay = true).run { longLine to health })
        assertEquals(21_500L, BudgetPlan.status(budget(10_000, RepeatCycle.MONTHLY), now, rows).spentSen)
    }

    @Test fun rowsOfCards() {
        assertEquals(listOf(listOf(), listOf(1), listOf(2), listOf(3), listOf(2, 2), listOf(2, 2, 1), listOf(2, 2, 2), listOf(2, 2, 2, 1)), (0..7).map { BudgetPlan.rows(it) })
        assertEquals(listOf(2, 1) to listOf(1, 1), BudgetPlan.rows(3, 2) to BudgetPlan.rows(2, 1))
    }

    @Test fun dailyLimitSkipsOtherDays() {
        val wednesday = day(2026, 12, 23)
        val saturday = day(2026, 12, 26)
        val rows = listOf(spent(1_200, wednesday), spent(9_900, saturday))
        val workdays = budget(3_000, RepeatCycle.DAILY, listOf(1, 2, 3, 4, 5))
        assertEquals(1_800L, BudgetPlan.status(workdays, wednesday, rows).remainingSen)
        val rest = BudgetPlan.status(workdays, saturday, rows)
        assertTrue(rest.isRestDay && rest.spentSen == 0L)
        assertEquals(9_900L, BudgetPlan.status(budget(3_000, RepeatCycle.DAILY), saturday, rows).spentSen)
    }

    @Test fun alertsOnceForEachLevel() {
        val b = budget(10_000, RepeatCycle.MONTHLY)
        val today = day(2026, 12, 23)
        val rows = mutableListOf<Transaction>()
        var memory: BudgetMemory? = null
        fun check(on: LocalDate = today, minutes: Int = 1): Boolean {
            val (new, warns) = BudgetPlan.check(b, BudgetPlan.status(b, on, rows), memory, on.startMs + minutes * 60_000L)
            memory = new
            return warns
        }
        rows += spent(8_500, today); assertFalse(check()) // the first look only remembers
        rows += spent(1_600, today); assertTrue(check()); assertEquals(101, memory!!.level); assertFalse(check())
        rows += spent(3_000, today, TransactionType.REFUND); assertFalse(check())
        rows += spent(3_000, today); assertFalse(check())
        val next = day(2027, 1, 5)
        assertFalse(check(next))
        rows += spent(9_000, next); assertFalse(check(next, minutes = 60)) // came with a sync, too late to say
        rows.removeAt(rows.lastIndex); assertFalse(check(next)) // removed, so its level is free again
        rows += spent(8_000, next); assertTrue(check(next))
        assertEquals("Approaching budget limit" to "Overall · 80% used, RM20.00 left", BudgetPlan.warning("Overall", BudgetPlan.status(b, next, rows)))
    }

    @Test fun limitAndOverageAreSeparateThresholds() {
        assertEquals(listOf(0, 80, 80, 100, 101),
            listOf(7_999L, 8_000L, 9_500L, 10_000L, 10_001L).map { BudgetPlan.level(it, 10_000) })
    }

    @Test fun goals() {
        val today = day(2026, 12, 23)
        assertEquals(listOf(1, 1, 2, 12, 1), listOf(day(2026, 12, 30), day(2027, 1, 23), day(2027, 1, 24), day(2027, 12, 23), day(2026, 1, 1)).map { GoalPlan.monthsLeft(it, today) })
        assertEquals(33_334L, GoalPlan.monthlySen(100_000, 0, day(2027, 3, 23), today))
        var goal = SavingsGoal("g", "Synthetic Trip", 10_000, 0, 0, 0, GoalExtra(autoSen = 3_000, autoCycle = RepeatCycle.MONTHLY, autoNext = day(2027, 1, 31), autoDay = 31))
        assertNull(GoalPlan.saved(goal, day(2027, 1, 30)))
        goal = GoalPlan.saved(goal, day(2027, 2, 28))!!
        assertEquals(6_000L to day(2027, 3, 31), goal.savedSen to goal.extra.autoNext)
        goal = GoalPlan.saved(goal, day(2027, 12, 1))!!
        assertEquals(10_000L to day(2027, 12, 31), goal.savedSen to goal.extra.autoNext)
        assertEquals(12_000L, GoalPlan.saved(goal.copy(savedSen = 12_000), day(2028, 1, 1))!!.savedSen)
    }
}
