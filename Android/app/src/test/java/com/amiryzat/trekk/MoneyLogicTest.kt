package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.YearMonth

/** Ported from TrekkTests, plus answers worked out by the Swift code itself ("golden"). Everything is synthetic. */
class MoneyLogicTest {
    private fun day(y: Int, m: Int, d: Int) = LocalDate.of(y, m, d)
    private fun tx(id: String, type: TransactionType, sen: Long, on: LocalDate, account: String = "a", category: String? = null, merchant: String? = null) =
        Transaction(id, type, sen, on.startMs, account, categoryId = category, merchant = merchant, createdAt = on.startMs, updatedAt = on.startMs)

    @Test fun goldenValuesFromSwift() {
        val at = day(2026, 10, 4).startMs + ((13 * 60 + 14) * 60 + 15) * 1000L
        assertEquals("85f807319f32d3d82e5fea858c16cc723022bc973a39886f893dbbd961d33852",
            WalletCsv.key(" Tést/Account ", at, 1234, TransactionType.EXPENSE, "Synthetic; note\nwith \"quotes\" / é ☕️ \u0001\t\\", null))
        for ((input, sen) in mapOf(listOf(100_000L, 12L, 1800L) to 9168L, listOf(123_457L, 36L, 725L) to 3826L, listOf(50_000L, 3L, 10L) to 16669L,
            listOf(999_999_999L, 60L, 2999L) to 32_347_254L, listOf(1L, 5L, 1800L) to 0L)) assertEquals(sen, PayLaterMath.reducingMonthlySen(input[0], input[1].toInt(), input[2].toInt()))
        for ((mode, expected) in mapOf(ChargeMode.NONE to Charges(0, 0), ChargeMode.PER_MONTH to Charges(14_259, 1_141), ChargeMode.PER_YEAR to Charges(1_188, 95), ChargeMode.REDUCING to Charges(681, 54)))
            assertEquals(expected, PayLaterMath.charges(123_457, 7, mode, 165, 800))
        assertEquals("a817ea0f-5c62-843c-95eb-e62dbd36035d", stableId("trekk"))
        for ((name, person) in mapOf("AHMAD BIN TEST" to true, "TAN AH KOW" to true, "SITI" to false, "Kedai Tan" to false, "SITI NUR" to true, "MUTHU A/L RAJA" to true))
            assertEquals(name, person, CategoryRules.looksLikePersonName(name))
        for ((name, symbol) in mapOf("Food & Drinks" to "fork.knife", "Kids" to "tag", "Internet" to "wifi", "Bil Elektrik" to "doc.text", "Rent" to "house", "Health and Beauty" to "heart"))
            assertEquals(name, symbol, CategoryRules.suggestedSymbol(name))
    }

    @Test fun numberFieldsKeepOnlyNumbers() {
        for ((input, expected) in listOf("12.345" to "12.34", "12.3" to "12.3", "12.34" to "12.34", "12" to "12", "1,250.999" to "1,250.99", "-12.345" to "-12.34", "12." to "12.",
            "abc" to "", "12a" to "12", "1a2.b3" to "12.3", "RM 12.50" to "12.50", "lunch" to "", "1.2.3" to "1.2", "5-" to "5", "-" to "-", "-a5" to "-5",
            "1e3" to "13", "\u06612" to "2", "5 😀" to "5", "12.5 ringgit" to "12.5", ".5" to ".5")) assertEquals(input, expected, Money.limitDecimals(input))
        assertEquals("50", Money.wholeNumber("5a0%"))
        assertEquals("15", Money.wholeNumber("-1.5"))
        assertEquals("", Money.wholeNumber("half"))
    }

