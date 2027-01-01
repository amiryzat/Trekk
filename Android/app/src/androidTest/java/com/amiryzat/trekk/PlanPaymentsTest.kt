package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** The same cases as PlanPaymentsTests.swift, in a real store in memory. All data is synthetic. */
class PlanPaymentsTest {
    private val now = LocalDate.of(2027, 3, 10).startMs + 3_600_000
    private val day = 86_400_000L
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
    private val bank = store.write(now) { createAccount("Synthetic bank", Provider.RYT, 100_000) }
    private val shopping = store.book().categories.first().id
    private fun left(p: Purchase) = store.book().ledger.lines(p.id).map { it.remainingSen }
    private val rows get() = store.book().confirmed
    private fun combine() = store.write(now) { combinePlanPayments() }

    private fun log(sen: Long, name: String = "TIKTOK SHOP SYNTHETIC", at: Long = now) =
        Transaction(newId(), TransactionType.EXPENSE, sen, at, bank.id, merchant = name, source = Source.NOTIFICATION, rawText = "synthetic", createdAt = now, updatedAt = now)
            .also { store.write(now) { put(Kinds.transactions, it) } }

    private fun plan(name: String, monthly: Long, category: String? = null, mode: BillPayment = BillPayment.ON_CHECK, due: Long = 3) = store.write(now) {
        val first = Ledger.day(now).plusDays(due)
        savePurchase(Purchase(accountId = payLaterAccountId(PayLaterProvider.TIKTOK, first), item = name, purchasedAt = now, originalPriceSen = monthly * 3, categoryId = category,
            schedule = PayLaterMath.schedule(monthly * 3, 3, first), paidFromAccountId = bank.id, tracksInBills = true, paymentMode = mode, createdAt = now, updatedAt = now))
    }
    private fun two(mode: BillPayment = BillPayment.ON_CHECK, due: Long = 3) = plan("Synthetic phone", 10_000, shopping, mode, due) to plan("Synthetic soap", 250, null, mode, due)

    @Test fun onePaymentTicksEverythingItCovers() {
        val (big, small) = two()
        val paid = log(10_250)
        assertEquals(1, combine().size)
        val row = rows.single()
        assertEquals(paid.id, row.id)
        assertEquals(10_250L to 0L, row.planParts.sumOf { it.amountSen } to row.freeSen)
        assertEquals(listOf(0L, 10_000L, 10_000L) to listOf(0L, 250L, 250L), left(big) to left(small))
        assertEquals(shopping to true, row.categoryId to row.autoCategory)
        assertEquals(89_750L, store.book().balances[bank.id])
        assertEquals(row, Kinds.transactions.decode(JSONObject(Kinds.transactions.encode(row).toString())))
        assertTrue(combine().isEmpty())
        assertNull(row.duplicate(now).extra.plans)
    }

    @Test fun ticksBeforeTheAlertAreReplaced() {
        val (big, small) = two()
        store.write(now) { tickInstalment(big.id, 1); tickInstalment(small.id, 1) }
        assertEquals(2, rows.size)
        val paid = log(10_250)
        assertEquals(2, combine().single().replaced.size)
        assertEquals(paid.id, rows.single().id)
        assertEquals(listOf(0L, 10_000L, 10_000L) to listOf(0L, 250L, 250L), left(big) to left(small))
    }

    @Test fun undoingOneLeavesThePaymentAndTheOther() {
        val (big, small) = two()
        val paid = log(10_250)
        combine()
        store.write(now) { untickInstalment(small.id, 1) }
        assertEquals(paid.id, rows.single().id)
        assertEquals(listOf(0L, 10_000L, 10_000L) to listOf(250L, 250L, 250L), left(big) to left(small))
        store.write(now) { untickInstalment(big.id, 1) }
        assertTrue("what the user took out stays out", combine().isEmpty())
        assertEquals(emptyList<PlanPart>(), Kinds.transactions.decode(JSONObject(Kinds.transactions.encode(rows.single()).toString())).extra.plans)
        store.write(now) { loggedPayment = paid.id; tickInstalment(big.id, 1) }
        store.write(now) { deleteTransaction(paid.id) }
        assertEquals(listOf(10_000L, 10_000L, 10_000L), left(big))
    }

