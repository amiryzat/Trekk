package com.amiryzat.trekk.domain

import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import java.time.LocalDate
import java.time.YearMonth
import java.util.UUID

// Port of PayLater.swift; change both. Buy now, pay later debt in whole sen.
// Adding a plan spends nothing. Each instalment payment is an expense from the paying account when it is paid.

enum class PayLaterProvider(val title: String, /** Its app's icon, a drawable. Null for a lender Trekk doesn't know. */ val imageName: String?) {
    SPAYLATER("SPayLater", "logo_shopee"), TIKTOK("TikTok PayLater", "logo_tiktok"), ATOME("Atome", "logo_atome"), GRAB("Grab PayLater", "logo_grab"),
    LAZADA("Lazada PayLater", "logo_lazada"), BOOST("Boost PayFlex", "logo_boost"), CUSTOM("Other lender", null);

    val rule get() = PayLaterRule.latest(this)
    /** Plans offered, or common lengths for any other lender. */
    val tenures get() = rule?.tenures ?: listOf(1, 3, 6, 9, 12, 18, 24, 36)
    /** The length closest to [tenure] that it offers. */
    fun offered(tenure: Int) = if (this == CUSTOM) tenure else tenures.minBy { kotlin.math.abs(it - tenure) }
    /** It only pays for what is bought in its own shop, so nobody has to say where. */
    val isOwnShop get() = this == SPAYLATER || this == TIKTOK || this == LAZADA
    /** Days from one instalment to the next. Null is the same day of every month. */
    val daysApart get() = if (this == ATOME) 30 else null
    /** What Trekk knows about the provider's charges. */
    val summary get() = when (this) {
        SPAYLATER -> "1 and 3 months free · 1.5% a month for longer plans"
        TIKTOK -> "1.5% processing fee per month of tenure + 8% SST on the fee"
        ATOME -> "3 payments free · 1.5% a month for longer plans"
        GRAB -> "Pay next month free · 1.5% for each instalment on 4, 8 or 12"
        LAZADA -> "1.5% a month, also on 1 month"
        BOOST -> "2.5% a month, plus RM5 below RM100 or RM10 from RM100"
        CUSTOM -> "The charges are the ones you entered."
    }
    /** What a missed payment costs. */
    val lateCharge get() = when (this) {
        SPAYLATER -> "Miss a payment and SPayLater charges RM10, or the bill principal if that's lower. The account is frozen until it's paid."
        TIKTOK -> "Miss a payment and TikTok PayLater charges RM10 for each missed bill or instalment."
        ATOME -> "Miss a payment and Atome charges up to RM23 for it."
        GRAB -> "Miss a payment and Grab charges RM10 for each overdue bill, at most RM30 for an instalment plan."
        LAZADA -> "Miss a payment and Lazada PayLater charges RM30."
        BOOST -> "Miss a payment and Boost charges 1% a year on what is overdue."
        CUSTOM -> null
    }
    /** Published billing cycles as bill day to due day. Empty means the user chooses. */
    val publishedCycles get() = if (this == TIKTOK) listOf(1 to 10, 21 to 1) else emptyList()
}

/**
 * A provider's published default charges as read on [sourceDate], not a promise for any purchase. Checkout figures
 * always override it, and plans copy the numbers they used. Never add a rate without a source.
 */
