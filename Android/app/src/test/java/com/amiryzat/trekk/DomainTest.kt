package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.YearMonth

/** Ported from TrekkTests. Every name and amount is synthetic. */
class DomainTest {
    private val ryt = Account("ryt", "Ryt", Provider.RYT, 0, 0)
    private val tng = Account("tng", "TNG", Provider.TNG, 0, 0)
    private val categories = CategoryRules.defaultCategories.map { Category(it, it) }
    private val now = 1_800_000_000_000L
    private val method = PaymentMethod.BANK_TRANSFER

    private fun parsed(type: TransactionType, sen: Long, who: String, m: PaymentMethod?) = ParseResult.Parsed(type, sen, who, m)
    private fun leg(type: TransactionType, account: String, who: String, at: Long = now) = Transaction(
        "$account-$who", type, 100, at, account, merchant = who, source = Source.NOTIFICATION, method = method, createdAt = at, updatedAt = at)
    private fun decide(body: String, title: String = "", app: String = "Ryt Bank", account: Account = ryt, at: Long = now, rows: List<Transaction> = emptyList()) =
        AlertPipeline.decide(Alert(title, body, at), app, account, rows, categories)

    @Test fun money() {
        val valid = mapOf("12.50" to 1250L, "12.5" to 1250, "12" to 1200, "0.01" to 1, ".5" to 50, "RM12.50" to 1250, "rm 12.50" to 1250,
            "  RM1,250.00 " to 125_000, "1,234,567.89" to 123_456_789, "007" to 700, "10,000,000.00" to 1_000_000_000)
        for ((text, sen) in valid) assertEquals(text, sen, Money.parse(text))
        for (text in listOf("", "   ", "RM", "12.505", "0", "0.00", "10000000.01", "99999999999999999999", "-5", "+5", "abc", "1e3", "1.2.3",
            "12.", ".", "1,2", "1,2345", ",100", "12,", "١٢", "12 50", "RM RM5", "1.5,0")) assertNull(text, Money.parse(text))
        for ((sen, text) in mapOf(1250L to "RM12.50", 5L to "RM0.05", 0L to "RM0.00", 123_456_789L to "RM1,234,567.89", 100_000L to "RM1,000.00", -1200L to "-RM12.00"))
            assertEquals(text, Money.format(sen))
        assertEquals(-9014L, Money.parseBalance("-RM90.14"))
        assertEquals(0L, Money.parseBalance("RM0.00"))
        assertNull(Money.parseBalance("-RM10,000,000.01"))
    }

    @Test fun otp() {
        for (text in listOf("Your OTP is 123456", "TAC: 789012. Do not share.", "Your verification code is 5555", "Kod pengesahan anda ialah 1234",
            "Kata laluan sekali: 9999", "TAC123456 for your transfer", "Your mTAC is 123456", "Never share OTPs")) assertTrue(text, NotificationFilter.isOtp(text))
        for (text in listOf("Payment of RM12.50 to Grab", "RM12.00 paid at TACO BELL TEST using your Main Account.", "Not you? Contact us.", ""))
            assertFalse(text, NotificationFilter.isOtp(text))
        assertEquals(Outcome.Ignore, decide("RM50.00 to TEST. Code 123456", title = "Your OTP"))
    }

    @Test fun rytFormats() {
        val p = { text: String -> NotificationParser.parse(Provider.RYT, text) }
        val end = "on 01/01/2026, 12:00 PM (GMT+8) using your Main Account."
        assertEquals(parsed(TransactionType.EXPENSE, 125050, "SITI BINTI TEST", method), p("You've sent RM1,250.50 to SITI BINTI TEST $end"))
        assertEquals(parsed(TransactionType.EXPENSE, 1500, "Kedai Kopi Test", null), p("You\u2019ve paid RM 15.00 to Kedai Kopi Test $end"))
        assertEquals(parsed(TransactionType.EXPENSE, 647, "STATION UJIAN", PaymentMethod.CARD), p("RM6.47 paid at STATION UJIAN using your Main Account."))
        assertEquals(parsed(TransactionType.INCOME, 10000, "AHMAD BIN TESTING", method), p("You've received RM100.00 from AHMAD BIN TESTING on 01/01/2026, 2:00 PM (GMT+8)."))
        assertEquals(parsed(TransactionType.EXPENSE, 1200, "Kedai Test", null), p("Nice! Payment successful! You've paid RM12.00 to Kedai Test $end"))
        for (text in listOf("Check your account to see your new balance!", "Cash in! Your daily interest is here!", "RM50.00 is on hold with KEDAI TEST from your Main Account."))
            assertEquals(ParseResult.Skip, p(text))
        assertEquals(ParseResult.Unrecognised, p("Some completely unknown notification."))
    }

    @Test fun otherBankFormats() {
        assertEquals(parsed(TransactionType.INCOME, 100, "AHMAD BIN TESTING", method), NotificationParser.parse(Provider.GXBANK, "You've received RM1.00 from AHMAD BIN TESTING."))
        assertEquals(parsed(TransactionType.EXPENSE, 300, "TEST USER", method), NotificationParser.parse(Provider.GXBANK, "Your transaction RM3.00 to TEST USER is successful."))
        val received = "TEST USER has transferred RM 1.00 to you. Tap here to check the transaction details."
        for (text in listOf("You've received money! $received", "You've received money!\n$received", "Any title\n$received"))
            assertEquals(parsed(TransactionType.INCOME, 100, "TEST USER", method), NotificationParser.parse(Provider.TNG, text))
        assertEquals(parsed(TransactionType.EXPENSE, 100, "TEST USER", method), NotificationParser.parse(Provider.TNG, "You have successfully transferred RM 1.00 to TEST USER."))
        assertEquals(ParseResult.Unrecognised, NotificationParser.parse(Provider.MAYBANK, "RM1.00 to TEST"))
    }

