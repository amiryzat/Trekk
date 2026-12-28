package com.amiryzat.trekk

import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** What happens to alerts that are no payments. Made-up alerts, own database. */
class AlertNoiseStoreTest {
    private val store = Store(InstrumentationRegistry.getInstrumentation().targetContext, null)
    private fun post(text: String, at: Long) = store.handle("test.bank", "Test", text, at, at)
    private fun rows() = store.book().transactions.associateBy { it.rawText?.removePrefix("Test\n") }

    @Test fun advertsArePutAwayAndDismissingTeaches() {
        val account = store.write { createAccount("Synthetic", Provider.BANK_ISLAM, 0) }.id
        store.write { linkApp("test.bank", "Test", account, since = 0) }
        assertNull(post("Get RM3 OFF your next ride", 1_000_000))
        assertNull(post("Your statement is ready", 2_000_000))
        val plan = post("Your plan renews on 3 May for RM5.00 a month", 3_000_000)!!
        val payment = post("RM5.00 was debited at KEDAI UJIAN. Balance RM9.00", 4_000_000)!!
        assertEquals("a notice without an amount isn't stored", 3, store.book().transactions.size)
        assertEquals(Status.DISCARDED to AlertNoise.advert, rows()["Get RM3 OFF your next ride"]!!.let { it.status to it.reviewReason })
        assertEquals(setOf(plan.id, payment.id), store.book().review.map { it.id }.toSet())

        store.write { put(Kinds.transactions, plan.copy(id = "older", rawText = "Your plan renews on 1 April for RM5.00 a month")) }
        store.write { dismissReview(plan.id) }
        assertEquals("ones like it go too", listOf(payment.id), store.book().review.map { it.id })
        assertNull("and new ones stay out", post("Your plan renews on 9 June for RM7.00 a month", 5_000_000))

        val advert = rows()["Get RM3 OFF your next ride"]!!
        store.write { keepAlert(advert.id) }
        store.write { filterReview() }
        assertEquals("the user has the last word", Status.NEEDS_REVIEW, store.book()[Kinds.transactions][advert.id]!!.status)
        assertNotNull(post("Get RM4 OFF your next ride", 6_000_000))
        assertTrue("nothing counts as spent", store.book().confirmed.isEmpty())
        store.close()
    }

    /** An alert that waited until an update knew its wording. Rows are put there as an older version left them. */
    @Test fun waitingAlertsAreRecordedOnceTheirWordingIsKnown() {
        val mae = store.write { createAccount("Synthetic", Provider.MAYBANK, 0) }.id
        val ryt = store.write { createAccount("Synthetic two", Provider.RYT, 0) }.id
        val at = 1_800_000_000_000
        fun wait(id: String, amount: String, said: String = "Successful", reason: String = "Unrecognised Maybank notification", after: Long = 0) = store.write {
            put(Kinds.transactions, Transaction(id, null, null, at + after, mae, source = Source.NOTIFICATION, status = Status.NEEDS_REVIEW, createdAt = at, updatedAt = at, reviewReason = reason,
                rawText = "Maybank2u: FPX Payments\n$said payment of RM$amount to GSC UJIAN on 01 Jan 2026 12:00:00. Did not perform this transaction? FPX ID: 0000000000000000"))
        }
        fun paid(id: String, sen: Long, type: TransactionType, from: String, to: String? = null) = store.write {
            put(Kinds.transactions, Transaction(id, type, sen, at - 180_000, from, destinationId = to, source = Source.MANUAL, createdAt = at, updatedAt = at))
        }
        wait("new", "11.10"); paid("topup", 1110, TransactionType.TRANSFER, ryt, mae) // money that came in for it isn't the payment
        wait("twin a", "2.00"); wait("twin b", "2.00", after = 60_000)
        wait("ai", "3.00", reason = AiReading.reason)
        wait("by hand", "4.00"); paid("typed", 400, TransactionType.EXPENSE, mae)
        wait("failed", "5.00", said = "Unsuccessful")
        repeat(2) { store.write { pairOwnTransfers(); readReview(); filterReview() } }

        val rows = store.book()[Kinds.transactions]
        assertEquals(setOf("by hand", "failed"), store.book().review.map { it.id }.toSet())
        for ((id, sen) in mapOf("new" to 1110L, "twin a" to 200L, "twin b" to 200L, "ai" to 300L)) {
            val t = rows.getValue(id)
            assertEquals(id, listOf(Status.CONFIRMED, TransactionType.EXPENSE, sen, "GSC UJIAN", PaymentMethod.WEB_PAYMENT, mae, null), listOf(t.status, t.type, t.amountSen, t.extra.detected, t.method, t.accountId, t.reviewReason))
            assertEquals("Life & Entertainment", store.book().category(t.categoryId)?.name)
        }
        assertEquals(TransactionType.TRANSFER, rows.getValue("topup").type)
        store.close()
    }

    /** A wording no parser knows is recorded at once, at the time it says, until the user deletes one like it. */
    @Test fun aNewWordingIsRecordedAtOnce() {
        val account = store.write { createAccount("Synthetic", Provider.BANK_ISLAM, 0) }.id
        store.write { linkApp("test.bank", "Test", account, since = 0) }
        val paid = java.time.LocalDateTime.of(2026, 1, 2, 22, 5).atZone(Ledger.zone).toInstant().toEpochMilli()
        val late = post("You spent RM5.00 at KEDAI UJIAN on 02/01/2026, 10:05 PM", paid + 4 * 3_600_000)!!
        assertEquals(listOf(Status.CONFIRMED, TransactionType.EXPENSE, 500L, "KEDAI UJIAN", account, paid, null),
            listOf(late.status, late.type, late.amountSen, late.extra.detected, late.accountId, late.occurredAt, late.reviewReason))
        assertNull("the same alert again", post("You spent RM5.00 at KEDAI UJIAN on 02/01/2026, 10:05 PM", paid + 4 * 3_600_000))
        store.write { deleteTransaction(late.id) }
        assertEquals("the user didn't want it", Status.NEEDS_REVIEW, post("You spent RM7.00 at KEDAI UJIAN on 05/01/2026, 10:05 PM", paid + 3 * 86_400_000)!!.status)
        store.close()
    }

    /** What an older version put away as an advert counts once a parser knows the wording. Only then. */
    @Test fun alertsThatWerePutAwayAreReadAgain() {
        val mae = store.write { createAccount("Synthetic", Provider.MAYBANK, 0) }.id
        fun putAway(id: String, text: String, reason: String) = store.write {
            put(Kinds.transactions, Transaction(id, null, null, 1_800_000_000_000, mae, source = Source.NOTIFICATION, status = Status.DISCARDED, rawText = text, reviewReason = reason, createdAt = now, updatedAt = now))
        }
        putAway("advert", "Successful payment of RM11.10 to GSC UJIAN on 01 Jan 2026 12:00:00.", AlertNoise.advert)
        putAway("by the user", "Successful payment of RM12.10 to GSC UJIAN on 01 Jan 2026 12:00:00.", "Unrecognised Maybank notification")
        putAway("unsure", "You spent RM13.10 at KEDAI UJIAN", AlertNoise.dismissed)
        assertEquals(listOf("advert"), store.write { readReview() })
        assertEquals(listOf(1110L), store.book().confirmed.map { it.amountSen })
        store.close()
    }
}