    @Test fun trendAndTotals() {
        val today = day(2026, 12, 23) // a Wednesday
        val rows = listOf(tx("1", TransactionType.EXPENSE, 1_000, day(2026, 12, 21)), tx("2", TransactionType.REFUND, 400, day(2026, 12, 21)),
            tx("3", TransactionType.EXPENSE, 700, day(2026, 12, 20)), tx("4", TransactionType.INCOME, 9_000, day(2026, 12, 22)), tx("5", TransactionType.EXPENSE, 50, day(2026, 2, 1)))
        assertEquals(listOf(600L, 0L, 0L), Ledger.spendingTrend(rows, TrendRange.WEEK, today).map { it.amountSen })
        assertEquals(23, Ledger.spendingTrend(rows, TrendRange.MONTH, today).size)
        assertEquals(listOf(0L, 50L), Ledger.spendingTrend(rows, TrendRange.YEAR, today).take(2).map { it.amountSen })
        assertEquals(MonthTotals(1_300, 9_000), Ledger.totals(rows, YearMonth.of(2026, 12)))
    }

    @Test fun categoriesFoldIntoOther() {
        val names = listOf("A", "B", "C", "D", "E", "F", "Other")
        val rows = names.mapIndexed { i, name -> tx(name, TransactionType.EXPENSE, 700L - i * 100, day(2026, 12, 1), category = name) }
        val (slices, net) = Ledger.categorySpending(rows, names.map { Category(it, it) })
        assertEquals(listOf("A" to 700L, "B" to 600L, "C" to 500L, "D" to 400L, "Other" to 600L), slices.map { it.name to it.amountSen })
        assertEquals(2_800L, net)
        assertEquals(5, Ledger.categorySpending(rows.take(5), names.map { Category(it, it) }).first.size)
    }

    @Test fun balanceCountsFromWhenItWasSet() {
        val account = Account("a", "A", Provider.CASH, 5_000, 0, baselineAt = 100)
        fun at(id: String, type: TransactionType, created: Long) = Transaction(id, type, 1_000, 0, "a", createdAt = created, updatedAt = created)
        assertEquals(4_000L, Ledger.balanceSen(account, listOf(at("old", TransactionType.EXPENSE, 99), at("record", TransactionType.BALANCE_INCREASE, 100), at("new", TransactionType.EXPENSE, 100))))
    }

    @Test fun filterMatchesNamesAndDates() {
        val rows = listOf(tx("1", TransactionType.EXPENSE, 1_250, day(2026, 12, 1), merchant = "Kedai Test"), tx("2", TransactionType.EXPENSE, 99, day(2026, 12, 5), category = "f"))
        fun find(q: String, dates: Pair<LocalDate, LocalDate>? = null) = Ledger.filter(rows, q, dates, emptyList(), listOf(Category("f", "Food"))).map { it.id }
        assertEquals(listOf("1"), find("kedai")); assertEquals(listOf("2"), find("FOOD")); assertEquals(listOf("1"), find("12.50"))
        assertEquals(listOf("2"), find("", day(2026, 12, 2) to day(2026, 12, 5)))
    }