data class PayLaterRule(val id: String, val provider: PayLaterProvider, /** Per month of tenure. 150 is 1.5%. */ val monthlyRateBasisPoints: Int,
    val taxBasisPoints: Int, val freeTenures: Set<Int>, val tenures: List<Int>, val sourceUrl: String, val sourceDate: String, val notes: List<String>) {
    /** A fixed fee on top of the rate, by the amount. */
    fun flatFeeSen(financedSen: Long) = if (provider != PayLaterProvider.BOOST) 0L else if (financedSen < 10_000) 500L else 1_000L

    companion object {
        val spaylater2026 = PayLaterRule("spaylater-2026-12-28", PayLaterProvider.SPAYLATER, 150, 0, setOf(1, 3), listOf(1, 3, 6, 12, 18, 24, 36, 48),
            "https://shopeepay.com.my/en/spaylater", "shopeepay.com.my, read 28 Dec 2026", listOf(
                "3 months is free on Shopee only, not for ShopeeFood, insurance, prepaid, bills or tickets.",
                "The profit rate is on the original purchase amount. The effective rate is the same cost shown another way."))
        val tiktok2026 = PayLaterRule("tiktok-2026-11-11", PayLaterProvider.TIKTOK, 150, 800, emptySet(), listOf(1, 3, 6, 9, 12),
            "https://seller-my.tiktok.com/university/essay?knowledge_id=1243424507447056&lang=en", "seller-my.tiktok.com, page updated 11 Nov 2026", listOf(
                "No down payment. Some offers are free: choose 0% then.",
                "Bills on the 1st (due the 10th) or the 21st (due the 1st).",
                "Paying early does not waive the processing fee."))
        val atome2026 = PayLaterRule("atome-2026-12-28", PayLaterProvider.ATOME, 150, 0, setOf(3), listOf(3, 6, 9, 12, 18, 24),
            "https://help.atome.my/hc/en-gb/articles/8269403505049-What-are-the-Flexible-Payment-Options-available",
            "help.atome.my, and stashaway.my for the rate, read 28 Dec 2026", listOf("The first payment is taken one day after the purchase, the others 30 days apart."))
        val grab2026 = PayLaterRule("grab-2026-12-28", PayLaterProvider.GRAB, 150, 0, setOf(1), listOf(1, 4, 8, 12),
            "https://www.grab.com/my/finance/pay-later/", "grab.com, and ringgitplus.com for the rate, read 28 Dec 2026",
            listOf("The first instalment is taken at once. 4 instalments are free at some shops: choose 0% then."))
        val lazada2026 = PayLaterRule("lazada-2026-12-28", PayLaterProvider.LAZADA, 150, 0, emptySet(), listOf(1, 3, 6, 9, 12),
            "https://ringgitplus.com/en/blog/online-shopping/lazada-imposes-1-5-service-fee-on-lazpaylater-one-month-bnpl-payment-plan.html",
            "ringgitplus.com, read 28 Dec 2026. Lazada's own page couldn't be read.", emptyList())
        val boost2026 = PayLaterRule("boost-2026-12-28", PayLaterProvider.BOOST, 250, 0, emptySet(), listOf(3, 6, 9, 12, 18, 24),
            "https://myboost.co/feature/boost-payflex", "myboost.co, and stashaway.my for the fees, read 28 Dec 2026",
            listOf("Nothing is paid upfront. The first instalment is due a month later."))
        val all = listOf(spaylater2026, tiktok2026, atome2026, grab2026, lazada2026, boost2026)
        fun latest(provider: PayLaterProvider) = all.find { it.provider == provider }
    }
}

/** Where a plan's charges come from: a mode, and the rate for it. */
data class ChargeChoice(val mode: ChargeMode, val rateBasisPoints: Int? = null) {
    /** Fee and tax on an amount. A provider's fixed fee comes with its monthly rate. */
    fun charges(financedSen: Long, tenure: Int, taxBasisPoints: Int, provider: PayLaterProvider): Charges {
        val charges = PayLaterMath.charges(financedSen, tenure, mode, rateBasisPoints ?: 0, taxBasisPoints)
        return if (mode == ChargeMode.PER_MONTH && financedSen > 0) charges.copy(feeSen = charges.feeSen + (provider.rule?.flatFeeSen(financedSen) ?: 0)) else charges
    }

    companion object {
        /** What the provider usually asks for a plan of this length. */
        fun usual(provider: PayLaterProvider, tenure: Int) = provider.rule?.let { ChargeChoice(if (tenure in it.freeTenures) ChargeMode.NONE else ChargeMode.PER_MONTH, it.monthlyRateBasisPoints) } ?: ChargeChoice(ChargeMode.NONE)
        /** What was chosen for a saved plan, whichever way its amounts were entered. Before 0.17.0 the rate was only kept with an estimate. */
        fun saved(plan: Purchase, provider: PayLaterProvider) = ChargeChoice(plan.chargeMode, plan.monthlyRateBasisPoints ?: provider.rule?.monthlyRateBasisPoints)
    }
}

enum class AmountMethod(val title: String) { EXACT_SCHEDULE("Exact instalments"), CONFIRMED_TOTAL("Confirmed total"), ESTIMATE("Estimate") }

enum class ChargeMode(val title: String) {
    NONE("0%"), PER_MONTH("%/mo"), PER_YEAR("%/yr"),
    /** Yearly rate on the reducing balance, with equal monthly payments. */
    REDUCING("Reducing")
}