    @Test fun aPaymentWithMoreInItIsOfferedForEachTick() {
        val (big, small) = two()
        val paid = log(15_000)
        assertTrue(combine().isEmpty())
        for (p in listOf(big, small)) {
            val found = assertThrows(LoggedPaymentFound::class.java) { store.write(now) { tickInstalment(p.id, 1) } }
            assertEquals(listOf(paid.id), found.payments.map { it.id })
            store.write(now) { loggedPayment = paid.id; tickInstalment(p.id, 1) }
        }
        assertEquals(4_750L to 250L, rows.single().let { it.freeSen to it.senFor(small.id) })
        store.write(now) { tickInstalment(big.id, 2) } // not enough left, so it is recorded
        assertEquals(2, rows.size)
        store.write(now) { reversePayment(paid.id, small.id) }
        assertEquals(listOf(0L, 0L, 10_000L) to listOf(250L, 250L, 250L), left(big) to left(small))
    }

    @Test fun recordAnotherIsRespected() {
        val (big, _) = two()
        log(10_250)
        store.write(now) { loggedPayment = ANOTHER_PAYMENT; tickInstalment(big.id, 1) }
        assertTrue(combine().isEmpty())
        assertEquals(2, rows.size)
    }

    @Test fun onlyTheLendersNameAndTheExactAmountCount() {
        two()
        log(10_250, "Synthetic shop"); log(10_249); log(10_000)
        assertTrue(combine().isEmpty())
        for (name in listOf("TikTok Shop", "TIKTOKSHOP", "Tik Tok Shop", "PAYMENT TIKTOK")) assertTrue(name, PayLaterProvider.TIKTOK.isNamed(name))
        for (name in listOf("Synthetic shop", "Shopee", "", "TIK", null)) assertFalse("$name", PayLaterProvider.TIKTOK.isNamed(name))
    }

    @Test fun theOldestOverdueBillGoesFirst() {
        val (big, small) = two(due = -33)
        log(10_250)
        combine()
        assertEquals(listOf(0L, 10_000L, 10_000L), left(big))
        log(20_500, at = now + day)
        combine()
        assertEquals(listOf(0L, 0L, 0L) to listOf(0L, 0L, 0L), left(big) to left(small))
    }

    @Test fun changingOrDeletingWhatItPaid() {
        val (big, small) = two()
        log(10_250)
        combine()
        store.write(now) { deletePurchase(small.id) }
        assertEquals(1, rows.single().planParts.size)
        store.write(now) { saveTransaction(rows.single().copy(amountSen = 10_100)) }
        assertEquals(listOf(0L, 10_000L, 10_000L), left(big))
        store.write(now) { saveTransaction(rows.single().copy(amountSen = 9_000)) }
        assertEquals(listOf(10_000L, 10_000L, 10_000L), left(big))
    }

    @Test fun aPlanAddedLaterExplainsThePayment() {
        two()
        log(10_650)
        assertTrue(combine().isEmpty())
        plan("Synthetic cable", 400)
        assertEquals(3, rows.single().planParts.size)
    }

    @Test fun automaticPlansDontPayTwice() {
        two(BillPayment.AUTOMATIC, 0)
        store.write(now) { payDueInstalments() }
        assertEquals(2, rows.size)
        val paid = log(10_250)
        combine()
        store.write(now) { payDueInstalments() }
        assertEquals(paid.id, rows.single().id)
    }

    @Test fun identicalOrdersAreMultipliedNotSplitAgain() {
        val first = Ledger.day(now)
        val one = Purchase(accountId = "", item = "Synthetic biscuit", purchasedAt = now, originalPriceSen = 1_000, schedule = PayLaterMath.schedule(1_000, 6, first), tenure = 6, createdAt = now, updatedAt = now)
        val pair = one.times(2)
        assertEquals(listOf(332L, 332L, 332L, 332L, 332L, 340L), pair.schedule.map { it.amountSen })
        assertEquals("2× Synthetic biscuit" to 2, pair.title to pair.count)
        assertEquals(one, pair.single)
        assertEquals(one, one.times(1))
        assertEquals(pair, Kinds.purchases.decode(JSONObject(Kinds.purchases.encode(pair).toString())))
        val draft = LoanDraft.editing(pair.single, PayLaterProvider.TIKTOK).copy(quantity = pair.count)
        assertEquals("10.00", draft.amount)
    }
}
