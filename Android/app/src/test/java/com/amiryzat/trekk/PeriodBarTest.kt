package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** The period bar and the figures of Statistics. The same cases as the iPhone's PeriodBarTests; what is stored is in TemplateStoreTest. All data is synthetic. */
class PeriodBarTest {
    private fun day(y: Int, m: Int, d: Int) = LocalDate.of(y, m, d)
    private fun at(y: Int, m: Int, d: Int, hour: Int = 0) = day(y, m, d).startMs + hour * 3_600_000L
    private val today = day(2026, 12, 25)
    private val now = at(2026, 12, 25, 12)

    @Test fun rollingPeriodsEndToday() {
        assertEquals(listOf(day(2026, 12, 19), day(2026, 11, 26), day(2026, 10, 3), day(2026, 6, 26), day(2025, 12, 26)), DatePeriod.rolling.map { it.days(today).first })
        assertTrue(DatePeriod.rolling.all { it.days(today).second == today && TransactionFilter(period = it).page(today) == PeriodPage.ROLLING })
    }

    @Test fun steppingLeavesTheCurrentPeriodAndComesBackToIt() {
        val month = TransactionFilter(accountIds = setOf("bank"), period = DatePeriod.THIS_MONTH)
        assertEquals("This month" to PeriodPage.CALENDAR, month.spanTitle(today) to month.page(today))
        val before = month.moved(-1, today, today)!!
        assertEquals(Triple(null, day(2026, 11, 1), day(2026, 11, 30)), Triple(before.period, before.from, before.to))
        assertEquals("November 2026" to PeriodPage.CALENDAR, before.spanTitle(today) to before.page(today))
        assertEquals(month.accountIds, before.accountIds)
        assertEquals(month, before.moved(1, today, today)) // "This month" again, so it moves along with today
        assertNull(month.moved(1, today, today))
        assertEquals("January 2027", month.moved(1, day(2027, 1, 3), today)?.spanTitle(today)) // a payment dated ahead

        fun earlier(period: DatePeriod) = TransactionFilter(period = period).moved(-1, today, today)?.spanTitle(today)
        assertEquals(listOf("24 Dec 2026", "14 Dec – 20 Dec 2026", "2025"), listOf(DatePeriod.TODAY, DatePeriod.THIS_WEEK, DatePeriod.THIS_YEAR).map(::earlier))
        assertEquals("All time" to PeriodPage.CALENDAR, TransactionFilter().spanTitle(today) to TransactionFilter().page(today))
        assertNull(TransactionFilter().moved(-1, today, today))
        assertEquals(PeriodPage.CUSTOM, TransactionFilter(from = day(2026, 12, 3), to = day(2026, 12, 9)).page(today))
        assertEquals(PeriodPage.CALENDAR, TransactionFilter(period = DatePeriod.LAST_MONTH).page(today))
        assertEquals("26 Dec 2025 – 25 Jun 2026", ReportPeriod.of(day(2025, 12, 26), day(2026, 6, 25)).title)
    }

    @Test fun changesInPercent() {
        assertEquals(listOf("+12%", "-50%", "0%"), listOf(112L, 50L, 100L).map { Report.percent(it, 100) })
        assertEquals(listOf(null, null, null), listOf(0L, null, -3L).map { Report.percent(5, it) })
        assertEquals(listOf("+999%", "-200%"), listOf(Report.percent(1_000_000, 1), Report.percent(-100, 100)))
        assertEquals(listOf("+13%", "-13%", "0%"), listOf(1125L, 875L, 1004L).map { Report.percent(it, 1000) }) // halves go away from zero, as in Swift
    }

    private val created = at(2026, 1, 1)
    private fun account(id: String, sen: Long, set: Long? = null, provider: Provider = Provider.RYT) = Account(id, "Synthetic", provider, sen, created, baselineAt = set)
    private fun row(type: TransactionType, sen: Long, at: Long, account: Account, to: Account? = null, category: String? = null) =
        Transaction(newId(), type, sen, at, account.id, to?.id, category, createdAt = at, updatedAt = at)

    @Test fun balancesEndAtWhatHomeShows() {
        val bank = account("bank", 10_000)
        val cash = account("cash", 0, provider = Provider.CASH)
        val card = account("card", 0, provider = Provider.CREDIT_CARD)
        val rows = listOf(row(TransactionType.EXPENSE, 1_000, at(2026, 12, 23, 9), bank), row(TransactionType.TRANSFER, 2_000, at(2026, 12, 24, 9), bank, cash),
            row(TransactionType.EXPENSE, 500, at(2026, 12, 24, 10), card), row(TransactionType.INCOME, 300, at(2026, 12, 28), cash)) // dated ahead
        val mine = BalanceHistory.accounts(listOf(bank, cash, card), emptySet())
        assertEquals(listOf(bank, cash), mine)
        val days = (21..31).map { day(2026, 12, it) }
        val all = BalanceHistory(mine, rows, days, day(2027, 1, 1), now)
        assertEquals(listOf(10_000L, 10_000, 9_000, 9_000, 9_300), all.points.map { it.amountSen })
        assertEquals(mine.sumOf { Ledger.balanceSen(it, rows) }, all.sen)
        // One account, on a day that is over.
        assertEquals(7_000L, BalanceHistory(BalanceHistory.accounts(listOf(bank, cash, card), setOf("bank")), rows, listOf(day(2026, 12, 24)), today, now).sen)
        assertNull(BalanceHistory(emptyList(), rows, days, day(2027, 1, 1), now).sen)
    }

    @Test fun nothingIsSaidAboutTheTimeBeforeABalanceWasSet() {
        val bank = account("bank", 5_000, at(2026, 12, 24, 15))
        val rows = listOf(row(TransactionType.EXPENSE, 900, at(2026, 12, 20), bank), row(TransactionType.EXPENSE, 100, at(2026, 12, 25, 9), bank))
        assertEquals(listOf(DailySpend(day(2026, 12, 24), 5_000), DailySpend(today, 4_900)), BalanceHistory(listOf(bank), rows, (23..25).map { day(2026, 12, it) }, day(2026, 12, 26), now).points)
        assertNull(BalanceHistory(listOf(bank), rows, listOf(day(2026, 11, 1)), day(2026, 12, 1), now).sen)
    }

    @Test fun incomeHasItsOwnBarsAndCategories() {
        val bank = account("bank", 0)
        val pay = Category("pay", "Salary")
        val rows = listOf(row(TransactionType.INCOME, 700, at(2026, 12, 2), bank, category = "pay"), row(TransactionType.INCOME, 50, at(2026, 12, 2, 5), bank), row(TransactionType.EXPENSE, 90, at(2026, 12, 3), bank))
        val report = Report(TransactionFilter(period = DatePeriod.THIS_MONTH).reportPeriod(rows, today), rows, listOf(bank), listOf(pay), today)
        assertEquals(listOf("Salary" to 700L, "Uncategorised" to 50L), report.incomeCategories.map { it.name to it.incomeSen })
        assertEquals(listOf(31L, 750, 90), listOf(report.incomeBars.size.toLong(), report.incomeBars[1].amountSen, report.bars[2].amountSen))
        // All time reaches from the first payment to today.
        val ever = TransactionFilter().reportPeriod(rows, today)
        assertEquals(day(2026, 12, 2) to today, ever.start to ever.lastDay)
    }
}