data class Instalment(val number: Int, val due: LocalDate, val amountSen: Long)

enum class AdjustmentKind(val title: String) { REFUND("Refund"), CANCELLATION("Cancellation"), FEE_CORRECTION("Fee correction") }

/** A change after purchase. Negative reduces what is owed, positive adds to it. */
data class Adjustment(val id: String = UUID.randomUUID().toString(), val kind: AdjustmentKind, val at: Long, val principalDeltaSen: Long,
    val feeDeltaSen: Long, val note: String? = null, val transactionId: String? = null) {
    val totalDeltaSen get() = principalDeltaSen + feeDeltaSen
}

/** PayLater settings of the [Account] with the same id. */
data class PayLaterAccount(override val id: String, val provider: PayLaterProvider, val creditLimitSen: Long? = null, val availableLimitSen: Long? = null,
    /** When the user last typed the limits. They are never live figures. */ val limitsUpdatedAt: Long? = null,
    val billingDay: Int, val dueDay: Int, val remindersOn: Boolean = true, val reminderDaysBefore: Int = 3,
    /** A postpaid line whose bill changes each month; each statement is one purchase. */ val isRunningBalance: Boolean = false,
    /** Base64 image, as synced. */ val logo: String? = null) : Record

data class Purchase(
    override val id: String = UUID.randomUUID().toString(),
    val accountId: String,
    val item: String = "",
    val merchant: String? = null,
    val purchasedAt: Long,
    val originalPriceSen: Long = 0,
    val discountSen: Long = 0,
    val downPaymentSen: Long = 0,
    val downPaymentAccountId: String? = null,
    val tenure: Int = 1,
    /** As entered or estimated, for information: the schedule decides what is owed. */
    val feesSen: Long = 0,
    val taxSen: Long = 0,
    val method: AmountMethod = AmountMethod.CONFIRMED_TOTAL,
    val ruleId: String? = null,
    val monthlyRateBasisPoints: Int? = null,
    val taxBasisPoints: Int? = null,
    /** The agreed schedule. Adjustments go on top and are never written into it. */
    val schedule: List<Instalment> = emptyList(),
    val adjustments: List<Adjustment> = emptyList(),
    val categoryId: String? = null,
    val expenseTransactionId: String? = null,
    val downPaymentTransactionId: String? = null,
    /** A confirmed late charge rather than a purchase. */
    val isCharge: Boolean = false,
    val chargeMode: ChargeMode = ChargeMode.PER_MONTH,
    val paidFromAccountId: String? = null,
    /** Instalments paid before tracking started: paid, with no transactions. */
    val paidBeforeCount: Int = 0,
    val tracksInBills: Boolean = false,
    val paymentMode: BillPayment = BillPayment.ON_CHECK,
    /** Ticked with "Reminder only": paid outside Trekk, no transaction. */
    val reminderPaidNumbers: List<Int> = emptyList(),
    /** Automatic payments are recorded for instalments due up to this day. */
    val autoProcessedThrough: LocalDate? = null,
    val logo: String? = null,
    val createdAt: Long,
    val updatedAt: Long,
    override val detail: String? = null,
    override val subcategoryId: String? = null,
    /** Identical orders in this one plan. Null is one. Read [count]. */
    val quantity: Int? = null,
) : Record, Subcategorised {
    /** The category with its subcategory, for the plan and every payment made for it. */
    val pick get() = CategoryPick.of(categoryId, this)
    fun with(pick: CategoryPick) = copy(categoryId = pick.categoryId, detail = pick.detail, subcategoryId = pick.subcategoryId)
    /** Without charges there is nothing to guess. */
    val isEstimate get() = method == AmountMethod.ESTIMATE && chargeMode != ChargeMode.NONE
    val financedSen get() = originalPriceSen - discountSen - downPaymentSen
    val agreedTotalSen get() = schedule.sumOf { it.amountSen }
    val totalRepaymentSen get() = agreedTotalSen + adjustments.sumOf { it.totalDeltaSen }
    /** Everything beyond the price after discount: fees, profit and tax, after corrections. */
    val extraCostSen get() = if (isCharge) totalRepaymentSen else agreedTotalSen - financedSen + adjustments.sumOf { it.feeDeltaSen }
    val effectiveInstalments get() = PayLaterMath.apply(adjustments, schedule)
}

