package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import java.time.LocalDateTime
import org.junit.Assert.*
import org.junit.Test

/** The same cases as AlertReaderTests.swift. Every text is made up: none is a bank's real wording. */
class AlertReaderTest {
    private fun read(type: TransactionType, sen: Long, name: String, method: PaymentMethod?) = ParseResult.Parsed(type, sen, name, method)

    @Test fun readsWhatPlainlySaysAPaymentWentThrough() {
        for ((text, expected) in listOf(
            "You spent RM5.00 at KEDAI UJIAN" to read(TransactionType.EXPENSE, 500, "KEDAI UJIAN", null),
            "Payment successful\nRM1,234.50 to KEDAI UJIAN" to read(TransactionType.EXPENSE, 123450, "KEDAI UJIAN", null),
            "Successful payment of RM11.10 to GSC UJIAN on 01 Jan 2026 12:00:00. Did not perform this transaction? Please call 03-00000000. FPX ID: 0000000000000000" to read(TransactionType.EXPENSE, 1110, "GSC UJIAN", PaymentMethod.WEB_PAYMENT),
            "Paid RM9.90 at 99 KEDAI-2027 with your card. Not you? Call us" to read(TransactionType.EXPENSE, 990, "99 KEDAI-2027", PaymentMethod.CARD),
            "Purchase of MYR 5.00 at THE KEDAI UJIAN using your Visa was successful" to read(TransactionType.EXPENSE, 500, "THE KEDAI UJIAN", null),
            "DuitNow QR\nYou've paid RM5 to WARUNG UJIAN." to read(TransactionType.EXPENSE, 500, "WARUNG UJIAN", PaymentMethod.QR),
            "Transfer of RM5.00 to ALI UJIAN is successful." to read(TransactionType.EXPENSE, 500, "ALI UJIAN", PaymentMethod.BANK_TRANSFER),
            "RM5.00 successfully transferred to ALI UJIAN via DuitNow" to read(TransactionType.EXPENSE, 500, "ALI UJIAN", PaymentMethod.BANK_TRANSFER),
            "RM5.00 has been debited for a payment to KEDAI UJIAN, Ref 123" to read(TransactionType.EXPENSE, 500, "KEDAI UJIAN", null),
            "Bayaran RM5.00 kepada KEDAI UJIAN berjaya" to read(TransactionType.EXPENSE, 500, "KEDAI UJIAN", null),
            "Pindahan RM5.00 kepada ALI UJIAN telah berjaya" to read(TransactionType.EXPENSE, 500, "ALI UJIAN", PaymentMethod.BANK_TRANSFER),
            "You\u2019ve received RM5.00 from ALI UJIAN" to read(TransactionType.INCOME, 500, "ALI UJIAN", PaymentMethod.BANK_TRANSFER),
            "DuitNow Transfer\nRM5.00 from ALI UJIAN has been credited to your account" to read(TransactionType.INCOME, 500, "ALI UJIAN", PaymentMethod.BANK_TRANSFER),
            "Anda telah menerima RM5.00 daripada ALI UJIAN" to read(TransactionType.INCOME, 500, "ALI UJIAN", PaymentMethod.BANK_TRANSFER),
            "You have received a payment of RM5.00 from ALI UJIAN. We will never ask for your password." to read(TransactionType.INCOME, 500, "ALI UJIAN", PaymentMethod.BANK_TRANSFER),
        )) assertEquals(text, expected, AlertReader.read(text))
    }

    @Test fun leavesEverythingElseToTheUser() {
        for (text in listOf(
            "RM5.00 to KEDAI UJIAN",
            "Payment of RM5.00 to KEDAI UJIAN",
            "Your payment of RM5.00 to KEDAI UJIAN was declined",
            "Unsuccessful payment of RM5.00 to KEDAI UJIAN",
            "Payment of RM5.00 to KEDAI UJIAN was not successful",
            "Payment of RM5.00 to KEDAI UJIAN is being processed",
            "Payment of RM5.00 to KEDAI UJIAN is pending",
            "Bayaran RM5.00 kepada KEDAI UJIAN gagal",
            "Confirm card payment of RM5.00 to KEDAI UJIAN?",
            "You paid RM5.00 to KEDAI UJIAN?",
            "You will be charged RM5.00 at KEDAI UJIAN",
            "Once paid, RM5.00 to KEDAI UJIAN",
            "Your card was charged RM5.00 at KEDAI UJIAN. The amount is on hold",
            "You spent RM5.00 at KEDAI UJIAN. Balance RM10.00",
            "You spent RM5.00 at KEDAI UJIAN. Your balance is low",
            "You've spent RM500.00 at KEDAI UJIAN this month",
            "Spend RM30 at KEDAI UJIAN",
            "Spent RM30 at KEDAI UJIAN? Win a phone",
            "You've received RM5 cashback from KEDAI UJIAN",
            "Refund of RM5.00 from KEDAI UJIAN received",
            "RM5.00 has been debited from your account",
            "RM5.00 credited to your account",
            "You have received RM5.00",
            "ALI UJIAN has sent RM5.00 to you",
            "ALI UJIAN requested RM5.00 from you",
            "ALI UJIAN has sent you RM5.00 from UJIAN BANK",
            "Reload of RM10.00 to DOMPET UJIAN successful",
            "RM5.00 transferred to account 1234567890",
            "Payment of RM5.00 to 1234 successful",
            "You've withdrawn RM50.00 at ATM UJIAN",
            "You've paid RM5.00",
            "Your statement is ready",
            "Your OTP is 123456. RM5.00 paid at KEDAI UJIAN",
            "Your bill of RM5.00 to KEDAI UJIAN is due, not paid",
            "Your payment limit of RM5.00 to KEDAI UJIAN was successful",
        )) assertNull(text, AlertReader.read(text))
    }

    /** An alert that comes after the phone was offline is filed at the time it says. */
    @Test fun aLateAlertKeepsItsOwnTime() {
        fun at(day: Int, hour: Int, minute: Int, second: Int = 0) = LocalDateTime.of(2026, 1, day, hour, minute, second).atZone(Ledger.zone).toInstant().toEpochMilli()
        val arrived = at(3, 12, 0)
        assertEquals(at(2, 22, 5, 0), AlertReader.time("You've paid RM5.00 to KEDAI UJIAN on 02/01/2026, 10:05 PM (GMT+8) using your Main Account.", arrived))
        assertEquals(at(2, 9, 2, 55), AlertReader.time("Payment on 02 Jan 2026 09:02:55. FPX ID: 0", arrived))
        assertEquals(at(2, 0, 38, 36), AlertReader.time("RM 1.00 on 02 Jan 2026, 12:38:36 AM.", arrived))
        assertEquals(at(2, 20, 25, 19), AlertReader.time("RM 1.00 on 2026-01-02T20:25:19.846.", arrived))
        assertEquals(at(2, 12, 30, 0), AlertReader.time("pada 2 Januari 2026 12:30 PM", arrived))
        for (text in listOf(
            "You've paid RM5.00 to KEDAI UJIAN",
            "RM5.00 on 03/01/2026, 11:57 AM",
            "RM5.00 on 03/01/2026, 12:30 PM",
            "RM5.00 on 01/06/2025, 10:00 AM",
            "RM5.00 on 28/13/2025, 10:00 AM",
            "RM5.00 on 31/02/2026, 10:00 AM",
            "RM5.00 on 02/01/2026",
            "RM5.00 on 02/01/2026, 25:00",
        )) assertEquals(text, arrived, AlertReader.time(text, arrived))
    }
}
