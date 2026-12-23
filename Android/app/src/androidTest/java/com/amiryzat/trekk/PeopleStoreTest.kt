package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** Who Owes Who, Bill Split and Trips in a store of their own. Synthetic data, as in the iPhone's PeopleTests. */
class PeopleStoreTest {
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
    private fun rows() = store.book().confirmed
    private fun spent() = rows().sumOf(Ledger::spendingSen)
    private fun balance(id: String) = Ledger.balanceSen(store.book().account(id)!!, rows())
    private fun ledger() = DebtLedger(store.book().items(DebtType), rows())
    private fun refused(message: String, change: () -> Unit) = assertEquals(message, assertThrows(Problem::class.java) { change() }.message)

    @Test fun debts() {
        val bank = store.write { createAccount("Synthetic", Provider.CASH, 10_000) }.id
        val id = newId()
        val lent = Debt(id, " Synthetic A ", Direction.LENT, 6_000, System.currentTimeMillis())
        store.write { saveDebt(lent, bank) }
        store.write { payBack(id, 1_000, lent.at, bank) }
        store.write { payBack(id, 500, lent.at, null) }
        assertEquals(5_000L, balance(bank))
        assertEquals(0L, spent())
        assertEquals(0L, rows().sumOf { it.incomeSen })
        assertEquals(4_500L, ledger().lentSen)

        // The row's type can't change; without the row the money is still owed, the same way round.
        val row = rows().single { it.type == TransactionType.EXPENSE }
        store.write { saveTransaction(row.copy(amountSen = 7_000)) }
        assertEquals(5_500L, ledger().lentSen)
        refused(PeopleProblem.debtRow) { store.write { saveTransaction(row.copy(type = TransactionType.INCOME)) } }
        store.write { deleteTransaction(row.id) }
        assertEquals(5_500L, ledger().lentSen)
        assertEquals(0L, ledger().borrowedSen)

        store.write { payBack(id, 9_000, lent.at, null) }
        assertEquals(0L, ledger().lentSen)
        assertEquals(0L, ledger().borrowedSen)

        store.write { saveDebt(lent.copy(person = "Synthetic B", direction = Direction.BORROWED, amountSen = 20_000), bank) }
        assertEquals(9_500L, ledger().borrowedSen)
        assertEquals(29_000L, balance(bank))

        // Kept rows are held by nothing and still don't count.
        store.write { deleteDebt(id, false) }
        assertEquals(0L, spent())
        assertEquals(0L, rows().sumOf { it.incomeSen })
        val kept = rows().first()
        store.write { saveTransaction(kept.copy(type = TransactionType.REFUND)) }
    }

    @Test fun paidShares() {
        val bank = store.write { createAccount("Synthetic", Provider.CASH, 50_000) }.id
        val expense = newId()
        val at = System.currentTimeMillis()
        store.write { saveTransaction(Transaction(expense, TransactionType.EXPENSE, 10_000, at, bank, createdAt = now, updatedAt = now)) }
        val (id, me, a, b) = listOf(newId(), newId(), newId(), newId())
        val split = BillSplit(id, null, at, expense, 0, SplitMethod.EQUAL, listOf(SplitPart(me, "You", true), SplitPart(a, "Synthetic A"), SplitPart(b, "Synthetic B")))
        fun state() = store.book().items(SplitType).single().state(store.book()[Kinds.transactions])
        store.write { saveSplit(split) }
        store.write { markPaid(id, a, bank) }
        store.write { markPaid(id, a, bank) }
        store.write { markPaid(id, b, bank) }
        assertEquals(3_334L, spent())
        assertEquals(50_000L - 3_334, balance(bank))
        assertEquals(0L, state().waitingSen)

        refused(PeopleProblem.paidBack) { store.write { deleteTransaction(expense) } }
        val row = store.book()[Kinds.transactions][expense]!!
        refused(PeopleProblem.paidBack) { store.write { saveTransaction(row.copy(type = TransactionType.INCOME)) } }
        store.write { saveTransaction(row.copy(amountSen = 12_000)) }
        assertEquals(12_000L, state().changedSen)
        store.write { saveSplit(split) }
        assertEquals((4_000L - 3_333) * 2, state().waitingSen)
        refused(PeopleProblem.stillPaid) { store.write { saveSplit(split.copy(parts = split.parts.take(2))) } }

        store.write { unmarkPaid(id, a) }
        store.write { unmarkPaid(id, b) }
        assertEquals(12_000L, spent())
        store.write { markPaid(id, b, null) }
        assertEquals(12_000L, spent())
        store.write { markPaid(id, a, bank) }
        store.write { deleteSplit(id, true) }
        assertEquals(listOf(expense), rows().map { it.id })
        store.write { deleteTransaction(expense) }
    }