data class Charges(val feeSen: Long, val taxSen: Long) { val totalSen get() = feeSen + taxSen }

object PayLaterMath {
    private val none = Charges(0, 0)

    /** Fee and tax for an estimate, each rounded half up to the sen. */
    fun estimatedCharges(financedSen: Long, tenure: Int, monthlyRateBasisPoints: Int, taxBasisPoints: Int, free: Boolean): Charges =
        if (free) none else charges(financedSen, tenure, ChargeMode.PER_MONTH, monthlyRateBasisPoints, taxBasisPoints)

    fun charges(financedSen: Long, tenure: Int, mode: ChargeMode, rateBasisPoints: Int, taxBasisPoints: Int): Charges {
        if (financedSen <= 0 || tenure <= 0 || rateBasisPoints <= 0) return none
        val fee = when (mode) {
            ChargeMode.NONE -> return none
            ChargeMode.PER_MONTH -> (financedSen * rateBasisPoints * tenure + 5_000) / 10_000
            ChargeMode.PER_YEAR -> (financedSen * rateBasisPoints * tenure + 60_000) / 120_000
            ChargeMode.REDUCING -> reducingMonthlySen(financedSen, tenure, rateBasisPoints) * tenure - financedSen
        }
        return Charges(fee, (fee * taxBasisPoints + 5_000) / 10_000)
    }

    /** Equal monthly payment on a reducing balance: P·r / (1 − (1 + r)^−n) with r a twelfth of the yearly rate, half up. */
    fun reducingMonthlySen(financedSen: Long, tenure: Int, yearlyBasisPoints: Int): Long {
        val precise = MathContext(38, RoundingMode.HALF_UP)
        val rate = BigDecimal(yearlyBasisPoints).divide(BigDecimal(120_000), precise)
        val growth = (BigDecimal.ONE + rate).pow(tenure, precise)
        if (growth <= BigDecimal.ONE) return (financedSen + tenure - 1) / tenure
        return (BigDecimal(financedSen) * rate * growth).divide(growth - BigDecimal.ONE, precise).setScale(0, RoundingMode.HALF_UP).toLong()
    }

    /** From the lender's figures: the first payment, then the monthly payment. */
    fun schedule(first: Long, monthly: Long, count: Int, firstDue: LocalDate, every: Int? = null) =
        dueDates(firstDue, count, every).mapIndexed { i, date -> Instalment(i + 1, date, if (i == 0) first else monthly) }

    fun schedule(total: Long, count: Int, firstDue: LocalDate, every: Int? = null) =
        dueDates(firstDue, count, every).zip(split(total, count)).mapIndexed { i, (date, sen) -> Instalment(i + 1, date, sen) }

    /** Equal parts that sum exactly to [total]; the last carries the leftover sen. */
    fun split(total: Long, count: Int): List<Long> {
        if (count <= 0) return emptyList()
        val base = total / count
        return List(count) { if (it == count - 1) total - base * (count - 1) else base }
    }

    /** Monthly on the first date's day, clamped to short months (31 Jan, 28 Feb, 31 Mar). */
    fun monthlyDates(first: LocalDate, count: Int): List<LocalDate> = (0 until maxOf(count, 0)).map { YearMonth.from(first).plusMonths(it.toLong()).on(first.dayOfMonth) }

    /** [every] so many days, or monthly. */
    fun dueDates(first: LocalDate, count: Int, every: Int?) = if (every == null) monthlyDates(first, count) else List(maxOf(count, 0)) { first.plusDays(it.toLong() * every) }

    /** An edited plan keeps the steps its dates have. */
    fun daysApart(schedule: List<Instalment>, provider: PayLaterProvider): Int? =
        provider.daysApart?.takeIf { days -> schedule.size < 2 || schedule.map { it.due } == dueDates(schedule.first().due, schedule.size, days) }

    /** When a new plan's first instalment falls. [account]: the provider's, with its billing cycle. */
    fun firstDue(provider: PayLaterProvider, purchase: LocalDate, tenure: Int, account: PayLaterAccount?): LocalDate {
        val nextMonth = YearMonth.from(purchase).plusMonths(1).on(purchase.dayOfMonth)
        return when {
            provider == PayLaterProvider.ATOME -> purchase.plusDays(1)
            provider == PayLaterProvider.GRAB && tenure > 1 -> purchase
            provider == PayLaterProvider.BOOST -> nextMonth
            account != null -> firstDueDate(purchase, account.billingDay, account.dueDay)
            provider == PayLaterProvider.TIKTOK -> firstDueDate(purchase, 1, 10)
            else -> nextMonth
        }
    }

