package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** Setel's real wording, with made-up payments. */
class FuelHoldTest {
    private val now = 1_800_000_000_000L
    private val minute = 60_000L
    private fun final(amount: String) = "Fuelling completed! \uD83D\uDE80\nYou\u2019ve paid RM$amount using your bank card and earned 6 Mesra Rewards points based on litres pumped and your membership tier. \u27A1\uFE0F"
    private val hold = "RM8 is temporarily on hold\nYou'll only be charged for the actual fuel you pump. Any unused amount will be returned to your debit or credit card."
    private val promo = "Celebrate with RM70 EXTRA Cashback on your next fuelling!"

    private fun paid(id: String, sen: Long, at: Long = now, shop: String = "SETEL") = Transaction(id, TransactionType.EXPENSE, sen, at, "ryt", merchant = shop,
        source = Source.NOTIFICATION, method = PaymentMethod.CARD, createdAt = at, updatedAt = at)
    private fun alert(id: String, amount: String, at: Long) = Transaction(id, TransactionType.EXPENSE, Money.parse(amount), at, "ryt", merchant = "Setel",
        source = Source.NOTIFICATION, status = Status.NEEDS_REVIEW, rawText = final(amount), reviewReason = FuelHold.waitingReason, createdAt = at, updatedAt = at)

    @Test fun onlyTheFinalAlertHasACharge() {
        assertEquals(710L, FuelHold.charged(final("7.1")))
        assertEquals(125_050L, FuelHold.charged(final("1,250.50")))
        for (text in listOf(hold, promo, final("0.00"), "")) assertNull(text, FuelHold.charged(text))
    }

    @Test fun findsThePaymentItBelongsTo() {
        fun found(vararg rows: Transaction) = FuelHold.find(rows.toList()).map { Triple(it.payment, it.alert, it.amountSen) }
        assertEquals("hold first", listOf(Triple("p", "a", 710L)), found(paid("p", 800), alert("a", "7.1", now + 5 * minute)))
        assertEquals("alert first", listOf(Triple("p", "a", 710L)), found(alert("a", "7.1", now - minute), paid("p", 800, shop = "Setel Ujian")))
        assertEquals("edge of the window", 1, found(paid("p", 800), alert("a", "7.1", now + FuelHold.windowMs)).size)
        assertEquals("too late", emptyList<Any>(), found(paid("p", 800), alert("a", "7.1", now + FuelHold.windowMs + 1)))
        assertEquals("another shop", emptyList<Any>(), found(paid("p", 800, shop = "KEDAI UJIAN"), alert("a", "7.1", now)))
        assertEquals("more than was held", emptyList<Any>(), found(paid("p", 700), alert("a", "7.1", now)))
        assertEquals("two fuellings", listOf(Triple("p1", "a1", 710L), Triple("p2", "a2", 500L)),
            found(paid("p2", 1_000, now + 15 * minute), alert("a2", "5.00", now + 18 * minute), alert("a1", "7.1", now + 3 * minute), paid("p1", 800)))
    }

    @Test fun correctedPaymentsStay() {
        val done = paid("p", 710).copy(reviewReason = FuelHold.doneReason, loggedBy = "A")
        assertEquals("a later, smaller one", emptyList<Any>(), FuelHold.find(listOf(done, alert("a", "5.00", now + minute))))
        assertEquals("the same alert from another phone", "p", FuelHold.find(listOf(done, alert("a", "7.1", now + minute))).single().payment)
        // The bank's alert reached two phones and one of them already has the final price.
        val held = paid("h", 800).copy(loggedBy = "B")
        assertEquals(listOf("h"), CrossPhone.resolve(listOf(held), listOf(done)).discard)
        assertEquals(listOf("h"), CrossPhone.resolve(listOf(done), listOf(held)).discard)
        assertEquals(emptyList<String>(), CrossPhone.resolve(listOf(held.copy(merchant = "KEDAI UJIAN")), listOf(done)).discard)
    }

    @Test fun setelIsNeverReadAsABank() {
        fun decide(text: String) = AlertPipeline.decide(Alert(text.substringBefore("\n"), text.substringAfter("\n", ""), now), "Setel", Account("ryt", "Ryt", Provider.RYT, 0, 0), emptyList(), emptyList())
        assertEquals(Outcome.Review(FuelHold.waitingReason), decide(final("7.1")))
        for (text in listOf(hold, promo, "RM8.00 paid at SETEL using your Main Account.", "Your OTP is 123456")) assertEquals(text, Outcome.Ignore, decide(text))
    }
}
