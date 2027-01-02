package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

/** Paybacks in a store of their own, as in the iPhone's PaybackStoreTests. Synthetic data. */
class PaybackStoreTest {
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
    private val at = System.currentTimeMillis()
    private fun rows() = store.book().confirmed
    private fun spent() = rows().sumOf(Ledger::spendingSen)
    private fun income() = rows().sumOf { it.incomeSen }
    private fun balance(id: String) = Ledger.balanceSen(store.book().account(id)!!, rows())
    private fun person(name: String = "Synthetic Ali") = store.book().paybacks.people.single { it.name == name }
    private fun account(name: String, provider: Provider, sen: Long = 0): String {
        val id = store.write { createAccount(name, provider, sen) }.id
        store.write { linkApp("com.test.$id", provider.label, id, at - 1) }
        return id
    }
    /** As a bank's alert leaves it. */
    private fun alert(account: String, sen: Long, type: TransactionType, merchant: String): Transaction {
        val row = Transaction(newId(), type, sen, at, account, merchant = merchant, source = Source.NOTIFICATION, method = PaymentMethod.BANK_TRANSFER,
            extra = TransactionExtra(detected = merchant), createdAt = at, updatedAt = at)
        store.write { put(Kinds.transactions, row) }
        return row
    }
    private fun bill(name: String, theirs: Long, mine: Long, account: String?) = SharedBill(title = "Synthetic lunch", at = at, totalSen = theirs + mine, method = BillMethod.UNEVEN, accountId = account,
        people = if (account != null) listOf(BillPerson(name = "Me", isMe = true, amountSen = mine, paidSen = theirs + mine), BillPerson(name = name, amountSen = theirs))
        else listOf(BillPerson(name = "Me", isMe = true, amountSen = mine), BillPerson(name = name, paidSen = mine)))

    @Test fun aBankTransferSettlesAndCountsAgainWhenItIsTakenOut() {
        val bank = account("Synthetic Bank", Provider.RYT, 10_000)
        store.write { saveSharedBill(bill("Synthetic Ali", 1_200, 800, bank)) }
        store.write { saveDebt(Debt(newId(), "synthetic ali", Direction.LENT, 300, at - 1), null) }
        assertEquals(1_500L, person().netSen)
        assertEquals(PaybackLedger.idOf("Synthetic Ali"), store.book().items(SharedBillType).single().people[1].personId)

        val came = alert(bank, 1_500, TransactionType.INCOME, "SYNTHETIC ALI BIN SYNTHETIC")
        assertEquals(800L to 1_500L, spent() to income())
        store.write { settleUp("Synthetic Ali", true, 0, at, null, came.id) }
        val linked = store.book()[Kinds.transactions][came.id]!!
        assertEquals(CategoryRules.repayment to came.merchant, linked.extra.detail to linked.merchant)
        assertEquals(800L to 0L, spent() to income())
        assertEquals(9_500L, balance(bank)); assertTrue(person().isSettled)
        assertThrows(Problem::class.java) { store.write { settleUp("Synthetic Abu", true, 0, at, null, came.id) } }
        assertEquals(PeopleProblem.debtRow, assertThrows(Problem::class.java) { store.write { saveTransaction(linked.copy(type = TransactionType.EXPENSE)) } }.message)

        store.write { removeEntry(person().entries.single { it.transaction?.id == came.id }) }
        assertEquals(800L to 1_500L, spent() to income())
        assertFalse(store.book()[Kinds.transactions][came.id]!!.extra.isBetweenPeople)
        assertEquals(1_500L, person().netSen)
    }

    @Test fun takenOutItHasItsOwnCategoryAgain() {
        val bank = account("Synthetic Bank", Provider.RYT)
        val fuel = store.book().categories.pick("Transport", "Fuel")!!
        for (chosen in listOf(true, false)) {
            val row = alert(bank, 500, TransactionType.EXPENSE, "SYNTHETIC XQZ")
            if (chosen) store.write { put(Kinds.transactions, row.with(fuel).copy(autoCategory = false)) }
            store.write { settleUp("Synthetic Ali", false, 0, at, null, row.id) }
            store.write { removeEntry(person().entries.single()) }
            val now = store.book()[Kinds.transactions][row.id]!!
            assertNull(now.extra.before); assertNotEquals(CategoryRules.repayment, now.extra.detail)
            if (chosen) assertEquals(fuel, now.pick)
        }
    }