    @Test fun payLaterMaths() {
        assertEquals(listOf(1_816L, 1_816L, 1_816L, 1_816L, 1_816L, 1_820L), PayLaterMath.split(10_900, 6))
        assertEquals(Charges(450, 36), PayLaterMath.estimatedCharges(10_000, 3, 150, 800, false))
        assertEquals(listOf(day(2027, 1, 31), day(2027, 2, 28), day(2027, 3, 31)), PayLaterMath.monthlyDates(day(2027, 1, 31), 3))
        assertEquals(day(2027, 1, 10), PayLaterMath.firstDueDate(day(2026, 12, 5), 1, 10))
        assertEquals(day(2027, 1, 1), PayLaterMath.firstDueDate(day(2026, 12, 5), 21, 1))
        assertEquals(day(2027, 2, 1), PayLaterMath.firstDueDate(day(2026, 12, 21), 21, 1))
        val schedule = PayLaterMath.schedule(3_000, 3, day(2027, 1, 10))
        val refund = Adjustment(kind = AdjustmentKind.REFUND, at = day(2027, 1, 20).startMs, principalDeltaSen = -1_001, feeDeltaSen = 0)
        assertEquals(listOf(1_000L, 500L, 499L), PayLaterMath.apply(listOf(refund), schedule).map { it.amountSen })
        val cancel = Adjustment(kind = AdjustmentKind.CANCELLATION, at = day(2027, 3, 20).startMs, principalDeltaSen = -3_000, feeDeltaSen = 0)
        assertTrue(PayLaterMath.apply(listOf(cancel), schedule).all { it.amountSen == 0L })
        // Nothing changed: the leftover sen stay on the last instalment.
        val six = PayLaterMath.schedule(968, 6, day(2026, 9, 1))
        assertEquals(listOf(161L, 161L, 161L, 161L, 161L, 163L), PayLaterMath.rebuild(six, 968, 6, day(2026, 9, 1), day(2027, 1, 1))?.map { it.amountSen })
        assertEquals(listOf(1_000L, 1_500L, 1_500L), PayLaterMath.rebuild(schedule, 4_000, 3, day(2027, 1, 10), day(2027, 2, 1))?.map { it.amountSen })
        assertNull(PayLaterMath.rebuild(schedule, 4_000, 3, day(2027, 1, 10), day(2027, 6, 1)))
        assertEquals(listOf<Long?>(900, 1_000, 1_000, null), listOf(PayLaterMath.possibleLateCharge(PayLaterProvider.SPAYLATER, 900), PayLaterMath.possibleLateCharge(PayLaterProvider.SPAYLATER, 2_000),
            PayLaterMath.possibleLateCharge(PayLaterProvider.TIKTOK, 50), PayLaterMath.possibleLateCharge(PayLaterProvider.CUSTOM, 2_000)))
    }

    @Test fun paymentsClearTheOldestInstalmentFirst() {
        fun plan(id: String, total: Long, count: Int) = Purchase(id, "p", id, purchasedAt = 0, schedule = PayLaterMath.schedule(total, count, day(2027, 1, 10)), createdAt = 0, updatedAt = 0)
        val plans = listOf(plan("A", 2_000, 2), plan("B", 900, 1))
        val first = PayLaterPayment("1", "p", day(2027, 1, 12).startMs, 1_500)
        val ledger = PayLaterLedger(plans, listOf(first))
        assertEquals(1_400L, ledger.outstandingSen)
        assertEquals(1_900L, ledger.bills[0].totalSen)
        assertEquals(BillStatus.OVERDUE, ledger.bills[0].status(day(2027, 1, 13)))
        assertEquals(BillStatus.UPCOMING, ledger.bills[1].status(day(2027, 1, 13)))
        val late = PayLaterLedger(plans, listOf(first, PayLaterPayment("2", "p", day(2027, 1, 13).startMs, 2_000)))
        assertEquals(BillStatus.PAID_LATE, late.bills[0].status(day(2027, 1, 14)))
        assertEquals(600L, late.creditSen["p"])
        assertEquals(0L, late.outstandingSen)
    }

    @Test fun cashForecast() {
        val forecast = CashForecast(day(2027, 1, 1), 50_000, listOf(CashEvent(day(2027, 1, 10), -60_000, "Bill"), CashEvent(day(2027, 1, 25), 300_000, "Pay")), 0, 10_000, 31)
        assertEquals(290_000L, forecast.endBalanceSen); assertEquals(day(2027, 1, 10), forecast.shortfalls[0]); assertEquals(-10_000L, forecast.lowest.balanceSen)
        assertEquals(-100_001L, CashForecast(day(2027, 2, 1), 0, emptyList(), 100_001, 0, 28).endBalanceSen)
    }

