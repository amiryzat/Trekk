package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** Synthetic ledger entries for the two acceptance examples. */
class SharedBillStoreTest {
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
    private val bank = store.write { createAccount("Synthetic", Provider.CASH, 10000) }.id
    private val food = store.book().categories.first().id
    private val me = BillPerson(name = "Me", isMe = true, amountSen = 1671, paidSen = 4490)
    private val a = BillPerson(name = "A", amountSen = 1566)
    private val b = BillPerson(name = "B", amountSen = 1253)
    private val input = SharedBill(merchant = "Synthetic", totalSen = 4490, method = BillMethod.UNEVEN,
        people = listOf(me, a, b), accountId = bank, categoryId = food)
    private fun assertLedger(cash: Long, spent: Long, position: Long) {
        val book = store.book()
        val rows = book.confirmed
        val today = Ledger.today()
        assertEquals(cash, book.availableSen)
        assertEquals(position, rows.sumOf { it.billPositionSen })
        val report = Report(ReportPeriod.of(ReportPeriod.Kind.MONTH, today), rows, book.accounts, book.categories, today)
        assertEquals(spent, report.totals.spendingSen)
        assertEquals(0L, report.totals.incomeSen)
        assertEquals(cash - 10000, report.cashInSen - report.cashOutSen)
        assertEquals(spent, Ledger.categorySpending(rows, book.categories).second)
        assertEquals(spent, BudgetPlan.status(Budget(newId(), food, 5000, 0, 0), today, rows).spentSen)
        assertEquals(cash + position, NetWorth(book.accounts, rows, emptyList(), emptyList(), emptySet(), emptyList(), emptyList(), today, book.sharedBills).totalSen)
    }

    @Test fun paidByMe() {
        val id = store.write { saveSharedBill(input) }
        fun read() = store.book().sharedBill(id)!!
        assertLedger(5510, 1671, 2819)
        val old = read()
        val row = store.book().confirmed.single()
        assertThrows(Problem::class.java) { store.write { deleteTransaction(row.id) } }
        assertThrows(Problem::class.java) { store.write { saveTransaction(row.copy(amountSen = 1)) } }
        assertNull(row.duplicate(0).extra.personalSen)
        val partial = BillSettlement(billId = id, from = a.id, to = me.id, amountSen = 500)
        store.write { settleBill(old, partial, bank) }
        assertThrows(Problem::class.java) { store.write { settleBill(old, partial, bank) } }
        assertThrows(Problem::class.java) { store.write { saveSharedBill(old, old) } }
        assertThrows(Problem::class.java) { store.write { deleteSharedBill(read()) } }
        assertLedger(6010, 1671, 2319)
        val before = read()
        store.write { saveSharedBill(before.copy(people = listOf(me.copy(amountSen = 2937), a.copy(amountSen = 300), b)), before) }
        assertLedger(6010, 2937, 1053)
        assertEquals(200L, read().calculate().net[a.id])
        val payment = read().payments.single()
        store.write { undoSettlement(read(), payment) }
        assertLedger(5510, 2937, 1553)
        store.write { deleteSharedBill(read()) }
        assertLedger(10000, 0, 0)
    }

    @Test fun someoneElsePaid() {
        val bill = input.copy(totalSen = 3776, accountId = null, people = listOf(
            me.copy(paidSen = 0, amountSen = 1843), a.copy(amountSen = 1034), b.copy(amountSen = 899, paidSen = 3776)))
        val id = store.write { saveSharedBill(bill) }
        fun read() = store.book().sharedBill(id)!!
        assertLedger(10000, 1843, -1843)
        val repayment = BillSettlement(billId = id, from = me.id, to = b.id, amountSen = 1843)
        store.write { settleBill(read(), repayment, bank) }
        assertLedger(8157, 1843, 0)
        assertEquals(listOf(BillDue(a.id, b.id, 1034)), read().calculate().dues)
        store.write { settleBill(read(), repayment.copy(id = newId(), from = a.id, amountSen = 1034), null) }
        assertLedger(8157, 1843, 0)
        assertEquals(2, store.book().confirmed.size)
        assertTrue(read().calculate().dues.isEmpty())
    }

    @Test fun matchAndUndoBankRows() {
        val expense = Transaction(newId(), TransactionType.EXPENSE, 4490, input.at, bank, categoryId = food, source = Source.NOTIFICATION,
            createdAt = input.at, updatedAt = input.at)
        val repayment = expense.copy(id = newId(), type = TransactionType.INCOME, amountSen = 1566)
        store.write { saveTransaction(expense); saveTransaction(repayment) }
        assertThrows(LoggedPaymentFound::class.java) { store.write { saveSharedBill(input) } }
        val id = store.write { loggedPayment = expense.id; saveSharedBill(input) }
        fun read() = store.book().sharedBill(id)!!
        assertTrue(read().linked)
        assertEquals(2, store.book().confirmed.size)
        assertThrows(Problem::class.java) { store.write { saveSharedBill(input.copy(linked = true, expenseId = expense.id)) } }
        store.write { settleBill(read(), BillSettlement(billId = id, from = a.id, to = me.id, amountSen = 1566), bank, repayment.id) }
        assertLedger(7076, 1671, 1253)
        store.write { undoSettlement(read(), read().payments.single()) }
        store.write { deleteSharedBill(read()) }
        assertEquals(2, store.book().confirmed.size)
        assertEquals(1566L, store.book().confirmed.sumOf { it.incomeSen })
        assertEquals(4490L, store.book().confirmed.sumOf(Ledger::spendingSen))
    }
}