    @Test fun providerNames() {
        for ((name, provider) in mapOf("Ryt Bank" to Provider.RYT, "Touch 'n Go eWallet" to Provider.TNG, "TNG eWallet" to Provider.TNG, "MAE" to Provider.MAYBANK,
            "MAE by Maybank2u" to Provider.MAYBANK, "GXBank" to Provider.GXBANK, "GX Bank" to Provider.GXBANK, "Maestro" to null, "Rytmic" to null))
            assertEquals(name, provider, Provider.fromAppName(name))
    }

    @Test fun decidesWhatToDo() {
        val logged = decide("RM11.80 paid at 99 SPEEDMART-2027 using your Main Account.", title = "RM99.00 cashback!") as Outcome.Log
        assertEquals(Outcome.Log(TransactionType.EXPENSE, 1180, "99 Speedmart", PaymentMethod.CARD, "Groceries"), logged)
        assertEquals("Other", (decide("RM5.00 paid at ACME TEST using your Main Account.") as Outcome.Log).categoryId)
        assertTrue(decide("Paid RM9.90 at Merchant Test", app = "TNG eWallet", account = tng) is Outcome.Review)
        assertEquals("no amount, not a payment", Outcome.Ignore, decide("New rewards are here!"))
        assertEquals("parser follows the app, not the account's type", TransactionType.EXPENSE,
            (decide("RM5.00 paid at ACME TEST using your Main Account.", account = ryt.copy(provider = Provider.OTHER)) as Outcome.Log).type)
    }

    @Test fun transfers() {
        val sent = leg(TransactionType.EXPENSE, "ryt", "TEST USER")
        val received = "TEST USER has transferred RM 1.00 to you."
        val pair = decide(received, app = "TNG eWallet", account = tng, at = now + 60_000, rows = listOf(sent)) as Outcome.Pair
        assertEquals(listOf("ryt", "tng", TransactionType.TRANSFER, now), pair.transfer.run { listOf(accountId, destinationId, type, occurredAt) })
        assertEquals(-100L to 100L, Ledger.balanceSen(ryt, listOf(pair.transfer)) to Ledger.balanceSen(tng, listOf(pair.transfer)))
        assertEquals(0L to 0L, Ledger.totals(listOf(pair.transfer), YearMonth.from(Ledger.day(now))))
        // Income first, then the sending side.
        val reverse = decide("You've sent RM1.00 to ME on 01/01/2026", at = now + 5, rows = listOf(leg(TransactionType.INCOME, "tng", "ME"))) as Outcome.Pair
        assertEquals(listOf("ryt", "tng", now + 5), reverse.transfer.run { listOf(accountId, destinationId, occurredAt) })
        // Same name decides between two candidates; otherwise it's the user's call.
        val stranger = leg(TransactionType.EXPENSE, "x", "OTHER USER")
        assertEquals(sent, (decide(received, app = "TNG eWallet", account = tng, rows = listOf(sent, stranger)) as Outcome.Pair).existing)
        assertTrue(decide(received, app = "TNG eWallet", account = tng, rows = listOf(stranger, leg(TransactionType.EXPENSE, "y", "SECOND"))) is Outcome.Review)
        assertTrue(decide(received, app = "TNG eWallet", account = tng, at = now + AlertPipeline.transferWindowMs + 1, rows = listOf(sent)) is Outcome.Log)
    }

    @Test fun categoriesLearnFromTheUser() {
        val t = leg(TransactionType.EXPENSE, "ryt", "7E").copy(categoryId = "Groceries")
        assertEquals("Food", AlertPipeline.suggestCategory("7-ELEVEN MALAYSIA SDN BHD", listOf(t.copy(autoCategory = true)), categories))
        assertEquals("Groceries", AlertPipeline.suggestCategory("7-ELEVEN MALAYSIA SDN BHD", listOf(t), categories))
    }

    @Test fun categoryRules() {
        for ((shop, category) in mapOf("OPENAI *CHATGPT SUBSCR" to "Subscriptions", "McDonald's TEST" to "Food", "MR. DIY TEST" to "Shopping", "APPLE.COM/BILL" to "Subscriptions",
            "UBER EATS TEST" to "Food", "UBER TEST" to "Transport", "BP HEALTHCARE TEST" to "Health", "GRAB*FOOD TEST" to "Food", "Big Apple Donuts Test" to "Food", "AIRBNB TEST" to "Travel",
            "TNB TEST" to "Bills", "GSC TEST MALL" to "Entertainment", "Shellfish House-TEST" to null, "ACME TRADING SDN BHD-TEST" to null))
            assertEquals(shop, category, CategoryRules.categoryName(shop))
    }

    @Test fun shortNames() {
        for ((long, short) in mapOf("7-ELEVEN MALAYSIA SDN BHD" to "7E", "KOPI KENANGAN SDN BHD" to "Kopi Kenangan", "BAKER'S COTTAGE - TEST" to "Baker's Cottage",
            "Mcdonalds-Test Outlet" to "McDonald's", "McDonald\u2019s TEST" to "McDonald's", "AEON CREDIT TEST" to "AEON Credit", "ACME TRADING (M) SDN. BHD." to "ACME TRADING",
            "Acme Resources Sdn. Bh" to "Acme Resources", "ACME MALAYSIA BERHAD" to "ACME", "ACME SDN BHD-TEST" to "ACME", "APPLE ORCHARD CAFE" to "APPLE ORCHARD CAFE",
            "Grabbers Test" to "Grabbers Test", "SDN BHD" to "SDN BHD", "" to "")) {
            assertEquals(short, CategoryRules.shortName(long))
            assertEquals(short, CategoryRules.shortName(short))
        }
    }
}