    /**
     * After an edit: instalments due before [today] were billed, and a payment covers exactly the [settled] ones, so both stay
     * as they were; the rest of [total] is spread over the others. Null when none is left but the totals differ.
     */
    fun rebuild(existing: List<Instalment>, total: Long, count: Int, firstDue: LocalDate, today: LocalDate, every: Int? = null, settled: Set<Int> = emptySet()): List<Instalment>? {
        val dates = dueDates(firstDue, count, every)
        val kept = existing.filter { it.number <= count && (it.due < today || it.number in settled) }
        val keptSum = kept.sumOf { it.amountSen }
        val open = (1..count) - kept.map { it.number }.toSet()
        if (open.isEmpty()) return kept.sortedBy { it.number }.takeIf { keptSum == total }
        // While the kept ones are as the total splits, so are the rest: the leftover sen stay on the last, as the lender has it.
        val whole = split(total, count)
        val parts = if (kept.all { whole[it.number - 1] == it.amountSen }) open.map { whole[it - 1] } else split(total - keptSum, open.size)
        return (kept + open.zip(parts).map { (number, sen) -> Instalment(number, dates[number - 1], sen) }).sortedBy { it.number }
    }

    /**
     * Applies adjustments in date order. A reduction is spread over instalments due on or after its date, then comes off the
     * latest ones. An increase is spread over instalments due on or after its date, or added to the last one.
     */
    fun apply(adjustments: List<Adjustment>, schedule: List<Instalment>): List<Instalment> {
        val lines = schedule.sortedBy { it.number }.toMutableList()
        if (lines.isEmpty()) return lines
        fun add(index: Int, sen: Long) { lines[index] = lines[index].copy(amountSen = lines[index].amountSen + sen) }
        for (adjustment in adjustments.sortedBy { it.at }) {
            val day = Ledger.day(adjustment.at)
            val future = lines.indices.filter { lines[it].due >= day }
            val delta = adjustment.totalDeltaSen
            if (delta > 0) {
                val targets = future.ifEmpty { listOf(lines.size - 1) }
                targets.zip(split(delta, targets.size)).forEach { (index, part) -> add(index, part) }
            } else if (delta < 0) {
                val futureTotal = future.sumOf { lines[it].amountSen }
                val fromFuture = minOf(-delta, futureTotal)
                // In proportion to what each future instalment still holds.
                var taken = 0L
                future.forEachIndexed { position, index ->
                    val share = if (position == future.size - 1) fromFuture - taken else fromFuture * lines[index].amountSen / maxOf(futureTotal, 1)
                    val cut = minOf(share, lines[index].amountSen)
                    add(index, -cut)
                    taken += cut
                }
                var rest = -delta - taken
                for (index in lines.indices.reversed()) {
                    if (rest <= 0) break
                    val cut = minOf(rest, lines[index].amountSen)
                    add(index, -cut)
                    rest -= cut
                }
            }
        }
        return lines
    }

    /** What a provider describes for an unpaid bill. A warning until the user confirms it was charged. */
    fun possibleLateCharge(provider: PayLaterProvider, unpaidSen: Long): Long? = when {
        unpaidSen <= 0 -> null
        provider == PayLaterProvider.SPAYLATER -> minOf(1_000, unpaidSen)
        provider == PayLaterProvider.TIKTOK || provider == PayLaterProvider.GRAB -> 1_000
        provider == PayLaterProvider.ATOME -> 2_300
        provider == PayLaterProvider.LAZADA -> 3_000
        else -> null
    }

    /** The due day on or after [date]; short months use their last day. */
    fun nextDueDate(date: LocalDate, dueDay: Int): LocalDate =
        (0L..2L).map { YearMonth.from(date).plusMonths(it).on(dueDay) }.firstOrNull { it >= date } ?: date

    /** First due date after a purchase. With bill day and due day the same, it's the next due day after the purchase. */
    fun firstDueDate(purchase: LocalDate, billingDay: Int, dueDay: Int): LocalDate {
        val dayAfter = purchase.plusDays(1)
        if (billingDay == dueDay) return nextDueDate(dayAfter, dueDay)
        val bill = nextDueDate(dayAfter, billingDay)
        return nextDueDate(if (dueDay > billingDay) bill else bill.plusDays(1), dueDay)
    }
}