    @Test fun partsAddUp() {
        assertEquals(listOf(334L, 333L, 333L), BillSplit.allocate(1_000, listOf(1, 1, 1)))
        for (total in listOf(1L, 7L, 100_003L, Money.maxSen)) for (weights in listOf(List(7) { 1L }, listOf(3L, 0L, 5L), listOf(Money.maxSen - 1, 1L, 0L))) {
            val parts = BillSplit.allocate(total, weights)
            assertEquals(total, parts.sum())
            assertTrue(parts.indices.all { parts[it] >= 0 && (weights[it] > 0 || parts[it] == 0L) })
        }
        val parts = listOf(SplitPart("1", "You", true), SplitPart("2", "Synthetic A"), SplitPart("3", "Synthetic B"))
        val done = BillSplit("s", null, 0, null, 0, SplitMethod.ITEMS, parts,
            listOf(SplitLine("Dish", 1_000, listOf("1")), SplitLine("Big dish", 3_000, listOf("2")), SplitLine("Shared", 1_000)), 500, 330, 100).sharedOut()
        assertEquals(listOf(1_529L, 3_820L, 381L), done.parts.map { it.amountSen })
    }

    @Test fun trip() {
        val bank = store.write { createAccount("Synthetic", Provider.CASH) }.id
        fun row(day: Int, sen: Long) = Transaction(newId(), TransactionType.EXPENSE, sen, LocalDate.of(2026, 12, day).atStartOfDay(Ledger.zone).toInstant().toEpochMilli(), bank, createdAt = 0, updatedAt = 0)
        val flight = row(1, 40_000); val meal = row(10, 1_000)
        val id = newId()
        store.write { saveTransaction(flight); saveTransaction(meal); saveTrip(Trip(id, "Synthetic", LocalDate.of(2026, 12, 10), LocalDate.of(2026, 12, 12))) }
        store.write { setInTrip(id, flight, true); setInTrip(id, meal, false) }
        val trip = store.book().items(TripType).single()
        assertEquals(listOf(flight.id), rows().filter(trip::contains).map { it.id })
    }

    /** The same text is in the iPhone's PeopleTests. */
    @Test fun sameJsonAsIPhone() {
        fun check(type: ItemType<out Record>, wire: String) = roundTrip(type, wire)
        check(DebtType, """{"amountSen":5000,"date":819820800,"direction":"borrowed","dueDate":820425600,"id":"11111111-2222-4333-8444-55555555AAAA","payments":[{"amountSen":100,"date":819820800.5,"id":"11111111-2222-4333-8444-55555555BBBB"}],"person":"Synthetic A"}""")
        check(SplitType, """{"date":819820800,"discountSen":100,"expenseID":"11111111-2222-4333-8444-55555555BBBB","id":"11111111-2222-4333-8444-55555555AAAA","lines":[{"amountSen":1100,"name":"Synthetic dish","people":["11111111-2222-4333-8444-55555555DDDD"]}],"method":"items","parts":[{"amountSen":0,"id":"11111111-2222-4333-8444-55555555CCCC","isMe":true,"name":"You"},{"amountSen":1000,"id":"11111111-2222-4333-8444-55555555DDDD","name":"Synthetic B","paidOutside":true,"shares":2}],"title":"Synthetic","totalSen":1000}""")
        check(TripType, """{"added":["11111111-2222-4333-8444-55555555BBBB"],"budgetSen":90000,"end":820080000,"id":"11111111-2222-4333-8444-55555555AAAA","name":"Synthetic trip","start":819820800}""")
    }

    private fun <T : Record> roundTrip(type: ItemType<T>, wire: String) {
        val id = "11111111-2222-4333-8444-55555555aaaa"
        store.write { saveItem(type, type.read(JSONObject(wire), id)) }
        assertEquals(canonical(JSONObject(wire)), canonical(JSONObject(store.book()[Kinds.items][id]!!.data)))
    }

    private fun canonical(value: Any): String = when (value) {
        is JSONObject -> value.keys().asSequence().sorted().joinToString(",", "{", "}") { "$it:${canonical(value[it])}" }
        is JSONArray -> (0 until value.length()).joinToString(",", "[", "]") { canonical(value[it]) }
        else -> value.toString()
    }
}