    @Test fun billsMonth() {
        val s = Subscription("s", "Synthetic", 1_000, scheduled = day(2027, 1, 31), showsInBills = true, accountId = "a")
        val bills = { m: Int, all: List<Transaction> -> BillsMonth(YearMonth.of(2027, m), listOf(s), all) }
        assertEquals(day(2027, 2, 28), bills(2, emptyList()).bills.single().date)
        assertEquals(day(2027, 3, 31), bills(3, emptyList()).bills.single().date)
        val paid = tx("p", TransactionType.EXPENSE, 900, day(2027, 1, 30)).copy(subscription = SubscriptionLink("s", day(2027, 1, 31), null))
        assertEquals(900L to 0L, bills(1, listOf(paid)).let { it.paidSen to it.remainingSen })
        assertEquals(4_333L, Subscription.monthlyTotal(listOf(s.copy(cycle = BillingCycle.WEEKLY))))
    }

    private fun file(amount: String = "-12.34", type: String = "Expenses", date: String = "2026-10-04 13:14:15", currency: String = "MYR", method: String = "DEBIT_CARD") =
        "\uFEFFaccount;category;currency;amount;type;payment_type;note;date;transfer;payee;labels;custom_category\r\n" +
            listOf("Test account", "Test custom", currency, amount, type, method, "Synthetic; note\nwith \"quotes\"", date, "false", "Test payee", "test,label", "true")
                .joinToString(";") { "\"" + it.replace("\"", "\"\"") + "\"" } + "\r\n"

    @Test fun csvRoundTrip() {
        val row = WalletCsv.parse(file()).single()
        assertEquals(listOf(1_234L, TransactionType.EXPENSE, PaymentMethod.DEBIT_CARD, "Synthetic; note\nwith \"quotes\""), listOf(row.amountSen, row.type, row.method, row.fields["note"]))
        for (bad in listOf(file("12.34"), file("-12.345"), file("0"), file(date = "2026-02-30 12:00:00"), file(currency = "USD"), file(type = "Unknown"), file() + "\"unclosed", file() + "wrong;columns", ""))
            assertThrows(Problem::class.java) { WalletCsv.parse(bad) }
        val t = Transaction("t", row.type, row.amountSen, row.at, "a", categoryId = "c", merchant = row.fields["payee"], note = row.fields["note"], method = row.method,
            createdAt = 0, updatedAt = 0, csvMetadata = "kept")
        val again = WalletCsv.parse(WalletCsv.export(listOf(t), listOf(Account("a", "Test account", Provider.OTHER, 0, 0)), listOf(Category("c", "Test custom"))) { row.fields }).single()
        assertEquals(row.key, again.key)
        assertEquals(listOf("test,label", "true", "DEBIT_CARD"), listOf(again.fields["labels"], again.fields["custom_category"], again.fields["payment_type"]))
    }

    @Test fun receipts() {
        assertEquals(Receipt("SYNTHETIC CAFE", 1_250, day(2026, 11, 30)), ReceiptParser.read("SYNTHETIC CAFE\n30/11/2026\nSubtotal 10.00\nTOTAL RM 12.50"))
        assertEquals(Receipt("SYNTHETIC SHOP", null, null), ReceiptParser.read("SYNTHETIC SHOP\nTOTAL 10.00\nTOTAL 12.00"))
        assertNull(ReceiptParser.read("Verification code 123456"))
    }

    @Test fun readoutStaysClearOfTheCurve() {
        val curve = TrendGeometry.curve(listOf(Pt(0f, 100f), Pt(50f, 20f), Pt(100f, 100f), Pt(300f, 100f)))
        val at = TrendGeometry.readout(108f, 40f, 300f, 160f, Pt(50f, 20f), curve, 12f, 8f, 4f)
        assertTrue(at.x >= 0 && at.x + 108 <= 300 && curve.none { it.x in at.x..at.x + 108 && it.y in at.y..at.y + 40 })
    }