/** A day of this month, or its last day when the month is shorter. */
fun YearMonth.on(day: Int): LocalDate = atDay(day.coerceIn(1, lengthOfMonth()))

enum class BillStatus(val title: String) {
    UPCOMING("Upcoming"), DUE_TODAY("Due today"), PARTIALLY_PAID("Partially paid"), PAID("Paid"), PAID_LATE("Paid late"), OVERDUE("Overdue")
}

/** One instalment with what has been paid towards it. */
data class PayLaterLine(val purchaseId: String, val accountId: String, val item: String, val number: Int, val count: Int, val due: LocalDate,
    val amountSen: Long, val isEstimate: Boolean, val isCharge: Boolean, val paidSen: Long = 0, val paidOn: LocalDate? = null,
    /** Paid before tracking or as reminder only: no payment behind it. */ val paidOutside: Boolean = false) {
    val remainingSen get() = amountSen - paidSen
    val key get() = "$purchaseId#$number"
}

/** How one instalment stands. What was paid towards an unpaid one is said beside it, so an overdue one always says so. */
enum class LineStatus(val title: String) {
    PAID("Paid"), PAID_EARLY("Paid early"), PAID_LATE("Paid late"), OVERDUE("Overdue"), DUE_TODAY("Due today"), UPCOMING("Upcoming")
}

fun PayLaterLine.status(today: LocalDate): LineStatus = when {
    remainingSen <= 0 -> if (paidOn == null || paidOn == due) LineStatus.PAID else if (paidOn > due) LineStatus.PAID_LATE else LineStatus.PAID_EARLY
    due < today -> LineStatus.OVERDUE
    due == today -> LineStatus.DUE_TODAY
    else -> LineStatus.UPCOMING
}

private val Purchase.isCancelled get() = adjustments.any { it.kind == AdjustmentKind.CANCELLATION }
/** What a plan with nothing left to pay is called. */
val Purchase.endTitle get() = if (isCancelled) "Cancelled" else if (totalRepaymentSen == 0L) "Refunded" else "Paid off"
/** An instalment that a refund or cancellation brought to zero. */
val Purchase.emptyInstalmentTitle get() = if (isCancelled) "Cancelled" else if (adjustments.any { it.kind == AdjustmentKind.REFUND }) "Refunded" else "Nothing due"

/** A payment made for one plan or instalment goes there first, then to the oldest unpaid instalment. */
data class PayLaterPayment(val id: String, val accountId: String, val at: Long, val amountSen: Long, val purchaseId: String? = null, val instalment: Int? = null)

data class BillId(val accountId: String, val month: YearMonth)

/** All instalments of one PayLater account due in the same month: the provider's monthly bill. */
data class PayLaterBill(val accountId: String, val month: YearMonth, val due: LocalDate, val lines: List<PayLaterLine>) {
    val id get() = BillId(accountId, month)
    val totalSen get() = lines.sumOf { it.amountSen }
    val paidSen get() = lines.sumOf { it.paidSen }
    val remainingSen get() = totalSen - paidSen
    val hasEstimate get() = lines.any { it.isEstimate && it.remainingSen > 0 }

    fun status(today: LocalDate): BillStatus = when {
        remainingSen <= 0 -> if (lines.any { it.paidOn != null && it.paidOn > it.due }) BillStatus.PAID_LATE else BillStatus.PAID
        due < today -> BillStatus.OVERDUE
        due == today -> BillStatus.DUE_TODAY
        paidSen > 0 -> BillStatus.PARTIALLY_PAID
        else -> BillStatus.UPCOMING
    }
}

data class Commitment(val month: YearMonth, val confirmedSen: Long, val estimatedSen: Long)

/** What is owed. Nothing is stored about which payment paid what, so any edit leaves a consistent picture. */
class PayLaterLedger(purchases: List<Purchase>, payments: List<PayLaterPayment>) {
    val lines: List<PayLaterLine>
    val bills: List<PayLaterBill>
    /** Payments beyond everything owed, per account. */
    val creditSen: Map<String, Long>

