package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** The same cases as AlertNoiseTests.swift. Every text is made up: none is a bank's real wording. */
class AlertNoiseTest {
    private fun row(text: String, status: Status, reason: String? = "Unrecognised Test notification") =
        Transaction(text, null, null, 1, "bank", source = Source.NOTIFICATION, status = status, rawText = text, reviewReason = reason, createdAt = 1, updatedAt = 1)
    private fun reason(text: String, vararg past: Transaction) = AlertNoise.reason(text, past.toList())

    private val payments = listOf("You spent RM5.00 at KEDAI UJIAN", "RM5.00 was debited from your account for FREE GIFT SHOP", "Payment of RM5.00 to WIN WIN MART",
        "Purchase of RM5.00 at KEDAI UJIAN with your card", "Your card was charged RM5.00 by OFFER HOUSE", "You've withdrawn RM50.00. Tap to see your balance", "RM5.00 received from ALI UJIAN",
        "You have received RM5.00 cashback", "Refund of RM5.00 from KEDAI UJIAN", "Reload of RM10.00 completed", "Your payment of RM5.00 was declined", "Transfer unsuccessful: RM5.00 to ALI UJIAN",
        "Money in: RM5.00 credited. Earn more with us", "Bayaran RM5.00 kepada KEDAI PERCUMA berjaya", "Anda telah menerima RM5.00", "RM5.00 dikreditkan ke akaun anda", "Pengeluaran sebanyak RM50.00",
        "Duit masuk RM5.00", "RM5.00 to KEDAI UJIAN", "Your bill of RM50.00 is due tomorrow", "Transaction amounting to RM5.00 on 1 Jan", "RM5.00 paid with DuitNow at KEDAI UJIAN", "Paid RM5.00 at GIFT SHOP", "Payment RM5.00 to GIFT SHOP", "RM5.00 was used at GIFT SHOP", "Card purchase RM5.00, FREE MARKET")

    @Test fun aPaymentAlwaysReachesReview() { for (text in payments) assertNull(text, reason(text)) }

    @Test fun advertsAndNoticesDoNot() {
        for (text in listOf("Get RM3 OFF your next ride", "Spend min RM30 and win a phone", "Just RM9 with code: UJIAN9", "Save from RM100 at 3.5% p.a. Tap to learn more", "Refer a friend, earn RM10",
            "Buy now with a min purchase of RM50 and claim your voucher", "Baucar RM5 percuma untuk anda", "Menang hadiah sehingga RM1,000", "Upgrade now, plans from RM5 a month", "Coffee for just RM5 today", "Ride home, code:UJIAN RM5"))
            assertEquals(text, AlertNoise.advert, reason(text))
        for (text in listOf("Your statement is ready", "Never share your password", "Up to 70% off everything", "Pay easily with your phone")) assertEquals(text, AlertNoise.noAmount, reason(text))
        for (text in listOf("Confirm card payment of RM5.00 to KEDAI UJIAN?", "Test Bank\nApprove RM5.00 to KEDAI UJIAN?", "Sahkan pembayaran RM5.00 kepada KEDAI UJIAN?")) assertEquals(text, AlertNoise.question, reason(text))
    }

    @Test fun learnsFromWhatTheUserDismisses() {
        val news = "Your plan renews on 3 May for RM5.00 a month"
        val next = "Your plan renews on 9 June for RM7.00 a month"
        assertNull(reason(next))
        assertEquals(AlertNoise.dismissed, reason(next, row(news, Status.DISCARDED)))
        assertEquals("the model's reading was dismissed", AlertNoise.dismissed, reason(next, row(news, Status.DISCARDED, AiReading.reason)))
        assertNull("still waiting", reason(next, row(news, Status.NEEDS_REVIEW)))
        assertNull("the other half of a transfer was no advert", reason(next, row(news, Status.DISCARDED, "Other half of a transfer")))
        for (text in payments) if (text != "RM5.00 to KEDAI UJIAN" && "due" !in text && "Duit" !in text) assertNull(text, reason(text, row(text, Status.DISCARDED)))
    }

    @Test fun whatTheUserKeepsStays() {
        val points = "You could earn RM5.00 from your savings pot this week"
        assertEquals(AlertNoise.advert, reason(points))
        assertNull(reason(points.replace("5.00", "9.00"), row(points, Status.NEEDS_REVIEW, AlertNoise.kept)))
        assertNull("converted", reason(points, row(points, Status.CONFIRMED)))
    }
}
