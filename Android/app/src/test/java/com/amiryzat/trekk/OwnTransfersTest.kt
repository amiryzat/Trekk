package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import com.amiryzat.trekk.domain.TransactionType.*
import org.junit.Assert.*
import org.junit.Test

/** Synthetic wording: not claimed to be any bank's. */
class OwnTransfersTest {
    private val now = 1_800_000_000_000L
    private fun sent(id: String = "ryt", at: Long = now, account: String = "ryt", type: TransactionType = EXPENSE, sen: Long = 10_000) = Transaction(id, type, sen, at, account, merchant = "UJIAN",
        source = Source.NOTIFICATION, method = PaymentMethod.BANK_TRANSFER, createdAt = at, updatedAt = at)
    private fun alert(text: String, id: String = "mbb", at: Long = now + 60_000, account: String = "mbb", why: String = "Unrecognised Maybank notification") = Transaction(id, null, null, at, account,
        source = Source.NOTIFICATION, status = Status.NEEDS_REVIEW, rawText = text, reviewReason = why, createdAt = at, updatedAt = at)
    private val came = "RM100.00 has been credited to your account. Balance RM812.33"

    @Test fun directions() {
        for (text in listOf(came, "You have received RM5 from UJIAN", "RM5 was transferred to your account by UJIAN", "Duit masuk RM5 daripada UJIAN", "Anda telah menerima RM5", "Incoming transfer of RM5"))
            assertEquals(text, INCOME, OwnTransfers.direction(text))
        for (text in listOf("You've sent RM5 to UJIAN", "RM5 has been debited from your account", "RM5 was sent from your account to UJIAN", "You have transferred RM5 to your account at Bank Ujian", "Pemindahan RM5 kepada UJIAN berjaya", "Anda telah memindahkan RM5"))
            assertEquals(text, EXPENSE, OwnTransfers.direction(text))
        for (text in listOf("RM5 paid at KEDAI UJIAN", "Card purchase RM5", "RM5 successful", "RM5 cashback credited", "RM5 received and sent")) assertNull(text, OwnTransfers.direction(text))
    }

    @Test fun pairsWithTheOtherBank() {
        for (rows in listOf(listOf(sent(), alert(came)), listOf(alert(came, at = now - 60_000), sent()))) {
            val pair = OwnTransfers.find(rows).single()
            assertEquals(listOf("ryt", "mbb", "ryt", "mbb"), listOf(pair.keep, pair.remove, pair.outgoing.accountId, pair.incoming.accountId))
        }
        val into = OwnTransfers.find(listOf(alert("RM100.00 was sent from your account"), sent(type = INCOME))).single()
        assertEquals("mbb" to "ryt", into.outgoing.accountId to into.incoming.accountId)
        assertEquals("two unread alerts, the earlier stays", "a", OwnTransfers.find(listOf(alert("You sent RM100 to UJIAN", "a", now, "bimb"), alert(came, "b"))).single().keep)
    }

    /** Left in Review before Trekk knew the wording, then the other bank's alert arrives. */
    @Test fun knownWordingInReview() {
        val past = sent("past", now - 86_400_000).copy(type = TRANSFER, destinationId = "mbb", merchant = "AHMAD AMIRUL TESTING B")
        fun pay(who: String) = alert("Maybank2u: Scan & Pay\nSuccessful payment of RM 100.00 to $who. REF: QR00000000.", why = AiReading.reason)
        val paid = sent("tng", account = "tng", type = INCOME).copy(method = PaymentMethod.QR, merchant = null)
        val pair = OwnTransfers.find(listOf(past, pay("AHMADAMIRULTESTINGBINUJIAN"), paid)).single()
        assertEquals(listOf("tng", "mbb", "AHMADAMIRULTESTINGBINUJIAN"), listOf(pair.keep, pair.outgoing.accountId, pair.outgoing.merchant))
        assertEquals(emptyList<Any>(), OwnTransfers.find(listOf(past, pay("KEDAI UJIAN"), paid)))
    }

    /** AEON's alert says neither how nor to whom, so the other half decides. Real wording, made-up names. */
    @Test fun aeonNamesNobody() {
        val aeon = { text: String -> NotificationParser.parse(Provider.AEON, text) }
        val body = "You have performed a transaction amounting to RM 100.00 on 01 Jan 2026, 08:38:36 PM."
        assertEquals(ParseResult.Parsed(EXPENSE, 10_000, null, null), aeon(body))
        assertEquals(ParseResult.Parsed(INCOME, 100, null, PaymentMethod.BANK_TRANSFER), aeon("You have received a DuitNow Transfer of RM 1.00 on 2026-01-01T20:25:19.846."))
        val past = sent("past", now - 86_400_000).copy(type = TRANSFER, destinationId = "mbb", merchant = "AHMAD AMIRUL TESTING B")
        val account = Account("aeon", "Aeon", Provider.AEON, 0, 0)
        val spent = sent("aeon", account = "aeon").copy(merchant = null, method = null, loggedBy = "X")
        for ((who, moved) in listOf("AHMAD AMIRUL TESTING BIN UJIAN" to true, null to true, "SITI UJIAN" to false)) {
            val into = sent(type = INCOME, at = now + 4_000).copy(merchant = who, loggedBy = "I")
            // Waiting in Review from before.
            val pair = OwnTransfers.find(listOf(past, alert("Your payment is successful!\n$body", at = now, account = "aeon", why = AiReading.reason), into)).singleOrNull()
            assertEquals("$who", if (moved) "aeon" to "ryt" else null, pair?.let { it.outgoing.accountId to it.incoming.accountId })
            // On one phone, either alert first.
            val outcome = AlertPipeline.decide(Alert("Your payment is successful!", body, now + 8_000), "AEON Bank", account, listOf(past, into), emptyList())
            assertEquals("$who", moved, outcome is Outcome.Pair)
            val ryt = AlertPipeline.decide(Alert("", "You've received RM100.00 from ${who ?: "AHMAD AMIRUL TESTING B"} on 01/01/2026", now + 4_000), "Ryt Bank", Account("ryt", "Ryt", Provider.RYT, 0, 0), listOf(past, spent), emptyList())
            assertEquals("$who", moved, ryt is Outcome.Pair)
            // On two phones, whichever syncs first.
            assertEquals("$who", moved, CrossPhone.resolve(listOf(into), listOf(past, spent)).pairs.isNotEmpty())
            assertEquals("$who", moved, CrossPhone.resolve(listOf(spent), listOf(past, into)).pairs.isNotEmpty())
        }
    }

    @Test fun leavesEverythingElseAlone() {
        fun none(why: String, vararg rows: Transaction) = assertEquals(why, emptyList<Any>(), OwnTransfers.find(rows.toList()))
        none("only one half", sent())
        none("other amount", sent(sen = 9_999), alert(came))
        none("same account", sent(account = "mbb"), alert(came))
        none("same direction", sent(), alert("You sent RM100.00 to UJIAN"))
        none("over 10 minutes", sent(), alert(came, at = now + 10 * 60_000 + 1))
        none("didn't go through", sent(), alert("Transfer of RM100.00 to your account failed"))
        none("not a transfer", sent(), alert("RM100.00 cashback credited to your account"))
        none("could be either", sent(), sent("ryt2"), alert(came))
        none("could be either", sent(), alert(came), alert(came, "bimb", account = "bimb"))
        none("handled elsewhere", sent(), alert(came, why = CrossPhone.possibleReason))
        none("shop payment", sent().copy(method = PaymentMethod.CARD), alert(came))
        none("both read", sent(), sent("tng", account = "tng", type = INCOME))
    }
}
