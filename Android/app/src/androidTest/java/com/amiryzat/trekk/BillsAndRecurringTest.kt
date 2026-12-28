package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.YearMonth

/** Every name and amount is synthetic. The same rules are tested on iPhone in BillsAndRecurringTests. */
class BillsAndRecurringTest {
    private fun day(m: Int, d: Int, y: Int = 2027) = LocalDate.of(y, m, d)
    /** Friday. */
    private val now = day(1, 15).startMs + 9 * 3_600_000
    private fun phone() = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
    private fun Store.account(name: String, provider: Provider = Provider.RYT) = write(now) { createAccount(name, provider, 100_000) }
    private fun item(account: String, cycle: RepeatCycle, from: LocalDate, type: TransactionType = TransactionType.EXPENSE, sen: Long = 1_000, id: String = newId(), skip: List<Int>? = null, to: String? = null) =
        RecurringItem(id, type, sen, account, null, null, null, from.dayOfMonth, from, true, 0, 0, RecurringExtra(cycle, skip, to))

    @Test fun changingAmountIsAskedForAndNeverRecordedByItself() {
        val store = phone(); val bank = store.account("Synthetic")
        val bill = Subscription(newId(), "Synthetic power", 9_000, scheduled = day(1, 10), showsInBills = true, payment = BillPayment.AUTOMATIC, accountId = bank.id, extra = SubscriptionExtra(varies = true))
        assertFalse(bill.isAutomatic)
        store.write(now) { saveSubscription(bill, bill.scheduled, null); payDueSubscriptions() }
        assertTrue(store.book().confirmed.isEmpty())
        assertThrows(Problem::class.java) { store.write(now) { tickBill(bill.id, day(1, 10)) } }
        store.write(now) { tickBill(bill.id, day(1, 10), 7_777) }
        assertEquals(7_777L, store.book().confirmed.single().amountSen)
        store.write(now) { deleteTransaction(book.confirmed.single().id) }
        assertTrue(store.book().confirmed.isEmpty())
    }

    @Test fun existingExpenseIsLinkedAndUnlinkedWithoutChangingTheBalance() {
        val store = phone()
        val bank = store.account("Synthetic")
        val due = day(1, 15)
        val expense = Transaction(newId(), TransactionType.EXPENSE, 5_000, due.startMs, bank.id, merchant = "Synthetic power",
            note = "Receipt kept", createdAt = now, updatedAt = now)
        val bill = Subscription(newId(), "Synthetic power", 5_000, scheduled = due,
            showsInBills = true, payment = BillPayment.AUTOMATIC, accountId = bank.id)
        store.write(now) { saveTransaction(expense); saveSubscription(bill, due, null); payDueSubscriptions() }
        assertEquals(expense.id, store.book().confirmed.single().id)
        assertThrows(LoggedPaymentFound::class.java) { store.write(now) { tickBill(bill.id, due) } }
        store.write(now) { loggedPayment = expense.id; tickBill(bill.id, due) }
        assertEquals(due, store.book().confirmed.single().subscription?.date)
        assertEquals(95_000L, Ledger.balanceSen(bank, store.book().confirmed))
        store.write(now) { undoSubscriptionPayment(expense.id) }
        val source = store.book().confirmed.single()
        assertEquals("Receipt kept", source.note)
        assertNull(source.subscription)
        assertEquals(95_000L, Ledger.balanceSen(bank, store.book().confirmed))
    }

    @Test fun nothingFallsDueAfterTheEndDate() {
        val store = phone(); val bank = store.account("Synthetic")
        val rent = Subscription(newId(), "Synthetic rent", 5_000, scheduled = day(11, 5, 2026), showsInBills = true, payment = BillPayment.AUTOMATIC, accountId = bank.id, extra = SubscriptionExtra(endsOn = day(12, 31, 2026)))
        store.write(now) { saveSubscription(rent, rent.scheduled, null); payDueSubscriptions() }
        assertEquals(listOf(day(11, 5, 2026), day(12, 5, 2026)), store.book().confirmed.map { Ledger.day(it.occurredAt) }.sorted())
        val saved = store.book().subscriptions.single()
        assertEquals(BillPayment.AUTOMATIC, saved.payment)
        val row = Kinds.subscriptions.encode(saved)
        assertEquals("older versions would go on recording", BillPayment.ON_CHECK.wire, row.getString("payment"))
        assertEquals(BillPayment.AUTOMATIC, Kinds.subscriptions.decode(JSONObject(row.toString())).payment)
        assertTrue(saved.hasEnded(day(1, 15)))
        assertTrue(saved.billingDates(day(12, 31)).isEmpty())
        assertEquals(0L, Subscription.monthlyTotal(listOf(saved), day(1, 15)))
    }

