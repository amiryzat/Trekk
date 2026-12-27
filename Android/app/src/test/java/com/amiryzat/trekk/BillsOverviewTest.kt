package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.YearMonth

/** What Bills & Debt shows, against figures worked out by hand. The same cases as BillsOverviewTests.swift. Synthetic data only. */
class BillsOverviewTest {
    private fun day(month: Int, day: Int) = LocalDate.of(2027, month, day)
    private val today = day(2, 15)

    /** 3 × RM10 from 10 January and tracked in Bills: the first paid two days late, RM4 paid towards the second. */
    private val tracked = Purchase("first", "p", "Synthetic phone", purchasedAt = 0, schedule = PayLaterMath.schedule(3_000, 3, day(1, 10)), tracksInBills = true, paidFromAccountId = "bank", createdAt = 0, updatedAt = 0)
    /** 2 × RM5 from 20 February with another provider, not in Bills. */
    private val other = Purchase("second", "q", "Synthetic bag", purchasedAt = 0, schedule = PayLaterMath.schedule(1_000, 2, day(2, 20)), createdAt = 0, updatedAt = 0)
    private val ledger = PayLaterLedger(listOf(tracked, other), listOf(PayLaterPayment("1", "p", day(1, 12).startMs, 1_000, "first", 1), PayLaterPayment("2", "p", day(2, 1).startMs, 400, "first")))
    private val bill = Subscription("s", "Synthetic water", 300, scheduled = day(1, 5), showsInBills = true, payment = BillPayment.ON_CHECK, accountId = "bank")
    private fun overview(month: Int) = BillsOverview(YearMonth.of(2027, month), today, listOf(bill), emptyList(), listOf(tracked, other), ledger)
    private fun sums(o: BillsOverview) = listOf(o.totalSen, o.paidSen, o.leftSen)

    @Test fun thisMonthAlsoHoldsWhatIsStillUnpaid() {
        val now = overview(2)
        assertEquals(listOf(day(1, 5), day(2, 5), day(2, 10)), now.toPay.map { it.due })
        assertTrue(now.paid.isEmpty())
        assertEquals(listOf(1_600L, 400L, 1_200L), sums(now))
        assertEquals(listOf(Coverage("bank", 1_600, 0)), now.coverage)
    }

    @Test fun otherMonthsHoldOnlyTheirOwn() {
        val past = overview(1)
        assertEquals(listOf(1_300L, 1_000L, 300L), sums(past))
        assertEquals(listOf("Synthetic phone"), past.paid.map { it.name })
        val next = overview(3)
        assertEquals(listOf(day(3, 5), day(3, 10)), next.toPay.map { it.due })
        assertEquals(1_300L, next.leftSen)
    }

    @Test fun aPartlyPaidInstalmentIsStillOverdue() {
        assertEquals(listOf(LineStatus.PAID_LATE, LineStatus.OVERDUE, LineStatus.UPCOMING), ledger.lines("first").map { it.status(today) })
        assertEquals(listOf(0L, 600L, 1_000L), ledger.lines("first").map { it.remainingSen })
        assertEquals(2_600L, ledger.outstandingSen)
    }

    @Test fun overdueComesFirstThenEachProvidersNextBill() {
        assertEquals(listOf(day(2, 10), day(2, 20), day(3, 10)), ledger.upcoming(today).map { it.due })
        assertEquals(listOf(600L, 500L, 1_000L), ledger.upcoming(today).map { it.remainingSen })
        assertEquals(listOf(day(2, 10), day(2, 20)), ledger.upcoming(today, 1).map { it.due })
        assertEquals(day(3, 20), ledger.lastDue())
        assertEquals(day(3, 10), ledger.lastDue("first"))
    }

    @Test fun theMonthsBurdenBesideIncomeAndBudget() {
        val salary = RecurringItem("r", TransactionType.INCOME, 10_000, "bank", null, null, null, 1, day(3, 1), true, 0, 0)
        val load = RepaymentLoad(ledger, listOf(salary), emptyList(), 1_200, today)
        assertEquals(listOf<Long?>(1_500, 15, -300), listOf(load.dueSen, load.ratio, load.budgetLeftSen))
        assertNull(RepaymentLoad(ledger, emptyList(), emptyList(), 0, today).ratio)
    }

    @Test fun aPlanSaysHowItEnded() {
        assertEquals("Paid off" to "Nothing due", other.endTitle to other.emptyInstalmentTitle)
        fun with(kind: AdjustmentKind) = other.copy(adjustments = listOf(Adjustment(kind = kind, at = today.startMs, principalDeltaSen = -1_000, feeDeltaSen = 0)))
        assertEquals("Refunded", with(AdjustmentKind.REFUND).endTitle)
        assertEquals("Cancelled" to "Cancelled", with(AdjustmentKind.CANCELLATION).let { it.endTitle to it.emptyInstalmentTitle })
    }
}
