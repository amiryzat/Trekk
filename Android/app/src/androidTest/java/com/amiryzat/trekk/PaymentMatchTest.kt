package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** The same cases as PaymentMatchTests.swift, in a real store in memory. All data is synthetic. */
class PaymentMatchTest {
    private val now = LocalDate.of(2027, 1, 10).startMs + 3_600_000
    private val day = 86_400_000L
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
    private val bank = store.write(now) { createAccount("Synthetic bank", Provider.RYT, 100_000) }
    private fun lines(p: Purchase) = store.book().ledger.lines(p.id).map { it.remainingSen }

    private fun log(sen: Long, at: Long = now, type: TransactionType = TransactionType.EXPENSE, account: String = bank.id) =
        Transaction(newId(), type, sen, at, account, merchant = "Synthetic lender", source = Source.NOTIFICATION, createdAt = now, updatedAt = now)
            .also { store.write(now) { put(Kinds.transactions, it) } }

    private fun plan(mode: BillPayment = BillPayment.ON_CHECK) = store.write(now) {
        savePurchase(Purchase(accountId = payLaterAccountId(PayLaterProvider.ATOME, Ledger.day(now)), item = "Synthetic plan", purchasedAt = now, originalPriceSen = 30_000,
            schedule = PayLaterMath.schedule(30_000, 3, Ledger.day(now)), paidFromAccountId = bank.id, tracksInBills = true, paymentMode = mode, createdAt = now, updatedAt = now))
    }

    @Test fun aBalanceIsExactEvenWithAPaymentFromAPhoneWhoseClockIsAhead() {
        val ahead = now + 600_000
        store.write(now) { put(Kinds.transactions, Transaction(newId(), TransactionType.EXPENSE, 1_000, ahead, bank.id, createdAt = ahead, updatedAt = ahead)) }
        store.write(now + 1) { setOpeningBalance(bank.id, 5_000) }
        assertEquals(5_000L, store.book().balances[bank.id])
        store.write(now + 2) { adjustBalance(bank.id, 7_000, "") }
        assertEquals(7_000L, store.book().balances[bank.id])
        store.write(now + 3) { put(Kinds.transactions, Transaction(newId(), TransactionType.EXPENSE, 300, now, bank.id, createdAt = now + 3, updatedAt = now + 3)) }
        assertEquals(6_700L, store.book().balances[bank.id])
    }

    @Test fun tickingOffersTheLoggedPaymentAndUndoKeepsIt() {
        val p = plan()
        val logged = log(10_000, now - 2 * day)
        val found = assertThrows(LoggedPaymentFound::class.java) { store.write(now) { tickInstalment(p.id, 2) } }
        assertEquals(listOf(logged.id), found.payments.map { it.id })
        assertEquals(listOf(10_000L, 10_000L, 10_000L), lines(p))

        store.write(now) { loggedPayment = logged.id; tickInstalment(p.id, 2) }
        val row = store.book().confirmed.single()
        assertEquals(listOf(10_000L, 0L, 10_000L), lines(p))
        assertEquals(90_000L, store.book().balances[bank.id])
        assertNull("older versions delete a payment that has an instalment here", row.payLaterInstalment)
        val json = Kinds.transactions.encode(row)
        assertEquals("""{"matchedPayment":2}""", json.getJSONObject("extra").toString())
        assertEquals(row, Kinds.transactions.decode(JSONObject(json.toString())))

        store.write(now) { untickInstalment(p.id, 2) }
        assertEquals(logged.id to TransactionExtra(), store.book().confirmed.single().let { it.id to it.extra })
        assertEquals(listOf(10_000L, 10_000L, 10_000L), lines(p))
        store.write(now) { loggedPayment = ANOTHER_PAYMENT; tickInstalment(p.id, 2) }
        assertEquals(2, store.book().confirmed.size)
    }

    @Test fun onlyAPaymentThatFitsIsOffered() {
        val p = plan()
        val other = store.write(now) { createAccount("Synthetic other", Provider.GXBANK) }
        log(10_001); log(10_000, account = other.id); log(10_000, now - 8 * day); log(10_000, type = TransactionType.INCOME)
        store.write(now) { tickInstalment(p.id, 1); tickInstalment(p.id, 2) }
        assertEquals(listOf(0L, 0L, 10_000L), lines(p))
    }