    /** The line follows the finger along the curve, and its text keeps its place beside it until the curve or the edge is in the way. */
    @Test fun readoutFollowsTheFinger() {
        val points = listOf(Pt(16f, 90f), Pt(66f, 120f), Pt(116f, 20f), Pt(166f, 70f), Pt(216f, 150f))
        val curve = TrendGeometry.curve(points)
        points.forEach { assertEquals(it.y, TrendGeometry.height(curve, it.x), 0.01f) }
        assertEquals(150f, TrendGeometry.height(curve, 400f), 0.01f)
        var place: Pt? = null
        var before = TrendGeometry.height(curve, 16f)
        var moves = 0
        for (x in 16..216) {
            val y = TrendGeometry.height(curve, x.toFloat())
            assertTrue("a jump at $x", kotlin.math.abs(y - before) < 6)
            before = y
            val next = TrendGeometry.follow(place, 90f, 36f, 330f, 170f, Pt(x.toFloat(), y), curve, 12f, 8f, 4f)
            assertTrue(x + next.x >= 0 && x + next.x + 90 <= 330 && next.y >= 0 && next.y + 36 <= 170)
            if (place != null && kotlin.math.hypot(next.x - place.x, next.y - place.y) > 12) moves++ // more than a step of the search
            place = next
        }
        // A flat month with one peak: the text stays close to the line up to the peak, also at the edges.
        val flat = listOf(Pt(8f, 160f), Pt(230f, 160f), Pt(240f, 8f), Pt(260f, 160f)).let { TrendGeometry.curve(it) }
        for (way in listOf(8..215, 215 downTo 8)) {
            var at: Pt? = null
            for (x in way) {
                val scrub = Pt(x.toFloat(), 160f)
                at = TrendGeometry.follow(at, 90f, 36f, 330f, 170f, scrub, flat, 12f, 8f, 4f)
                assertTrue("at $x: $at", (at.x in 12f..44f || at.x in -134f..-102f) && x + at.x >= 0 && x + at.x + 90 <= 330)
            }
        }
        assertTrue("jumped $moves times", moves in 1..3)
    }

    /** A new range: the line starts as it was, ends as it will be, and stays inside the chart in between, also from a week with a single empty day. */
    @Test fun trendMovesPointByPoint() {
        val day = listOf(Pt(34f, 160f))
        val month = TrendGeometry.curve(listOf(Pt(22f, 14f), Pt(33f, 160f), Pt(60f, 80f), Pt(200f, 160f), Pt(320f, 150f)))
        val year = TrendGeometry.curve(listOf(Pt(30f, 160f), Pt(270f, 160f), Pt(300f, 14f), Pt(330f, 30f)))
        val spent = listOf(Pt(34f, 14f)) // a single day with spending
        for ((from, to) in listOf(day to month, month to day, spent to year, year to spent, month to year, year to month, day to day)) {
            assertEquals(to, TrendGeometry.between(from, to, 1f, 160f, 160f))
            TrendGeometry.between(from, to, 0f, 160f, 160f).let { if (from.size > 1) assertEquals(from.first(), it.first()); assertEquals(from.last(), it.last()) }
            for (at in 0..100) {
                val line = TrendGeometry.between(from, to, at / 100f, 160f, 160f)
                assertTrue("outside at $at", line.all { it.y in 13.9f..160.1f && it.x in 21.9f..330.1f })
                assertTrue("backwards at $at", line.zipWithNext().all { (a, b) -> b.x >= a.x - 0.01f })
            }
        }
        // The left end is there while the right end has hardly begun.
        val half = TrendGeometry.between(TrendGeometry.curve(listOf(Pt(0f, 100f), Pt(100f, 100f))), TrendGeometry.curve(listOf(Pt(0f, 0f), Pt(100f, 0f))), 0.45f, 160f, 160f)
        assertTrue(half.first().y < 5 && half.last().y > 75)
    }