    init {
        val all = mutableListOf<PayLaterLine>()
        val credit = mutableMapOf<String, Long>()
        for ((accountId, plans) in purchases.groupBy { it.accountId }) {
            val mine = plans.flatMap { p ->
                val instalments = p.effectiveInstalments
                val outside = p.reminderPaidNumbers.toSet() + (1..p.paidBeforeCount)
                instalments.map {
                    val paid = it.number in outside
                    PayLaterLine(p.id, accountId, if (p.isCharge) "Late charge" else p.title, it.number, instalments.size, it.due, it.amountSen,
                        p.isEstimate, p.isCharge, if (paid) it.amountSen else 0, if (paid) it.due else null, paid)
                }
            }.filter { it.amountSen > 0 }.sortedWith(compareBy({ it.due }, { it.purchaseId }, { it.number })).toMutableList()
            for (payment in payments.filter { it.accountId == accountId }.sortedWith(compareBy({ it.at }, { it.id }))) {
                var left = payment.amountSen
                val plan = mine.indices.filter { mine[it].purchaseId == payment.purchaseId }
                val target = plan.filter { mine[it].number == payment.instalment }
                for (index in (target + plan + mine.indices).distinct()) {
                    val take = minOf(left, mine[index].remainingSen)
                    if (take <= 0) continue
                    val line = mine[index].copy(paidSen = mine[index].paidSen + take)
                    mine[index] = if (line.remainingSen == 0L) line.copy(paidOn = Ledger.day(payment.at)) else line
                    left -= take
                }
                if (left > 0) credit.merge(accountId, left, Long::plus)
            }
            all += mine
        }
        val known = purchases.map { it.accountId }.toSet()
        for (payment in payments) if (payment.accountId !in known) credit.merge(payment.accountId, payment.amountSen, Long::plus)
        lines = all
        creditSen = credit
        bills = all.groupBy { BillId(it.accountId, YearMonth.from(it.due)) }
            .map { (id, lines) -> PayLaterBill(id.accountId, id.month, lines.minOf { it.due }, lines) }
            .sortedWith(compareBy({ it.due }, { it.accountId }))
    }

    val outstandingSen get() = lines.sumOf { it.remainingSen }
    fun outstandingSen(accountId: String) = lines.filter { it.accountId == accountId }.sumOf { it.remainingSen }
    fun paidSen(purchaseId: String) = lines(purchaseId).sumOf { it.paidSen }
    fun remainingSen(purchaseId: String) = lines(purchaseId).sumOf { it.remainingSen }
    fun lines(purchaseId: String) = lines.filter { it.purchaseId == purchaseId }.sortedBy { it.number }
    fun paidCount(purchaseId: String) = lines(purchaseId).count { it.remainingSen == 0L }
    fun nextLine(purchaseId: String) = lines(purchaseId).filter { it.remainingSen > 0 }.minByOrNull { it.due }
    /** The earliest bill with something left to pay, overdue ones first. */
    val nextBill get() = bills.firstOrNull { it.remainingSen > 0 }

    /** What to pay next: every overdue bill, then each provider's next one, the nearest first. Later months of the same provider are in the full schedule. */
    fun upcoming(today: LocalDate, limit: Int = 4): List<PayLaterBill> {
        val (late, rest) = bills.filter { it.remainingSen > 0 }.partition { it.status(today) == BillStatus.OVERDUE }
        return late + rest.distinctBy { it.accountId }.take(limit)
    }

    /** When the last unpaid instalment is due, of one plan or of everything. */
    fun lastDue(purchaseId: String? = null) = lines.filter { it.remainingSen > 0 && (purchaseId == null || it.purchaseId == purchaseId) }.maxOfOrNull { it.due }

    /** Unpaid amounts due within [days], overdue included: confirmed to estimated. */
    fun dueWithin(days: Int, today: LocalDate): Pair<Long, Long> {
        val (estimated, confirmed) = lines.filter { it.due <= today.plusDays(days.toLong()) }.partition { it.isEstimate }
        return confirmed.sumOf { it.remainingSen } to estimated.sumOf { it.remainingSen }
    }

    fun monthlyCommitments(from: LocalDate, months: Int): List<Commitment> = (0L until months).map { offset ->
        val month = YearMonth.from(from).plusMonths(offset)
        val (estimated, confirmed) = lines.filter { YearMonth.from(it.due) == month }.partition { it.isEstimate }
        Commitment(month, confirmed.sumOf { it.amountSen }, estimated.sumOf { it.amountSen })
    }