    @Test fun settlingAsksBeforeItChangesThePlan() {
        val p = plan()
        val logged = log(29_000)
        assertThrows(LoggedPaymentFound::class.java) { store.write(now) { settlePurchase(p.id, 29_000, now, bank.id) } }
        assertEquals(30_000L, store.book().ledger.remainingSen(p.id))
        store.write(now) { loggedPayment = logged.id; settlePurchase(p.id, 29_000, now, bank.id) }
        assertEquals(0L to 71_000L, store.book().ledger.remainingSen(p.id) to store.book().balances[bank.id])
        store.write(now) { reversePayment(logged.id) }
        assertEquals(logged.id, store.book().confirmed.single().id)
    }

    @Test fun anAutomaticPlanOnlyMatchesItsNextInstalment() {
        val p = plan(BillPayment.AUTOMATIC)
        val logged = log(10_000)
        store.write(now) { tickInstalment(p.id, 2) } // not offered, so recorded
        store.write(now) { untickInstalment(p.id, 2) }
        assertThrows(LoggedPaymentFound::class.java) { store.write(now) { tickInstalment(p.id, 1) } }
        store.write(now) { loggedPayment = logged.id; tickInstalment(p.id, 1) }
        store.write(now) { payDueInstalments() }
        assertEquals(logged.id, store.book().confirmed.single().id)
    }

    @Test fun aLinkedPaymentIsNotPairedOrDroppedForTheOtherPhonesCopy() {
        fun row(id: String, type: TransactionType, account: String, by: String, created: Long) = Transaction(id, type, 10_000, now, account, merchant = "Synthetic lender",
            source = Source.NOTIFICATION, method = PaymentMethod.BANK_TRANSFER, createdAt = created, updatedAt = created, loggedBy = by)
        val linked = row("l", TransactionType.EXPENSE, "bank", "a", now + 5).copy(payLaterPurchaseId = "p")
        val copy = row("c", TransactionType.EXPENSE, "bank", "b", now)
        assertEquals(listOf("c"), CrossPhone.resolve(listOf(copy), listOf(linked)).discard)
        assertEquals(listOf("c"), CrossPhone.resolve(listOf(linked), listOf(copy)).discard)
        assertEquals(CrossPhone.Result(emptyList(), emptyList(), emptyList()), CrossPhone.resolve(listOf(row("i", TransactionType.INCOME, "other", "b", now)), listOf(linked)))
        val income = AlertPipeline.decide(Alert("", "You've received RM100.00 from SYNTHETIC LENDER on 1 Jan.", now), "Ryt Bank", Account("other", "Synthetic", Provider.RYT, 0, 0), listOf(linked), emptyList())
        assertTrue(income is Outcome.Log)
    }

    @Test fun editingARunningBalanceBillKeepsItsPayment() {
        val bill = store.write(now) { createRunningBalance("Synthetic postpaid", PayLaterProvider.GRAB, 4_500, Ledger.day(now), bank.id, true, BillPayment.ON_CHECK, null) }
        store.write(now) { tickInstalment(bill.id, 1) }
        // The user's own category on the payment stays: a bill has none.
        val food = store.write(now) { saveCategory(null, "Synthetic food", "gift", 0x123456); book.categories.first { it.name == "Synthetic food" } }
        store.write(now) { put(Kinds.transactions, book.confirmed.single().copy(categoryId = food.id)) }
        val edited = store.write(now + day) { addStatement(bill.accountId, 6_000, Ledger.day(now).plusDays(40), null, bill.tracksInBills, bill.paymentMode, bill) }
        assertEquals(bill.id to bill.purchasedAt, edited.id to edited.purchasedAt)
        assertNotEquals(bill.item, edited.item)
        assertEquals(1, store.book().purchases.size)
        assertEquals(listOf(1_500L), lines(bill))
        assertEquals(food.id, store.book().confirmed.single().categoryId)
    }
}
