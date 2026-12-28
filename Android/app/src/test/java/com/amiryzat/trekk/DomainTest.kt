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

    private fun parsed(type: TransactionType, sen: Long, who: String?, m: PaymentMethod?) = ParseResult.Parsed(type, sen, who, m)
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

    /** Real wording from the Android apps, with made-up names and numbers. */
    @Test fun maybankAndTngOnAndroid() {
        val mae = { text: String -> NotificationParser.parse(Provider.MAYBANK, text) }
        assertEquals(parsed(TransactionType.INCOME, 100, null, method), mae("You\u2019ve just received RM 1.00 in your account ending ***0000. REF: 20260101TESTMYKL010ORM00000000"))
        assertEquals(parsed(TransactionType.EXPENSE, 125050, "AHMADAMIRULTESTINGBINUJIAN", PaymentMethod.QR), mae("Successful payment of RM 1,250.50 to AHMADAMIRULTESTINGBINUJIAN. REF: QR00000000."))
        assertEquals(parsed(TransactionType.EXPENSE, 100, "KEDAI UJIAN SDN. BHD", PaymentMethod.QR), mae("Maybank2u: Scan & Pay\nSuccessful payment of RM 1.00 to KEDAI UJIAN SDN. BHD. REF: QR00000000."))
        val fpx = "Successful payment of RM1,013.50 to KEDAI UJIAN on 28 Dec 2026 10:02:55. Did not perform this transaction? Please call 03-00000000. FPX ID: 0000000000000000"
        for (text in listOf(fpx, "Maybank2u: FPX Payments\n$fpx")) assertEquals(parsed(TransactionType.EXPENSE, 101350, "KEDAI UJIAN", PaymentMethod.WEB_PAYMENT), mae(text))
        for (text in listOf("The more you transact, the more you can earn.", "Successful payment of RM 1.00 to KEDAI UJIAN.", "RM 1.00 payment failed. REF: QR00000000",
            "Un" + fpx.replaceFirstChar(Char::lowercase), "Unsuccessful payment of RM 1.00 to KEDAI UJIAN. REF: QR00000000.")) assertEquals(text, ParseResult.Unrecognised, mae(text))
        assertEquals(parsed(TransactionType.INCOME, 100, null, PaymentMethod.QR), NotificationParser.parse(Provider.TNG, "RM1.00 received for AHMAD AMIRUL TESTING BIN UJIAN."))
    }

    /** Scan & Pay to the user's own e-wallet is a transfer. The same payment to a shop is spending, whatever else comes in. */
    @Test fun qrToMyselfIsATransfer() {
        val mae = Account("mae", "Maybank", Provider.MAYBANK, 0, 0)
        val past = leg(TransactionType.TRANSFER, "ryt", "AHMAD AMIRUL TESTING B", now - 86_400_000).copy(destinationId = "mae")
        fun row(o: Outcome, account: String, at: Long) = (o as Outcome.Log).let { Transaction("$account$at", it.type, it.amountSen, at, account, merchant = it.merchant, source = Source.NOTIFICATION, method = it.method, createdAt = at, updatedAt = at) }
        fun pay(who: String, rows: List<Transaction>, at: Long = now) = decide("Successful payment of RM 1.00 to $who. REF: QR00000000.", "Maybank2u: Scan & Pay", "MAE", mae, at, rows)
        fun paid(rows: List<Transaction>, at: Long = now + 16_000) = decide("RM1.00 received for AHMAD AMIRUL TESTING BIN UJIAN.", "Ka-ching! You just got paid", "TNG eWallet", tng, at, rows)
        val me = "AHMADAMIRULTESTINGBINUJIAN"
        for (rows in listOf(listOf(past), listOf(past.copy(merchant = me)))) {
            val out = row(pay(me, rows), "mae", now)
            val pair = (paid(rows + out) as Outcome.Pair).transfer
            assertEquals(listOf(TransactionType.TRANSFER, "mae", "tng", me, method), listOf(pair.type, pair.accountId, pair.destinationId, pair.merchant, pair.method))
            val into = row(paid(rows, now), "tng", now)
            val other = (pay(me, rows + into, now + 1000) as Outcome.Pair).transfer
            assertEquals("the money can arrive first", listOf("mae", "tng"), listOf(other.accountId, other.destinationId))
        }
        for (shop in listOf("KEDAI UJIAN", "AHMAD", "AHMADAMIRUL", "AHMAD ZAKI TESTING BIN UJIAN")) assertTrue(shop, paid(listOf(past, row(pay(shop, listOf(past)), "mae", now))) is Outcome.Log)
        // And back: both alerts are bank transfers.
        val back = row(decide("You have successfully transferred RM 1.00 to AHMAD AMIRUL TESTING B.", "DuitNow Transfer is successful!", "TNG eWallet", tng), "tng", now)
        val home = decide("You\u2019ve just received RM 1.00 in your account ending ***0000. REF: 20260101TNGDMYNB010ORM00000000", "Maybank2u: Funds Received", "MAE", mae, now + 5000, listOf(back)) as Outcome.Pair
        assertEquals("tng" to "mae", home.transfer.accountId to home.transfer.destinationId)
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
            "MAE by Maybank2u" to Provider.MAYBANK, "GXBank" to Provider.GXBANK, "GX Bank" to Provider.GXBANK, "Bank Islam" to Provider.BANK_ISLAM, "BIMB Mobile" to Provider.BANK_ISLAM, "AEON Bank" to Provider.AEON, "Maestro" to null, "Rytmic" to null))
            assertEquals(name, provider, Provider.fromAppName(name))
    }

    @Test fun decidesWhatToDo() {
        val logged = decide("RM11.80 paid at 99 SPEEDMART-2027 using your Main Account.", title = "RM99.00 cashback!") as Outcome.Log
        assertEquals(Outcome.Log(TransactionType.EXPENSE, 1180, "99 SPEEDMART-2027", PaymentMethod.CARD, CategoryPick("Groceries")), logged)
        assertEquals("Other", (decide("RM5.00 paid at ACME TEST using your Main Account.") as Outcome.Log).pick?.categoryId)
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
        assertEquals(MonthTotals(0, 0), Ledger.totals(listOf(pair.transfer), YearMonth.from(Ledger.day(now))))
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
        assertEquals("Food", AlertPipeline.suggestCategory("7-ELEVEN MALAYSIA SDN BHD", listOf(t.copy(autoCategory = true)), categories)?.categoryId)
        assertEquals("Groceries", AlertPipeline.suggestCategory("7-ELEVEN MALAYSIA SDN BHD", listOf(t), categories)?.categoryId)
    }

    @Test fun aWordInTheNameSaysWhatIsSold() {
        // Made-up shops.
        for ((shop, category) in mapOf("MAWAR HAIR STUDIO" to "Personal Care", "TEST BARBERSHOP" to "Personal Care", "KEDAI GUNTING RAMBUT UJIAN" to "Personal Care", "Ujian Nail Spa" to "Personal Care",
            "UJIAN CAR SPA" to "Transport", "AYAM GUNTING UJIAN" to "Food", "TEST PET GROOMING" to "Family", "UJIAN PET CLINIC" to "Family", "KLINIK GIGI UJIAN" to "Health",
            "DOBI UJIAN" to "Home", "MASJID UJIAN" to "Gifts & Donations", "LEMBAGA HASIL DALAM NEGERI" to "Finance", "TADIKA UJIAN" to "Education", "UJIAN STUDIO" to null))
            assertEquals(shop, category, CategoryRules.categoryName(shop))
        val all = listOf(Category("i", "Income"), Category("p", "Personal Care"))
        assertEquals("p", AlertPipeline.suggestCategory("MAWAR HAIR STUDIO", emptyList(), all)?.categoryId)
        assertEquals("i", AlertPipeline.suggestCategory("MAWAR HAIR STUDIO", emptyList(), all, TransactionType.INCOME)?.categoryId)
    }

    @Test fun rulesAndFilesFindTheirPlace() {
        val life = Category("11111111-2222-4333-8444-555555555555", CategoryRules.life, extra = CategoryExtra(CategoryRules.lifeDetails))
        val all = listOf(life)
        assertEquals("Health care, doctor", all.pick("Health")?.detail); assertEquals(CategoryPick(life), all.pick("Entertainment"))
        assertEquals("Wellness, beauty", all.pick("Personal Care", "Haircut")?.detail); assertEquals("Books, audio", all.pick("Education", "Books")?.detail)
        assertEquals("Never seen", all.pick("Travel", "Never seen")?.detail); assertNull(all.pick("Shopping"))
        val less = life.copy(extra = life.extra.keep(life.subcategories(listOf(SubcategoryLine(null, "Own one")))))
        assertEquals(CategoryPick(less), listOf(less).pick("Health"))
        assertTrue(CategoryRules.lifeDetails.containsAll(CategoryRules.grouped.values.filterNotNull() + CategoryRules.merged.getValue("life entertainment").map { it.first }))
    }

    @Test fun categoryOrderAndLooks() {
        val all = listOf("Other", "Zoo", "Income", "Transport", "Apples", "Food").map { Category(it, it) }
        assertEquals(listOf("Food", "Transport", "Apples", "Zoo", "Income", "Other"), CategoryRules.ordered(all).map { it.name })
        assertEquals(listOf("Income", "Food", "Transport", "Apples", "Zoo", "Other"), CategoryRules.ordered(all, income = true).map { it.name })
        assertEquals(listOf(0x60A5FA, 0xA78BFA, 0xE8742E), listOf(Category("t", "Transport"), Category("t", "Transport", colorHex = 0xA78BFA), Category("z", "Zoo")).map { it.color })
        val icons = CategoryRules.starters.keys.map(CategoryRules::suggestedSymbol)
        assertEquals(icons.size, icons.toSet().size)
        assertFalse("tag" in icons)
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

    // MARK: Two phones

    private fun logged(id: String, phone: String, sen: Long = 500, who: String? = "Synthetic Shop", at: Long = now, type: TransactionType = TransactionType.EXPENSE,
        account: String = "ryt", m: PaymentMethod? = PaymentMethod.QR, status: Status = Status.CONFIRMED, source: Source = Source.NOTIFICATION, raw: String? = null, reason: String? = null) =
        Transaction(id, type, sen, at, account, merchant = who, source = source, status = status, method = m, rawText = raw, reviewReason = reason,
            createdAt = at, updatedAt = at, loggedBy = phone)

    @Test fun crossPhone() {
        val empty = CrossPhone.Result(emptyList(), emptyList(), emptyList())
        val a = logged("a", "A")
        val b = logged("b", "B", at = now + 30_000, who = "SYNTHETIC SHOP")
        // Both phones reach the same answer whichever row arrives.
        assertEquals(listOf("b"), CrossPhone.resolve(listOf(b), listOf(a)).discard)
        assertEquals(listOf("b"), CrossPhone.resolve(listOf(a), listOf(b)).discard)
        // Same phone, too far apart, another amount, typed by hand: all real.
        for (other in listOf(b.copy(loggedBy = "A"), b.copy(occurredAt = now + 6 * 60_000), b.copy(amountSen = 501), b.copy(source = Source.MANUAL), b.copy(loggedBy = null)))
            assertEquals(empty, CrossPhone.resolve(listOf(other), listOf(a)))
        // Another shop is unclear; Apple Pay and the bank just spell it differently.
        assertEquals(listOf("b"), CrossPhone.resolve(listOf(b.copy(merchant = "Other")), listOf(a)).review)
        assertEquals(listOf("b"), CrossPhone.resolve(listOf(b.copy(merchant = "Other")), listOf(a.copy(source = Source.WALLET))).discard)
        // B's first copy is already dropped, so its second one is a second payment.
        val dropped = b.copy(status = Status.DISCARDED, reviewReason = CrossPhone.duplicateReason)
        assertEquals(empty, CrossPhone.resolve(listOf(b.copy(id = "b2", occurredAt = now + 60_000)), listOf(a, dropped)))
        // One unreadable alert on both phones.
        val text = logged("r1", "A", status = Status.NEEDS_REVIEW, raw = "synthetic")
        assertEquals(listOf("r2"), CrossPhone.resolve(listOf(text.copy(id = "r2", loggedBy = "B", createdAt = now + 1)), listOf(text)).discard)
        // Each phone saw one side of a transfer, or one saw both.
        val out = logged("o", "A", m = method)
        val into = logged("i", "B", type = TransactionType.INCOME, account = "tng", m = method, at = now + 1000)
        val pair = CrossPhone.resolve(listOf(into), listOf(out)).pairs.single()
        assertEquals(listOf("o", "i", "o", "i"), listOf(pair.keep, pair.remove, pair.outgoing.id, pair.incoming.id))
        // A QR payment to the user by name counts too; the past transfer that tells the name is on either phone.
        val past = out.copy(id = "past", type = TransactionType.TRANSFER, destinationId = "tng", merchant = "AHMAD AMIRUL TESTING B", occurredAt = 0)
        val qr = logged("q", "A", who = "AHMADAMIRULTESTINGBINUJIAN")
        assertEquals("q", CrossPhone.resolve(listOf(into), listOf(past, qr)).pairs.single().keep)
        assertEquals(empty, CrossPhone.resolve(listOf(into), listOf(past, qr.copy(merchant = "Synthetic Shop"))))
        val transfer = out.copy(id = "t", type = TransactionType.TRANSFER, destinationId = "tng")
        assertEquals(listOf("i"), CrossPhone.resolve(listOf(into), listOf(transfer)).discard)
        assertEquals(listOf("i"), CrossPhone.resolve(listOf(transfer), listOf(into)).discard)
    }

    @Test fun balanceSetOnIPhone() {
        val account = ryt.copy(startingSen = 1000, baselineAt = now)
        val t = { id: String, type: TransactionType, at: Long -> Transaction(id, type, 100, 0, "ryt", createdAt = at, updatedAt = at) }
        val rows = listOf(t("old", TransactionType.EXPENSE, now - 1), t("record", TransactionType.BALANCE_INCREASE, now), t("new", TransactionType.EXPENSE, now),
            t("later", TransactionType.BALANCE_INCREASE, now + 1))
        assertEquals(1000L, Ledger.balanceSen(account, rows))
        assertEquals(1000L, Ledger.balanceSen(account.copy(baselineAt = null), rows))
        assertEquals(900L, Ledger.balanceSen(account, rows.dropLast(1)))
    }

    @Test fun cloudNames() {
        assertEquals("needsReview", Status.NEEDS_REVIEW.wire)
        assertEquals("gxbank", Provider.GXBANK.wire)
        assertEquals(Provider.CREDIT_CARD, fromWire<Provider>("creditCard"))
        assertNull(fromWire<Provider>("future"))
        // Exactly the iPhone's raw values.
        assertEquals("expense income transfer refund balanceIncrease balanceDecrease", TransactionType.entries.joinToString(" ") { it.wire })
        assertEquals(setOf("maybank", "gxbank", "ryt", "tng", "bankIslam", "aeon", "cash", "creditCard", "paylater", "other"), Provider.entries.map { it.wire }.toSet())
        assertEquals("manual notification wallet receipt screenshot csv", Source.entries.joinToString(" ") { it.wire })
        assertEquals("card qr bankTransfer debitCard mobilePayment webPayment voucher", PaymentMethod.entries.joinToString(" ") { it.wire })
    }
}
