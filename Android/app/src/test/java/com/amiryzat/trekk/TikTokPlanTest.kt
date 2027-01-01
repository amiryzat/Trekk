package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** Made-up plans in the layout of TikTok's own pages, as text recognition returns it. The iPhone has the same cases. */
class TikTokPlanTest {
    private fun day(year: Int, month: Int, day: Int) = LocalDate.of(year, month, day)
    private val months = listOf("Dec", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov")

    /** RM1,234.00 over 12 months, from Dec 1. */
    private fun rows(range: IntRange, sen: Map<Int, String> = emptyMap(), due: Map<Int, String> = emptyMap()) =
        range.joinToString("\n") { "$it/12 installment RM${sen[it] ?: if (it == 12) "102.87" else "102.83"}\nDue date ${due[it] ?: "${months[it - 1]} 1"}" }
    private fun top(rows: String, total: String = "1,234.00", time: String = "Oct 30, 2026, 5:06 AM", name: String = "[Promo] Sample Phone 17 ›") =
        "1:05 58\nInstallment details\nTotal amount\nRM$total\nInstallment time $time\nOrder details $name\n$rows"
    /** RM45.50 over 9 months, from Nov 1. */
    private val nine = listOf("Nov", "Dec", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul").mapIndexed { i, month -> "${i + 1}/9 installment RM${if (i == 8) "5.10" else "5.05"}\nDue date $month 1" }.joinToString("\n")
    private val order = "1:05 58\nOrder details\nTikTok PayLater\nRM45.50\nProduct name Sample Centella\nAmpoule Foam 125ml\nInstallment tenor 9\nTransaction time Oct 3, 2026, 12:38 AM\nOrder number 000000000000000000"
    private val cutName = "Sample Centella Foam Centell... >"
    private val statement = "1:05 58\nJanuary statement\nAmount due Unbilled\nRM107.88 Hide details\nDue date Feb 1, 2027\nTotal statement RM107.88\nPrincipal RM107.00\nInstallment fee RM0.88\nAll transactions\nStatement period: Dec 21, 2026 - Jan 20, 2027\n[3/12][Promo] Sample Phone 17 RM102.83 >\nOct 30"

    private fun plan(vararg pages: String) = TikTokParser.read(pages.toList()).let { assertNull(it.problem); it.plans.single() }
    private fun problem(vararg pages: String) = TikTokParser.read(pages.toList()).problem
    private fun totals(vararg pages: String) = TikTokParser.read(pages.toList()).plans.map { it.totalSen }

    @Test fun topOfThePageIsEnough() {
        val plan = plan(top(rows(1..7)))
        assertEquals("Sample Phone 17" to false, plan.name to plan.nameIsCut)
        assertEquals(day(2026, 10, 30), plan.purchased)
        assertEquals(12 to 123_400L, plan.tenure to plan.totalSen)
        assertTrue(plan.isRegular); assertFalse(plan.amountsAreUnproven)
        assertEquals(List(11) { 10_283L } + 10_287L, plan.schedule.map { it.amountSen })
        assertEquals(listOf(day(2026, 12, 1), day(2027, 1, 1), day(2027, 11, 1)), listOf(0, 1, 11).map { plan.schedule[it].due }) // the year rolls over
    }

    /** Labels may be read with a slip. Figures may not. */
    @Test fun misreadLabels() {
        val a = top(rows(1..7))
        assertEquals(plan(a), plan(a.replace("Total amount", "Total amnount").replace("Installment time", "Instaliment tine").replace("2/12 installment", "2/12 instalIment").replace("Due date Dec", "Due dale Dec")))
        assertEquals(plan(order), plan(order.replace("PayLater", "PayLaler").replace("tenor", "tenar").replace("Product", "Produot")))
        assertEquals(TikTokProblem.AMOUNTS, problem(a.replace("1,234.00", "1,Z34.00")))
    }

    /** A listing's title is cut down, and the model may only leave words out. */
    @Test fun shortNames() {
        val full = "SKIN1004 Madagascar Centella Ampoule Foam 125ml"
        assertEquals("SKIN1004 Madagascar Centella Ampoule Foam", ProductName.short(full))
        assertEquals("Sample Serum", ProductName.short("[Promo] Sample Serum 30 ml x2"))
        assertEquals("Samsung Galaxy A55 5G", ProductName.short("Samsung Galaxy A55 5G 8GB 256GB"))
        assertEquals("SKIN1004 Centella Foam", ProductName.accepted("SKIN1004 Centella Foam", full))
        assertEquals(null, ProductName.accepted("SKIN1004 Face Cleanser", full))
        assertEquals(null, ProductName.accepted("Foam Centella", full))
        assertEquals("Sample Chewy Cookie", ProductName.short("SAMPLE CHEWY cookie"))
        assertEquals("Sample Rose EDP SPF T-Shirt", ProductName.short("sample ROSE edp SPF T-SHIRT for iphone"))
    }

    @Test fun scrolledPageJoinsInAnyOrder() {
        val a = top(rows(1..7))
        val b = "Installment details\n" + rows(3..12)
        val alone = plan(a)
        assertEquals(alone, plan(a, b))
        assertEquals(alone, plan(b, a))
        assertEquals(alone, plan(b, a, a, "A photo of a cat"))
        assertEquals(TikTokProblem.NO_TOP, problem(b))
        // A row cut off at the bottom has no due date, or no amount.
        assertEquals(alone, plan(top(rows(1..6) + "\n7/12 installment RM102.83")))
        assertEquals(alone, plan(top(rows(1..6) + "\n7/12 installment")))
    }

    @Test fun orderDetails() {
        assertEquals(TikTokPlan("Sample Centella Ampoule Foam 125ml", purchased = day(2026, 10, 3), tenure = 9, totalSen = 4_550), plan(order))
        assertEquals(plan(order), plan(order.replace("RM45", "RIM45")))
        val a = top(nine, "45.50", "Oct 3, 2026, 12:38 AM", cutName)
        assertEquals("Sample Centella Foam Centell" to true, plan(a).let { it.name to it.nameIsCut })
        for (both in listOf(plan(a, order), plan(order, a))) {
            assertEquals("Sample Centella Ampoule Foam 125ml" to false, both.name to both.nameIsCut)
            assertEquals(List(8) { 505L } + 510L, both.schedule.map { it.amountSen })
            assertEquals(day(2026, 11, 1) to day(2027, 7, 1), both.schedule.first().due to both.schedule.last().due)
        }
    }

    @Test fun allRowsWithoutATotal() {
        val plan = plan("Installment time Oct 3, 2026, 12:38 AM\nOrder details $cutName\n$nine")
        assertEquals(4_550L to 9, plan.totalSen to plan.tenure)
        assertTrue(plan.isRegular); assertFalse(plan.amountsAreUnproven)
        assertEquals(TikTokProblem.AMOUNTS, problem("Installment time Oct 30, 2026, 5:06 AM\n" + rows(1..7)))
    }

    @Test fun twoPlans() {
        val phone = top(rows(1..7))
        val other = top(nine, "45.50", "Oct 3, 2026, 12:38 AM", cutName)
        assertEquals(listOf(4_550L, 123_400L), totals(phone, other))
        assertEquals(listOf(4_550L, 123_400L), totals(other, rows(3..12), phone))
        // Two of the same: nothing says whose the scrolled page is.
        val twin = top(rows(1..7), time = "Oct 30, 2026, 9:15 PM", name = "Sample Tablet ›")
        assertEquals(TikTokProblem.TWO_PLANS, problem(phone, twin, rows(8..12)))
        // The sums do here.
        val cheaper = top((1..3).joinToString("\n") { "$it/12 installment RM50.00\nDue date ${months[it - 1]} 1" }, "600.00", "Oct 30, 2026, 9:15 PM")
        assertEquals(listOf(60_000L, 123_400L), totals(phone, cheaper, rows(8..12)).sorted())
    }

    @Test fun statementsCodesAndOtherImages() {
        assertEquals(TikTokProblem.STATEMENT, problem(statement))
        assertEquals(TikTokProblem.STATEMENT, problem("[3/12][Promo] Sample Phone 17 RM102.83 >\nOct 30"))
        assertEquals(123_400L, plan(statement, top(rows(1..7))).totalSen)
        for (nothing in listOf("SYNTHETIC CAFE\nTea 3.50\nTotal 3.50", "")) assertEquals(TikTokProblem.NOTHING, problem(nothing))
        assertEquals(TikTokProblem.NOTHING, problem())
        assertEquals(TikTokProblem.CODE, problem("Your verification code is 000000"))
        assertEquals(TikTokProblem.CODE, problem(top(rows(1..7)), "Your OTP is 000000"))
    }

    @Test fun wrongAmounts() {
        for (pages in listOf(
            arrayOf(top(rows(1..7, mapOf(4 to "102.88")))),
            arrayOf(top(rows(1..7), "1,284.00")),
            arrayOf(top(rows(1..12, mapOf(12 to "102.83")))),
            arrayOf(top(rows(1..7)), rows(5..12, mapOf(6 to "107.83"))), // the same row, read twice
            arrayOf(top(rows(1..7)), "Installment time Oct 30, 2026, 5:06 AM\n" + rows(1..12, mapOf(2 to "202.83"))),
            arrayOf(top(rows(1..6) + "\n7/9 installment RM102.83")),
        )) assertEquals(pages.joinToString("\n--\n"), TikTokProblem.AMOUNTS, problem(*pages))
    }

    @Test fun unevenAmountsAndDates() {
        val uneven = rows(1..12, mapOf(1 to "110.00", 12 to "95.70"))
        val plan = plan(top(uneven))
        assertFalse(plan.isRegular); assertFalse(plan.amountsAreUnproven)
        assertEquals(listOf(11_000L) + List(10) { 10_283L } + 9_570L, plan.schedule.map { it.amountSen })
        assertTrue(plan("Installment time Oct 30, 2026, 5:06 AM\n$uneven").amountsAreUnproven)
        val moved = plan(top(rows(1..12, due = mapOf(2 to "Jan 4"))))
        assertFalse(moved.isRegular)
        assertEquals(day(2027, 1, 4) to day(2027, 2, 1), moved.schedule[1].due to moved.schedule[2].due)
        assertEquals(TikTokProblem.DATES, problem(top(rows(1..7, due = mapOf(2 to "Jan 4")))))
        assertEquals(TikTokProblem.DATES, problem(top(rows(1..12, due = mapOf(5 to "Jan 1"))))) // backwards
    }

    @Test fun longNamesFitTheForm() {
        val plan = plan(top(rows(1..7), name = "Sample ".repeat(12) + "›"))
        assertTrue(plan.name!!.length <= 60 && plan.name!!.endsWith("Sample") && plan.nameIsCut)
    }

    // The form

    private val empty = LoanDraft(purchased = day(2027, 1, 1), firstDue = day(2027, 2, 1), category = CategoryPick("shopping"), rate = "1.50", monthly = "50", payer = "payer", tracks = false, payment = BillPayment.REMINDER, logo = "logo")
    private fun filled(plan: TikTokPlan, today: LocalDate) = empty.filled(plan, null, today) { bought, _ -> bought.plusDays(10) }

    @Test fun fillsTheWholeForm() {
        val today = day(2027, 1, 1)
        val (draft, check) = filled(plan(top(rows(1..7))), today)
        assertEquals(empty.copy(provider = PayLaterProvider.TIKTOK, item = "Sample Phone 17", tenure = 12, purchased = day(2026, 10, 30), firstDue = day(2026, 12, 1), amount = "1234.00", total = "1234.00",
            monthly = "", mode = ChargeMode.NONE, rate = "", ownCharges = true, paidBefore = "1"), draft) // the one due today isn't paid yet
        assertEquals(listOf("instalments already paid"), check)
        assertEquals("", filled(plan(top(rows(1..7))), day(2026, 11, 30)).first.paidBefore)
        val plan = draft.plan(null, today)
        assertEquals(AmountMethod.CONFIRMED_TOTAL to 0L, plan.method to plan.charges.totalSen)
        assertEquals(plan(top(rows(1..7))).schedule, plan.schedule)
        // The real price as the amount: the rest of the total is the fee.
        assertEquals(13_400L, draft.copy(amount = "1100").plan(null, today).charges.totalSen)
        // Changed by hand afterwards.
        assertEquals(List(12) { 11_000L }, draft.withMonthly("110").plan(null, today).schedule.map { it.amountSen })
        assertEquals("1234.00", draft.withMonthly("").total)
        assertEquals(ChargeMode.NONE, draft.withTenure(6).mode)
        assertEquals(ChargeMode.PER_MONTH, draft.withProvider(PayLaterProvider.LAZADA, null).mode)
    }

    @Test fun fillsWhatItCouldRead() {
        val (draft, check) = filled(plan(order), day(2026, 12, 20))
        assertEquals(listOf(day(2026, 10, 13), "3", "45.50", 9), listOf(draft.firstDue, draft.paidBefore, draft.amount, draft.tenure))
        assertEquals(listOf("first payment date", "instalments already paid"), check)
        val plan = plan(top(rows(1..12, mapOf(1 to "110.00", 12 to "95.70")), name = cutName))
        val (uneven, more) = filled(plan, day(2027, 1, 2))
        assertTrue(uneven.eachMonth)
        assertEquals(plan.schedule, uneven.plan(null, day(2027, 1, 2)).schedule)
        assertEquals(listOf("name", "instalments already paid"), more)
    }

    @Test fun productWords() {
        for (name in listOf("Sample Centella Ampoule Foam 125ml", "Sample Sunscreen SPF50", "Sample EDP 100ml")) assertEquals("Personal Care", CategoryRules.categoryName(name))
        assertNull(CategoryRules.categoryName("Sample Phone 17"))
    }
}
