package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.YearMonth

/** The same cases as ReportsTests.swift. All data is synthetic. */
class ReportsTest {
    private fun day(y: Int, m: Int, d: Int) = LocalDate.of(y, m, d)
    private val since = day(2026, 9, 1).startMs
    private val today = day(2026, 12, 23)
    private val bank = Account("bank", "Synthetic Bank", Provider.RYT, 0, since)
    private val cash = Account("cash", "Synthetic Cash", Provider.CASH, 0, since)
    private val food = Category("food", "Food")
    private val fun_ = Category("fun", "Entertainment")
    private val categories = listOf(food, fun_)
    private var count = 0

    private fun row(sen: Long, on: LocalDate, type: TransactionType = TransactionType.EXPENSE, category: Category? = null, shop: String? = null,
                    leftOut: Boolean? = null, status: Status = Status.CONFIRMED, to: String? = null, hour: Int = 0) =
        (on.startMs + hour * 3_600_000L).let {
            Transaction("t${count++}", type, sen, it, bank.id, destinationId = to, categoryId = category?.id, merchant = shop, status = status,
                createdAt = it, updatedAt = it, extra = TransactionExtra(leftOut = leftOut))
        }

    private val rows = listOf(row(300_000, day(2026, 12, 1), TransactionType.INCOME), row(1_000, day(2026, 12, 1), category = food, shop = "Synthetic Cafe"),
        row(2_500, day(2026, 12, 5), category = food, shop = "synthetic cafe"), row(500, day(2026, 12, 6), TransactionType.REFUND, food, "Synthetic Cafe"),
        row(4_000, day(2026, 12, 31), category = fun_, shop = "Synthetic Cinema", hour = 23), row(700, day(2026, 12, 9)),
        row(9_999, day(2026, 12, 9), category = food, leftOut = true), row(8_888, day(2026, 12, 9), category = food, status = Status.NEEDS_REVIEW),
        row(50_000, day(2026, 12, 10), TransactionType.TRANSFER, to = cash.id),
        row(3_000, day(2026, 11, 30), category = food, hour = 23), row(1_200, day(2026, 11, 3), category = fun_), row(6_000, day(2027, 1, 1), category = food))

    private fun report(period: ReportPeriod) = Report(period, rows, listOf(bank, cash), categories, today)

    @Test fun totalsEqualHomeAndAddUp() {
        val report = report(ReportPeriod.of(ReportPeriod.Kind.MONTH, today))
        assertEquals(Ledger.totals(rows, YearMonth.of(2026, 12)), report.totals)
        assertEquals(MonthTotals(7_700, 300_000), report.totals)
        for (lines in listOf(report.categories, report.accounts)) assertEquals(7_700L, lines.sumOf { it.spendingSen })
        assertEquals(7_700L, report.bars.sumOf { it.amountSen })
        assertEquals(report.bars.map { it.amountSen }, report.barParts.map { it.values.sum() })
        assertEquals(report.incomeBars.map { it.amountSen }, report.incomeBarParts.map { it.values.sum() })
        for (line in report.categories + report.accounts + report.shops)
            assertEquals(line.spendingSen, Report.totals(report.rows(line.key, listOf(bank, cash), categories)).spendingSen)
        assertEquals(listOf(4_000L, 3_000L), report.shops.map { it.spendingSen })
    }

    @Test fun comparesTheSameNumberOfDays() {
        val (now, before) = ReportPeriod.of(ReportPeriod.Kind.MONTH, today).comparison(today)
        assertEquals(23, now.days)
        assertEquals("1 Nov – 23 Nov 2026", before.title)
        assertEquals("February 2026", ReportPeriod.of(ReportPeriod.Kind.MONTH, day(2026, 3, 30)).comparison(day(2026, 3, 30)).second.title)
        val report = report(ReportPeriod.of(ReportPeriod.Kind.MONTH, today))
        assertEquals(3_700L, report.soFar.spendingSen) // neither 31 Dec nor 30 Nov
        assertEquals(1_200L, report.before?.spendingSen)
    }

    @Test fun planSharesOutIncome() {
        assertFalse(MoneyPlan(needsPercent = 60).isValid)
        val month = MoneyPlanMonth(MoneyPlan(incomeSen = 101), today, rows, categories)
        assertEquals(listOf(50L, 30L, 21L), listOf(month.needsTargetSen, month.wantsTargetSen, month.savingsTargetSen))
        assertEquals(listOf(3_000L, 4_000L, 700L), listOf(month.needsSen, month.wantsSen, month.undecidedSen))
    }

    private fun worth(accounts: List<Account>, rows: List<Transaction>, assets: List<Asset> = emptyList(), debts: List<Debt> = emptyList()) =
        NetWorth(accounts, rows, emptyList(), emptyList(), emptySet(), assets, debts, today)

    @Test fun historyStopsWhereABalanceIsUnknown() {
        val rows = listOf(row(10_000, day(2026, 9, 10), TransactionType.INCOME), row(2_000, day(2026, 11, 10)), row(1_000, day(2026, 12, 10)))
        val plain = worth(listOf(bank, cash), rows)
        assertEquals(listOf(10_000L, 10_000L, 8_000L, 7_000L), plain.points.map { it.sen })
        val set = bank.copy(baselineAt = day(2026, 11, 5).startMs, startingSen = 50_000)
        assertEquals(listOf(48_000L, 47_000L), worth(listOf(set, cash), rows).points.map { it.sen }) // October isn't known
        val left = worth(listOf(set.copy(extra = AccountExtra(leftOutOfNetWorth = true)), cash), rows)
        assertEquals(0L, left.totalSen)
        assertEquals(listOf(47_000L), left.leftOut.map { it.sen })
        val car = Asset("car", "Synthetic Car").set(900_000, day(2026, 12, 1)).set(950_000, day(2026, 10, 15))
        assertEquals(listOf(960_000L, 958_000L, 907_000L), worth(listOf(bank), rows, listOf(car)).points.map { it.sen })
        assertEquals(7_000L - 900_000L, worth(listOf(bank), rows, listOf(car.copy(isDebt = true))).totalSen)
    }

    @Test fun lendingMovesMoneyButIsNotLost() {
        val debt = Debt("d", "Synthetic Friend", Direction.LENT, 4_000, day(2026, 10, 20).startMs)
        fun link(t: Transaction) = t.copy(extra = t.extra.copy(leftOut = true, debtId = debt.id))
        val rows = listOf(row(10_000, day(2026, 9, 10), TransactionType.INCOME), link(row(4_000, day(2026, 10, 20))), link(row(1_500, day(2026, 12, 2), TransactionType.INCOME)))
        val result = worth(listOf(bank), rows, debts = listOf(debt))
        assertEquals(listOf(10_000L, 10_000L, 10_000L, 10_000L), result.points.map { it.sen })
        assertEquals(listOf(7_500L, 2_500L), result.own.map { it.sen })
    }
}
