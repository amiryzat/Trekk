package com.amiryzat.trekk.domain

import java.time.LocalDate

/** Money typed into an optional field: nothing is 0, and anything else has to be a valid amount of 0 or more. */
fun optionalSen(text: String): Long? = if (text.isBlank()) 0 else Money.parseBalance(text)?.takeIf { it >= 0 }

/** Everything typed into the Loans & BNPL form, and the plan it adds up to. Ported from LoanPlanForm.swift; change both. */
data class LoanDraft(
    val running: Boolean = false, val provider: PayLaterProvider = PayLaterProvider.SPAYLATER, val item: String = "", val merchant: String = "", val purchased: LocalDate,
    val category: CategoryPick = CategoryPick(), val amount: String = "", val discount: String = "", val down: String = "", val downFrom: String? = null, val payer: String? = null,
    val tenure: Int = 3, val firstDue: LocalDate, val mode: ChargeMode = ChargeMode.PER_MONTH, val rate: String = "", /** The user chose the charges, so another length doesn't change them. */ val ownCharges: Boolean = false,
    val monthly: String = "", val first: String = "", val total: String = "", val eachMonth: Boolean = false, val rows: List<Pair<LocalDate, String>> = emptyList(),
    val paidBefore: String = "", val tracks: Boolean = true, val payment: BillPayment = BillPayment.ON_CHECK, val logo: String? = null,
    /** Of the plan being edited. */ val original: PayLaterProvider? = null,
    /** Identical orders. Everything else in the form is for one of them. */ val quantity: Int = 1) {

    /** [problem] says what is missing; the rest only counts when it is null. */
    class Plan(val schedule: List<Instalment>, val method: AmountMethod, val charges: Charges, val problem: String? = null) {
        val totalSen get() = schedule.sumOf { it.amountSen }
        val monthlySen get() = (schedule.getOrNull(1) ?: schedule.firstOrNull())?.amountSen ?: 0
    }

    val rule get() = provider.rule
    /** Down payments, discounts and yearly rates exist at a shop or a bank, never at a PayLater. A figure that was entered always shows. */
    val isLender get() = provider == PayLaterProvider.CUSTOM
    val modes get() = if (isLender || mode == ChargeMode.PER_YEAR || mode == ChargeMode.REDUCING) ChargeMode.entries else listOf(ChargeMode.NONE, ChargeMode.PER_MONTH)
    val charges get() = ChargeChoice(mode, rateBasisPoints)
    val isUsual get() = charges == ChargeChoice.usual(provider, tenure)
    /** Days between instalments. */
    fun step(old: Purchase?) = if (old != null && provider == original) PayLaterMath.daysApart(old.schedule, provider) else provider.daysApart
    val paidCount get() = (paidBefore.filter { it in '0'..'9' }.toIntOrNull() ?: 0).coerceIn(0, tenure)
    /** What PayLater pays for you. The price is this plus any discount and down payment. */
    val financedSen get() = Money.parse(amount)
    val rateBasisPoints get() = Money.parseBalance(rate)?.takeIf { it in 0..Int.MAX_VALUE }?.toInt()
    /** A saved plan keeps the tax rate it was made with. */
    fun taxBasisPoints(old: Purchase?) = old?.takeIf { provider == original }?.taxBasisPoints ?: rule?.taxBasisPoints ?: 0

    /** Trekk's own sums from the amount, tenure and rate. */
    fun worked(old: Purchase?): Plan? {
        val sen = financedSen ?: return null
        val charges = charges.charges(sen, tenure, taxBasisPoints(old), provider)
        return Plan(PayLaterMath.schedule(sen + charges.totalSen, tenure, firstDue, step(old)), AmountMethod.ESTIMATE, charges)
    }

    /** The lender's figures beat the estimate: amounts for each month, then the lender's total, then the monthly and first payments. */
    fun plan(old: Purchase?, today: LocalDate, settled: Set<Int> = emptySet()): Plan {
        fun no(text: String) = Plan(emptyList(), AmountMethod.ESTIMATE, Charges(0, 0), text)
        val sen = financedSen ?: return no("Type the amount to see the monthly payment.")
        fun lender(schedule: List<Instalment>, method: AmountMethod) = Plan(schedule, method, Charges(maxOf(schedule.sumOf { it.amountSen } - sen, 0), 0))
        /** When editing, instalments already due or paid stay as they were and the rest is spread again to keep the total. */
        fun keepBilled(schedule: List<Instalment>) = if (old == null) schedule else PayLaterMath.rebuild(old.schedule, schedule.sumOf { it.amountSen }, tenure, firstDue, today, step(old), settled)
        val billed = "Every instalment is already billed. Turn on Different amount each month to change them."
        if (eachMonth) return lender(rows.mapIndexed { i, (due, text) -> Instalment(i + 1, due, optionalSen(text) ?: return no("Instalment ${i + 1} isn't a valid amount.")) }, AmountMethod.EXACT_SCHEDULE)
        if (total.isNotBlank()) {
            val all = Money.parse(total) ?: return no("Enter the lender's total as an amount.")
            return lender(keepBilled(PayLaterMath.schedule(all, tenure, firstDue, step(old))) ?: return no(billed), AmountMethod.CONFIRMED_TOTAL)
        }
        val worked = worked(old)!!
        if (monthly.isNotBlank() || first.isNotBlank()) {
            val every = optionalSen(monthly)
            val one = optionalSen(first)
            if (every == null || one == null) return no("Enter the monthly and first payment as amounts.")
            val schedule = PayLaterMath.schedule(if (first.isNotBlank()) one else every, if (monthly.isNotBlank()) every else worked.monthlySen, tenure, firstDue, step(old))
            return lender(schedule.map { line -> old?.schedule?.find { it.number == line.number && (it.due < today || it.number in settled) } ?: line }, AmountMethod.EXACT_SCHEDULE)
        }
        if (mode != ChargeMode.NONE && rateBasisPoints == null) return no("Enter the rate.")
        return Plan(keepBilled(worked.schedule) ?: return no(billed), AmountMethod.ESTIMATE, worked.charges)
    }

    // What changing one field does to the others.

    private fun with(choice: ChargeChoice) = copy(mode = choice.mode, rate = choice.rateBasisPoints?.let { Money.plain(it.toLong()) }.orEmpty())
    /** The provider's own charges for this length, unless the user chose others. */
    fun usual(): LoanDraft = if (ownCharges) this else with(ChargeChoice.usual(provider, tenure))
    fun withRate(text: String) = copy(rate = text, ownCharges = true)
    fun withMode(new: ChargeMode) = copy(mode = new, ownCharges = true)
    fun withTenure(months: Int, old: Purchase? = null) = copy(tenure = months).usual().lined(false, old)
    fun withFirstDue(day: LocalDate, old: Purchase? = null) = copy(firstDue = day).lined(true, old)
    fun withEachMonth(on: Boolean, old: Purchase?): LoanDraft {
        val worked = if (on) worked(old) else null
        return if (worked != null && (rows.size != tenure || rows.all { it.second.isBlank() })) copy(eachMonth = true, rows = worked.schedule.map { it.due to Money.plain(it.amountSen) }) else copy(eachMonth = on).lined(false, old)
    }
    fun withRunning(on: Boolean) = if (!on) copy(running = false) else copy(running = true, payment = if (payment == BillPayment.AUTOMATIC) BillPayment.ON_CHECK else payment, item = item.ifBlank { provider.title })
    /** [old] is the plan being edited: going back to its provider brings its charges back. */
    fun withProvider(new: PayLaterProvider, old: Purchase?): LoanDraft {
        val named = copy(provider = new, tenure = if (old == null) new.offered(tenure) else tenure, ownCharges = false,
            item = if (running && (item.isBlank() || PayLaterProvider.entries.any { it.title == item })) new.title else item)
        if (old == null || new != original) return named.usual()
        val saved = ChargeChoice.saved(old, new)
        return named.with(saved).let { it.copy(ownCharges = !it.isUsual) }
    }

    /** The total would win over a monthly payment. */
    fun withMonthly(text: String) = copy(monthly = text, total = if (text.isNotEmpty() && text != monthly) "" else total)

    /** The form with what the screenshots showed, and what the user should check. Everything else keeps its value.
     *  [firstDue]: when the first instalment usually falls, for a purchase date and tenure. */
    fun filled(plan: TikTokPlan, suggested: CategoryPick?, today: LocalDate, firstDue: (LocalDate, Int) -> LocalDate): Pair<LoanDraft, List<String>> {
        val bought = plan.purchased ?: purchased
        val first = plan.schedule.firstOrNull()?.due ?: firstDue(bought, plan.tenure)
        val total = Money.plain(plan.totalSen)
        val paid = plan.schedule.map { it.due }.ifEmpty { PayLaterMath.monthlyDates(first, plan.tenure) }.count { it < today }
        // The lender's own figures, so no rate of Trekk's on top.
        return copy(running = false, provider = PayLaterProvider.TIKTOK, item = plan.name?.let { plan.shortName ?: ProductName.short(it) } ?: item, purchased = bought, category = suggested ?: category, tenure = plan.tenure, firstDue = first,
            mode = ChargeMode.NONE, rate = "", ownCharges = true, amount = total, total = total, monthly = "", first = "", eachMonth = !plan.isRegular,
            rows = if (plan.isRegular) emptyList() else plan.schedule.map { it.due to Money.plain(it.amountSen) }, paidBefore = if (paid > 0) "$paid" else "") to
            listOfNotNull("name".takeIf { plan.name == null || plan.nameIsCut }, "purchase date".takeIf { plan.purchased == null }, "amounts".takeIf { plan.amountsAreUnproven },
                "first payment date".takeIf { plan.schedule.isEmpty() }, "instalments already paid")
    }

    /** A saved plan with the lender's own figures, and what that changes. Its name, category, picture and payment settings stay.
     *  So does the amount of each [settled] instalment: a payment covers exactly that, and what is left is the lender's. */
    fun corrected(plan: TikTokPlan, saved: Purchase, settled: Set<Int>, today: LocalDate): Pair<LoanDraft, String> {
        val old = saved.schedule
        val read = plan.schedule.ifEmpty { PayLaterMath.schedule(plan.totalSen, plan.tenure, firstDue, step(saved)).let { all -> if (all.size == old.size) all.mapIndexed { i, line -> line.copy(due = old[i].due) } else all } }
        val paid = old.filter { it.number in settled }.associate { it.number to it.amountSen }
        val lines = read.map { it.copy(amountSen = paid[it.number] ?: it.amountSen) }
        val sum = lines.sumOf { it.amountSen }
        // Without a fee the amount was the total, and still is.
        val hasFee = financedSen?.let { it < sum && it != saved.agreedTotalSen } == true
        val base = if (hasFee) this else copy(amount = Money.plain(sum), mode = ChargeMode.NONE, rate = "")
        // The total alone, when the form works out the same from it.
        val uneven = PayLaterMath.rebuild(old, sum, lines.size, lines[0].due, today, step(saved), settled) != lines
        val draft = base.copy(purchased = plan.purchased ?: purchased, tenure = lines.size, firstDue = lines[0].due, monthly = "", first = "", ownCharges = true,
            eachMonth = uneven, total = if (uneven) "" else Money.plain(sum), rows = lines.map { it.due to Money.plain(it.amountSen) })

        val totals = "total from ${Money.format(saved.agreedTotalSen)} to ${Money.format(sum)}"
        val amounts = old.zip(lines).filter { (a, b) -> a.amountSen != b.amountSen }
        val changes = when {
            old.size != lines.size -> listOf("from ${old.size} to ${lines.size} instalments, $totals")
            amounts.size > 2 -> listOf("${amounts.size} instalments, $totals")
            else -> amounts.map { (a, b) -> "instalment ${a.number} from ${Money.format(a.amountSen)} to ${Money.format(b.amountSen)}" }
        } + listOfNotNull("due dates".takeIf { old.zip(lines).any { (a, b) -> a.due != b.due } }, "purchase date".takeIf { draft.purchased != Ledger.day(saved.purchasedAt) })
        val check = listOfNotNull("amounts".takeIf { plan.amountsAreUnproven }, "your refunds and corrections".takeIf { saved.adjustments.isNotEmpty() })
        return draft to listOfNotNull(if (changes.isEmpty()) "This plan already matches the screenshots." else "Changed: ${changes.joinToString(", ")}.",
            "Paid instalments keep the amount you paid.".takeIf { lines != read }, "Check: ${check.joinToString(", ")}.".takeIf { check.isNotEmpty() }).joinToString(" ")
    }

    /** One row for each month, keeping what was typed. */
    private fun lined(resetDates: Boolean, old: Purchase?): LoanDraft {
        val dates = PayLaterMath.dueDates(firstDue, tenure, step(old))
        return copy(rows = dates.mapIndexed { i, day -> (if (resetDates) day else rows.getOrNull(i)?.first ?: day) to (rows.getOrNull(i) ?: rows.lastOrNull())?.second.orEmpty() })
    }

    companion object {
        fun firstDue(provider: PayLaterProvider, purchased: LocalDate, tenure: Int, accounts: List<PayLaterAccount>, preferred: String?): LocalDate =
            PayLaterMath.firstDue(provider, purchased, tenure, accounts.find { it.id == preferred && it.provider == provider } ?: accounts.find { it.provider == provider && !it.isRunningBalance })

        fun editing(p: Purchase, provider: PayLaterProvider): LoanDraft {
            val lines = p.schedule
            val later = lines.drop(1).map { it.amountSen }
            val exact = p.method == AmountMethod.EXACT_SCHEDULE
            val uneven = exact && later.toSet().size > 1
            return LoanDraft(false, provider, p.item, p.merchant.orEmpty(), Ledger.day(p.purchasedAt), p.pick, Money.plain(p.financedSen),
                p.discountSen.takeIf { it > 0 }?.let(Money::plain).orEmpty(), p.downPaymentSen.takeIf { it > 0 }?.let(Money::plain).orEmpty(), p.downPaymentAccountId, p.paidFromAccountId,
                p.tenure, lines.first().due, p.chargeMode, eachMonth = uneven, rows = lines.map { it.due to Money.plain(it.amountSen) },
                first = if (exact && !uneven) Money.plain(lines.first().amountSen) else "", monthly = if (exact && !uneven) Money.plain(later.firstOrNull() ?: lines.first().amountSen) else "",
                total = if (p.method == AmountMethod.CONFIRMED_TOTAL) Money.plain(p.agreedTotalSen) else "",
                paidBefore = p.paidBeforeCount.takeIf { it > 0 }?.toString().orEmpty(), tracks = p.tracksInBills, payment = p.paymentMode, logo = p.logo, original = provider).with(ChargeChoice.saved(p, provider)).let { it.copy(ownCharges = !it.isUsual) }
        }
    }
}