    @Test fun plainMonthlyKeepsItsIdsAndOthersAreStoredInactive() {
        val store = phone(); val bank = store.account("Synthetic")
        val monthly = item(bank.id, RepeatCycle.MONTHLY, day(12, 31, 2026)); val weekly = item(bank.id, RepeatCycle.WEEKLY, day(1, 20))
        store.write(now) { saveRecurring(monthly); generateDueRecurring(); saveRecurring(weekly) }
        assertEquals(stableId("recurring|${monthly.id.uppercase()}|${day(12, 31, 2026).startMs / 1000}"), store.book().confirmed.single().id)
        val saved = store.book().recurring.associateBy { it.id }
        saved.getValue(monthly.id).let { assertTrue(it.isActive && it.isRunning && it.extra.active == null); assertEquals(day(1, 31), it.nextDue) }
        saved.getValue(weekly.id).let { assertTrue(!it.isActive && it.isRunning) }
    }

    @Test fun everyCycleCatchesUpTheSameOnTwoPhones() {
        val (a, b) = List(2) { newId() }
        val ids = List(2) {
            val store = phone(); val from = store.account("Synthetic A"); val to = store.account("Synthetic B", Provider.GXBANK)
            store.write(now) {
                saveRecurring(item(from.id, RepeatCycle.DAILY, day(1, 1), id = a, skip = listOf(6, 7)))
                saveRecurring(item(from.id, RepeatCycle.FORTNIGHTLY, day(1, 1), TransactionType.TRANSFER, 500, b, to = to.id))
                generateDueRecurring(); generateDueRecurring()
            }
            val (moves, spent) = store.book().confirmed.partition { it.type == TransactionType.TRANSFER }
            assertEquals("the weekdays from Friday 1 to Friday 15 January", 11, spent.size)
            assertEquals(listOf(day(1, 1), day(1, 15)), moves.map { Ledger.day(it.occurredAt) }.sorted())
            assertTrue(moves.all { it.destinationId == to.id })
            store.book().confirmed.map { it.id }.toSet()
        }
        assertEquals(ids[0], ids[1])
    }

    @Test fun pausedTimeIsNotRecordedAfterwards() {
        val store = phone(); val bank = store.account("Synthetic")
        store.write(now) { saveRecurring(item(bank.id, RepeatCycle.WEEKLY, day(1, 15)), running = false) }
        store.write(day(2, 10).startMs) { generateDueRecurring(); saveRecurring(book.recurring.single().also { assertFalse(it.isRunning) }); generateDueRecurring() }
        assertTrue(store.book().confirmed.isEmpty())
        assertEquals(day(2, 12), store.book().recurring.single().nextDue)
    }

    @Test fun averagesAndWidget() {
        val daily = item("a", RepeatCycle.DAILY, day(1, 1), sen = 100).running(true)
        assertEquals(3_042L, daily.monthlySen)
        val weekdays = daily.copy(extra = daily.extra.copy(skipDays = listOf(6, 7)))
        assertEquals(2_173L, weekdays.monthlySen); assertEquals(day(1, 18), weekdays.nextDate(day(1, 15)))
        val store = phone(); val bank = store.account("Synthetic")
        store.write(now) { setBudget(null, 5_000); saveTransaction(Transaction(newId(), TransactionType.EXPENSE, 1_500, now, bank.id, createdAt = now, updatedAt = now)) }
        assertEquals(Triple("Spent in January", "RM15.00", "RM35.00 left in budget"), SpendingWidget.words(store.book(), YearMonth.of(2027, 1), false))
        assertFalse(SpendingWidget.words(store.book(), YearMonth.of(2027, 1), true).toString().contains("15"))
    }
}