    @Test fun aLoanFromABankRowKeepsTheRow() {
        val bank = account("Synthetic Bank", Provider.RYT, 10_000)
        val row = alert(bank, 2_000, TransactionType.EXPENSE, "SYNTHETIC ALI")
        store.write { saveDebt(Debt(newId(), "Synthetic Ali", Direction.LENT, 1, at), null, row.id) }
        assertEquals(2_000L, person().netSen); assertEquals(8_000L, balance(bank)); assertEquals(0L, spent())
        // An edit of the loan never changes what the bank said.
        val due = Ledger.today().plusDays(9)
        val loan = store.book().items(DebtType).single().copy(amountSen = 5, due = due)
        store.write { saveDebt(loan, null) }
        assertEquals(2_000L to due, person().netSen to person().due)
        assertEquals(PeopleProblem.debtRow, assertThrows(Problem::class.java) { store.write { saveDebt(loan.copy(direction = Direction.BORROWED), null) } }.message)
        store.write { deleteDebt(loan.id, true) }
        assertEquals(2_000L, spent()); assertTrue(store.book().paybacks.people.isEmpty())
    }

    @Test fun newRecordsMoveOnlyTheAccount() {
        val bank = account("Synthetic Bank", Provider.RYT)
        store.write { saveSharedBill(bill("Synthetic Ali", 0, 900, null)) }
        assertEquals(-900L to 900L, person().netSen to spent())
        store.write { settleUp("Synthetic Ali", false, 500, at, bank) }
        store.write { settleUp("Synthetic Ali", false, 400, at, null) }
        assertTrue(person().isSettled); assertEquals(-500L, balance(bank)); assertEquals(900L, spent())
        for (entry in person().entries.filter { it.isPayment }) store.write { removeEntry(entry) }
        assertEquals(-900L, person().netSen); assertEquals(0L, balance(bank))
    }

    @Test fun renamingJoinsTwoPeople() {
        val bank = account("Synthetic Bank", Provider.RYT, 10_000)
        store.write { saveDebt(Debt(newId(), "Synthetic Ali", Direction.LENT, 700, at - 9), bank) }
        store.write { saveSharedBill(bill("Synthetic Al", 300, 0, bank)) }
        store.write { settleUp("Synthetic Al", true, 100, at, bank) }
        store.write { settleUp("Synthetic Al", true, 50, at, null) }
        store.write { renamePerson(person("Synthetic Al").payee, "synthetic ali") }
        val one = store.book().paybacks.people.single()
        assertEquals(850L to PaybackLedger.idOf("Synthetic Ali"), one.netSen to one.id)
    }

    @Test fun aFriendsTransferIsNeverAnOwnTransfer() {
        val bank = account("Synthetic Bank", Provider.RYT)
        val other = account("Synthetic Other", Provider.GXBANK)
        val came = alert(bank, 1_000, TransactionType.INCOME, "SYNTHETIC ALI")
        store.write { settleUp("Synthetic Ali", true, 0, at, null, came.id) }
        alert(other, 1_000, TransactionType.EXPENSE, "SYNTHETIC SHOP")
        store.write { pairOwnTransfers() }
        assertEquals(setOf(TransactionType.INCOME, TransactionType.EXPENSE), rows().map { it.type }.toSet())
    }

    @Test fun sameJsonAsTheIPhone() {
        val text = """{"amountSen":1500,"date":819820800,"id":"11111111-2222-4333-8444-55555555AAAA","incoming":true,"person":"Synthetic Ali","personID":"11111111-2222-4333-8444-55555555BBBB"}"""
        val payment = PersonPaymentType.read(JSONObject(text), "11111111-2222-4333-8444-55555555aaaa")
        assertEquals(PersonPayment("11111111-2222-4333-8444-55555555aaaa", "11111111-2222-4333-8444-55555555bbbb", "Synthetic Ali", true, 1_500, (819_820_800L + 978_307_200L) * 1000), payment)
        val written = JSONObject().put("id", payment.id.uppercase()).also { PersonPaymentType.write(it, payment) }
        fun fields(json: JSONObject) = json.keys().asSequence().associateWith { json.get(it).let { one -> (one as? Number)?.toDouble() ?: one } }
        assertEquals(fields(JSONObject(text)), fields(written))
    }
}