    /** The loan form: the lender's figures beat Trekk's estimate, and an edit that changes nothing keeps the total, the dates and what is already due. */
    @Test fun loanFormPlan() {
        val day = LocalDate.of(2026, 12, 23)
        val form = LoanDraft(provider = PayLaterProvider.TIKTOK, purchased = day, firstDue = LocalDate.of(2027, 1, 10), amount = "900").usual()
        val estimate = form.plan(null, day)
        assertNull(estimate.problem)
        assertEquals(AmountMethod.ESTIMATE to 94_374L, estimate.method to estimate.totalSen) // 900 + 3 x 1.5% + 8% tax on the fee
        val monthly = form.copy(monthly = "310", first = "320").plan(null, day)
        assertEquals(AmountMethod.EXACT_SCHEDULE to listOf(32_000L, 31_000L, 31_000L), monthly.method to monthly.schedule.map { it.amountSen })
        val total = form.copy(monthly = "310", total = "950").plan(null, day)
        assertEquals(AmountMethod.CONFIRMED_TOTAL to 95_000L, total.method to total.totalSen)
        val rows = form.copy(total = "950").withEachMonth(true, null).let { it.copy(rows = it.rows.map { row -> row.first to "305.50" }) }.plan(null, day)
        assertEquals(91_650L, rows.totalSen)
        for (bad in listOf(form.copy(amount = ""), form.copy(rate = ""), form.copy(total = "abc"))) assertNotNull(bad.plan(null, day).problem)
        for ((typed, plan) in listOf(form to estimate, form.copy(monthly = "310", first = "320") to monthly, form.copy(total = "950") to form.copy(total = "950").plan(null, day))) {
            val saved = Purchase(accountId = "a", purchasedAt = day.atStartOfDay(Ledger.zone).toInstant().toEpochMilli(), originalPriceSen = 90_000, tenure = 3, method = plan.method, ruleId = form.rule?.id,
                monthlyRateBasisPoints = typed.rateBasisPoints, taxBasisPoints = 800, chargeMode = typed.mode, schedule = plan.schedule, createdAt = 0, updatedAt = 0)
            val again = LoanDraft.editing(saved, PayLaterProvider.TIKTOK).plan(saved, LocalDate.of(2027, 1, 20)) // first one already due
            // The months still to come are split evenly again, as on iPhone, which can move a leftover sen between them.
            assertEquals(plan.totalSen to plan.schedule.map { it.due }, again.totalSen to again.schedule.map { it.due })
            assertEquals(plan.schedule.first(), again.schedule.first())
            assertEquals(plan.method, again.method)
        }
    }

    /** What each provider asks by itself, and when it takes the money. Figures from the sources in [PayLaterRule]. The iPhone has the same cases. */
    @Test fun providerDefaults() {
        val day = LocalDate.of(2026, 12, 23)
        fun total(provider: PayLaterProvider, tenure: Int) = ChargeChoice.usual(provider, tenure).charges(100_000, tenure, provider.rule?.taxBasisPoints ?: 0, provider).totalSen
        assertEquals(listOf(0L, 0L, 9_000L), listOf(1, 3, 6).map { total(PayLaterProvider.SPAYLATER, it) })
        assertEquals(4_860L, total(PayLaterProvider.TIKTOK, 3))
        assertEquals(listOf(0L, 9_000L), listOf(3, 6).map { total(PayLaterProvider.ATOME, it) })
        assertEquals(listOf(0L, 6_000L), listOf(1, 4).map { total(PayLaterProvider.GRAB, it) })
        assertEquals(1_500L, total(PayLaterProvider.LAZADA, 1))
        assertEquals(8_500L, total(PayLaterProvider.BOOST, 3)) // RM1,085 in all, as its own example
        assertEquals(500L, ChargeChoice(ChargeMode.PER_MONTH, 0).charges(9_999, 3, 0, PayLaterProvider.BOOST).totalSen)
        assertEquals(0L, total(PayLaterProvider.CUSTOM, 12))
        fun first(provider: PayLaterProvider, tenure: Int) = PayLaterMath.firstDue(provider, day, tenure, null)
        assertEquals(LocalDate.of(2026, 12, 24), first(PayLaterProvider.ATOME, 3))
        assertEquals(listOf(day, LocalDate.of(2027, 1, 23)), listOf(first(PayLaterProvider.GRAB, 4), first(PayLaterProvider.GRAB, 1)))
        assertEquals(LocalDate.of(2027, 1, 10), first(PayLaterProvider.TIKTOK, 12))
        assertEquals(listOf(day, day.plusDays(30), day.plusDays(60)), PayLaterMath.schedule(300, 3, day, 30).map { it.due })
        assertEquals(30, PayLaterMath.daysApart(PayLaterMath.schedule(300, 3, day, 30), PayLaterProvider.ATOME))
        assertNull(PayLaterMath.daysApart(PayLaterMath.schedule(300, 3, day), PayLaterProvider.ATOME)) // a monthly plan from before stays monthly
        assertEquals(listOf(1_000L, 2_300L, 3_000L, null), listOf(PayLaterProvider.GRAB, PayLaterProvider.ATOME, PayLaterProvider.LAZADA, PayLaterProvider.BOOST).map { PayLaterMath.possibleLateCharge(it, 5_000) })
        for (provider in PayLaterProvider.entries) assertTrue(provider.offered(3) in provider.tenures)
    }