    /** Possible charges on overdue bills without a confirmed one yet. Never part of the debt. */
    fun possibleLateCharges(accounts: List<PayLaterAccount>, purchases: List<Purchase>, today: LocalDate): List<Pair<PayLaterBill, Long>> {
        val charged = purchases.filter { it.isCharge && it.schedule.isNotEmpty() }.map { BillId(it.accountId, YearMonth.from(it.schedule[0].due)) }.toSet()
        return bills.mapNotNull { bill ->
            if (bill.status(today) != BillStatus.OVERDUE || bill.id in charged) return@mapNotNull null
            val provider = accounts.find { it.id == bill.accountId }?.provider ?: return@mapNotNull null
            PayLaterMath.possibleLateCharge(provider, bill.remainingSen)?.let { bill to it }
        }
    }

    companion object {
        /** Repayments are expenses recorded for a plan, plus transfers into a PayLater account from iPhone builds before 65. */
        fun payments(transactions: Collection<Transaction>, purchases: List<Purchase>, accountIds: Set<String>): List<PayLaterPayment> {
            val accountOf = purchases.associate { it.id to it.accountId }
            return transactions.flatMap { t ->
                if (t.status != Status.CONFIRMED || t.amountSen == null) return@flatMap emptyList()
                // One payment for several instalments counts for each of them.
                if (t.type == TransactionType.EXPENSE && t.planParts.isNotEmpty())
                    return@flatMap t.planParts.mapNotNull { part -> accountOf[part.purchaseId]?.let { PayLaterPayment(t.id, it, t.occurredAt, part.amountSen, part.purchaseId, part.instalment) } }
                val account = when (t.type) {
                    TransactionType.EXPENSE -> accountOf[t.payLaterPurchaseId]
                    TransactionType.TRANSFER -> t.destinationId?.takeIf { it in accountIds }
                    else -> null
                } ?: return@flatMap emptyList()
                listOf(PayLaterPayment(t.id, account, t.occurredAt, t.amountSen, t.payLaterPurchaseId, t.paidInstalment))
            }
        }
    }
}

/** This month's instalments beside income and the repayment budget. Paid ones count too: it is the month's burden, not what is left. */
data class RepaymentLoad(val dueSen: Long, /** Recurring income a month, or last month's when none is set up. 0 when neither is known. */ val incomeSen: Long, /** 0 when there is none. */ val budgetSen: Long) {
    constructor(ledger: PayLaterLedger, recurring: List<RecurringItem>, transactions: List<Transaction>, budgetSen: Long, today: LocalDate) : this(
        ledger.monthlyCommitments(today, 1).single().let { it.confirmedSen + it.estimatedSen },
        recurring.filter { it.isRunning && it.type == TransactionType.INCOME }.sumOf { it.monthlySen }.takeIf { it > 0 }
            ?: maxOf(Ledger.totals(transactions, YearMonth.from(today).minusMonths(1)).incomeSen, 0), budgetSen)

    /** The debt service ratio in percent, null without an income. */
    val ratio get() = if (incomeSen > 0) (dueSen * 100 + incomeSen / 2) / incomeSen else null
    /** Below zero when the instalments are more than the budget. */
    val budgetLeftSen get() = budgetSen - dueSen
}

/** The instalment a payment was made for, recorded here or matched. */
val Transaction.paidInstalment get() = payLaterInstalment ?: extra.matchedPayment?.takeIf { it > 0 }

/**
 * A bank alert may have logged an instalment's payment before it is recorded here. Trekk only asks which row it is; what
 * it links by itself is in [PlanPayments]. Port of `LoggedPaymentFound` in PayLater.swift; change both. [payments]: closest to the date first.
 */
class LoggedPaymentFound(val payments: List<Transaction>, /** What was ticked or typed. A payment of more than that covers other instalments too. */ val sen: Long? = null) : Problem("This payment is already in Transactions.") {
    companion object {
        fun candidates(sen: Long, payer: String, at: Long, transactions: Collection<Transaction>) = transactions.filter {
            it.status == Status.CONFIRMED && it.type == TransactionType.EXPENSE && it.amountSen == sen && it.accountId == payer &&
                !it.paysPlan && it.subscription == null && it.extra.debtId == null && it.extra.groupId == null && kotlin.math.abs(it.occurredAt - at) <= 7 * 86_400_000L
        }.sortedWith(compareBy({ kotlin.math.abs(it.occurredAt - at) }, { it.id }))
    }
}