    /** The form opens as it was saved: 0% stays 0%, an own rate stays, and another length or provider changes only what nobody chose. */
    @Test fun chargesStayAsSaved() {
        val day = LocalDate.of(2026, 12, 23)
        fun form(provider: PayLaterProvider, tenure: Int) = LoanDraft(provider = provider, tenure = tenure, purchased = day, firstDue = LocalDate.of(2027, 1, 10), amount = "1200").usual()
        fun saved(form: LoanDraft): Purchase {
            val plan = form.plan(null, day)
            return Purchase(accountId = "a", purchasedAt = 0, originalPriceSen = 120_000, tenure = form.tenure, method = plan.method, chargeMode = form.mode, monthlyRateBasisPoints = form.rateBasisPoints.takeIf { form.mode != ChargeMode.NONE },
                taxBasisPoints = 800, schedule = plan.schedule, createdAt = 0, updatedAt = 0)
        }
        for (typed in listOf("", "100")) {
            val free = form(PayLaterProvider.TIKTOK, 12).withMode(ChargeMode.NONE).copy(monthly = typed)
            val again = LoanDraft.editing(saved(free), PayLaterProvider.TIKTOK)
            assertEquals(ChargeMode.NONE to true, again.mode to again.ownCharges)
            assertEquals(120_000L, again.plan(saved(free), day).totalSen)
            assertEquals(ChargeMode.NONE, again.withTenure(6).mode)
        }
        val own = LoanDraft.editing(saved(form(PayLaterProvider.TIKTOK, 12).withRate("1.2").copy(monthly = "120")), PayLaterProvider.TIKTOK)
        assertEquals("1.20" to true, own.rate to own.ownCharges)
        val shopee = form(PayLaterProvider.SPAYLATER, 3)
        assertEquals(listOf(ChargeMode.NONE, ChargeMode.PER_MONTH, ChargeMode.NONE), listOf(shopee, shopee.withTenure(6), shopee.withTenure(6).withTenure(1)).map { it.mode })
        assertEquals(4 to ChargeMode.PER_MONTH, shopee.withProvider(PayLaterProvider.GRAB, null).let { it.tenure to it.mode })
        val plan = saved(form(PayLaterProvider.TIKTOK, 12).withMode(ChargeMode.NONE))
        val back = LoanDraft.editing(plan, PayLaterProvider.TIKTOK).withProvider(PayLaterProvider.LAZADA, plan)
        assertEquals(12 to ChargeMode.PER_MONTH, back.tenure to back.mode)
        assertEquals(ChargeMode.NONE, back.withProvider(PayLaterProvider.TIKTOK, plan).mode)
    }
}
