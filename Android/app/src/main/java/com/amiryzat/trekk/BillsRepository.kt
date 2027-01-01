package com.amiryzat.trekk

import android.database.sqlite.SQLiteDatabase
import com.amiryzat.trekk.domain.*
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.abs

// Subscriptions, and what PayLaterRepository.swift does; change both. Call inside Store.write.

object PayLaterProblem {
    const val LINKED = "This belongs to a PayLater purchase. Change or delete it in Bills & Debt."
    const val NOT_PAY_LATER = "Choose a PayLater account."
    const val PRICE = "Enter the original price."
    const val DEDUCTIONS = "The discount and down payment can't be more than the price."
    const val TOO_LARGE = "Amount is too large."
    const val TENURE = "Choose between 1 and 60 instalments."
    const val SCHEDULE = "Every instalment needs a due date and an amount of RM0.00 or more, and the total must be above RM0.00."
    const val DAY = "Choose a billing and due day from 1 to 31."
    const val NO_CHANGE = "Enter an amount for the adjustment."
    const val REDUCTION = "That is more than this purchase's total repayment."
    const val PAYER = "Pay from a bank, cash or e-wallet account."
    const val PAID_BEFORE = "Instalments already paid can't be more than the number of instalments."
    const val NEEDS_PAYER = "Choose the account this plan is paid from first."
    const val PAID_ELSEWHERE = "This instalment was covered by a general payment. Reverse it from the payment history."
    const val PAID_BEFORE_TRACKING = "This was paid before you started tracking. Change Instalments already paid in the plan instead."
    const val DUPLICATE = "That payment was just recorded. Check the payment history before adding it again."
}

private const val gone = "That item no longer exists."
private const val missing = "A selected account or category no longer exists."
private fun checkName(name: String, existing: Collection<String> = emptyList()): String { NameRules.problem(name, existing)?.let { throw Problem(it) }; return name.trim() }

/** The id every phone uses for this bill, or a new one if it is taken (a payment that was undone and redone). */
private fun Edit.freeId(name: String) = stableId(name).takeIf { it !in book[Kinds.transactions] } ?: newId()

// MARK: Subscriptions

/** [date]: the next billing date in the form. [shown]: what it said when the form opened, null for a new one. */
fun Edit.saveSubscription(input: Subscription, date: LocalDate, shown: LocalDate?) {
    val varies = input.extra.varies == true
    if (input.amountSen < 0 || (input.amountSen == 0L && !varies)) throw Problem("Amount must be above RM0.00.")
    if (input.amountSen > Money.maxSen) throw Problem("Amount is too large.")
    if ((input.accountId != null && book.account(input.accountId) == null) || (input.categoryId != null && book.category(input.categoryId) == null)) throw Problem(missing)
    val old = book[Kinds.subscriptions][input.id]
    if (old == null && shown != null) throw Problem(gone)
    // The bill may have been paid while the form was open; an untouched date follows it.
    val next = if (old != null && date == shown) old.nextDate else date
    // Any app version would record the usual amount by itself.
    val payment = if (varies && input.payment == BillPayment.AUTOMATIC) BillPayment.ON_CHECK else input.payment
    val s = input.copy(name = checkName(input.name), payment = payment, extra = input.extra.copy(automatic = null)).let {
        if (old != null && next == old.nextDate && it.cycle == old.cycle)
            it.copy(scheduled = old.scheduled, billingDay = old.billingDay, latestPaymentId = old.latestPaymentId, reminderDates = old.reminderDates, reopenedDates = old.reopenedDates)
        else it.copy(scheduled = next, billingDay = next.dayOfMonth, latestPaymentId = null, reminderDates = old?.reminderDates.orEmpty(), reopenedDates = emptyList())
    }
    put(Kinds.subscriptions, s)
    if (s.isAutomatic) payDueBills(s)
}

private fun Edit.paidDates(id: String) = book.confirmed.mapNotNull { t -> t.subscription?.takeIf { it.subscriptionId == id }?.date }.toSet()

/** Reminder only marks the bill; the others record an expense. */
private fun Edit.completeBill(s: Subscription, date: LocalDate, automatically: Boolean, sen: Long? = null): Subscription {
    val reopened = s.reopenedDates - date
    if (s.payment == BillPayment.REMINDER) return s.copy(reminderDates = s.reminderDates + date, reopenedDates = reopened)
    val t = Transaction(freeId("subscription|${s.id.uppercase()}|${date.epochSecond}"), TransactionType.EXPENSE, if (s.asksAmount) sen else s.amountSen, if (automatically) date.startMs else now,
        s.accountId.orEmpty(), categoryId = s.categoryId, merchant = s.name, method = s.method, autoCategory = s.categoryId?.let { false }, createdAt = now, updatedAt = now,
        subscription = SubscriptionLink(s.id, date, s.latestPaymentId, automatically), extra = TransactionExtra().with(CategoryPick.of(s.categoryId, s.extra)))
    check(t)
    put(Kinds.transactions, t)
    return s.copy(latestPaymentId = t.id, reopenedDates = reopened)
}

private fun Subscription.advanced(completed: Set<LocalDate>): Subscription =
    copy(scheduled = generateSequence(scheduled) { cycle.next(it, billingDay) }.first { it !in completed })

/** A bill the user reopened stays unpaid until they tick it. */
private fun Edit.payDueBills(start: Subscription) {
    var s = start
    val completed = (paidDates(s.id) + s.reminderDates).toMutableSet()
    for (date in start.billingDates(Ledger.today(now))) if (date !in completed && date !in start.reopenedDates) {
        // An existing expense with the exact merchant needs a choice before a scheduled expense is created.
        val name = SmartName.key(s.name)
        if (name.isNotEmpty() && subscriptionCandidates(s, date, null).any { payment ->
            listOfNotNull(payment.merchant, payment.extra.detected).any { SmartName.key(it) == name }
        }) continue
        s = completeBill(s, date, automatically = true)
        completed += date
    }
    s = s.advanced(completed)
    if (s != start) put(Kinds.subscriptions, s)
}

fun Edit.payDueSubscriptions() = book.subscriptions.filter { it.isAutomatic }.forEach { payDueBills(it) }

/** [sen]: what was paid, for a bill whose amount changes. */
fun Edit.tickBill(id: String, date: LocalDate, sen: Long? = null) {
    val s = book[Kinds.subscriptions][id] ?: throw Problem(gone)
    val completed = paidDates(id) + s.reminderDates
    if (!s.showsInBills || s.billingDates(date).lastOrNull() != date || date in completed) return
    val found = subscriptionCandidates(s, date, sen)
    val answer = loggedPayment
    val updated = when {
        answer == null && found.isNotEmpty() -> throw LoggedPaymentFound(found.take(4))
        answer != null && answer != ANOTHER_PAYMENT -> {
            val row = found.firstOrNull { it.id == answer } ?: throw Problem("That expense is no longer available for this bill.")
            put(Kinds.transactions, row.copy(subscription = SubscriptionLink(s.id, date, s.latestPaymentId),
                extra = row.extra.copy(matchedSubscription = true), updatedAt = now))
            s.copy(latestPaymentId = row.id, reopenedDates = s.reopenedDates - date)
        }
        else -> completeBill(s, date, automatically = false, sen)
    }
    put(Kinds.subscriptions, updated.advanced(completed + date))
}

private fun Edit.subscriptionCandidates(s: Subscription, date: LocalDate, sen: Long?): List<Transaction> {
    if (s.payment == BillPayment.REMINDER) return emptyList()
    val account = s.accountId ?: return emptyList()
    val amount = (if (s.asksAmount) sen else s.amountSen)?.takeIf { it > 0 } ?: return emptyList()
    val window = if (s.cycle == BillingCycle.WEEKLY) 3 else 7
    return LoggedPaymentFound.candidates(amount, account, date.startMs, book.confirmed).filter {
        kotlin.math.abs(java.time.temporal.ChronoUnit.DAYS.between(date, Ledger.today(it.occurredAt))) <= window &&
            it.extra.splitId == null && it.linkedId == null && !book.isPlanRecord(it.id)
    }
}

fun Edit.undoSubscriptionPayment(id: String) {
    val t = book[Kinds.transactions][id] ?: return
    val link = t.subscription ?: return
    if (t.extra.matchedSubscription != true) return deleteTransaction(id)
    reopenSubscription(link, id)
    put(Kinds.transactions, t.copy(subscription = null, extra = t.extra.copy(matchedSubscription = null), updatedAt = now))
}

fun Edit.untickReminder(id: String, date: LocalDate) {
    val s = book[Kinds.subscriptions][id] ?: throw Problem(gone)
    if (date in s.reminderDates) put(Kinds.subscriptions, s.copy(reminderDates = s.reminderDates - date, reopenedDates = s.reopenedDates + date))
}

// MARK: PayLater accounts

private fun checkSettings(p: PayLaterAccount) {
    if (p.billingDay !in 1..31 || p.dueDay !in 1..31 || p.reminderDaysBefore !in 0..30) throw Problem(PayLaterProblem.DAY)
    if (listOfNotNull(p.creditLimitSen, p.availableLimitSen).any { it < 0 || it > Money.maxSen }) throw Problem(PayLaterProblem.TOO_LARGE)
}

/** [settings]' id is ignored: the new account's is used. */
fun Edit.createPayLaterAccount(name: String, settings: PayLaterAccount): Account {
    checkSettings(settings)
    val account = createAccount(name, Provider.PAYLATER)
    put(Kinds.payLaterAccounts, settings.copy(id = account.id, limitsUpdatedAt = now.takeIf { settings.creditLimitSen != null || settings.availableLimitSen != null }))
    return account
}

fun Edit.updatePayLaterAccount(name: String, settings: PayLaterAccount) {
    checkSettings(settings)
    updateAccount(settings.id, name, Provider.PAYLATER)
    val old = book[Kinds.payLaterAccounts][settings.id]
    val same = old?.creditLimitSen == settings.creditLimitSen && old?.availableLimitSen == settings.availableLimitSen
    put(Kinds.payLaterAccounts, settings.copy(limitsUpdatedAt = if (same) old?.limitsUpdatedAt else now))
}

/** The provider's instalment account, made on first use. TikTok gets the published cycle that matches the first due day. */
fun Edit.payLaterAccountId(provider: PayLaterProvider, firstDue: LocalDate): String {
    book.payLaterAccounts.find { it.provider == provider && !it.isRunningBalance && book.account(it.id) != null }?.let { return it.id }
    val day = firstDue.dayOfMonth
    val (bill, due) = if (provider == PayLaterProvider.TIKTOK) (if (day == 1) 21 to 1 else 1 to 10) else day to day
    val names = book.accounts.map { it.name.lowercase() }.toSet()
    val name = generateSequence(1) { it + 1 }.map { if (it == 1) provider.title else "${provider.title} $it" }.first { it.lowercase() !in names }
    return createPayLaterAccount(name, PayLaterAccount("", provider, billingDay = bill, dueDay = due)).id
}

/** A postpaid line plus its first statement. */
fun Edit.createRunningBalance(name: String, provider: PayLaterProvider, balanceSen: Long, due: LocalDate, payer: String?, tracks: Boolean, mode: BillPayment, logo: String?): Purchase {
    val account = createPayLaterAccount(name, PayLaterAccount("", provider, billingDay = due.dayOfMonth, dueDay = due.dayOfMonth, isRunningBalance = true, logo = logo))
    return addStatement(account.id, balanceSen, due, payer, tracks, mode)
}

/** One month's bill on a running balance. Bills change each month, so they are never paid automatically. [editing] changes that bill and keeps the payments made for it. */
fun Edit.addStatement(accountId: String, balanceSen: Long, due: LocalDate, payer: String?, tracks: Boolean, mode: BillPayment, editing: Purchase? = null): Purchase = savePurchase(
    (editing ?: Purchase(accountId = accountId, item = "", purchasedAt = now, originalPriceSen = 0, createdAt = now, updatedAt = now)).copy(
        item = "${YearMonth.from(due).format(DateTimeFormatter.ofPattern("MMMM yyyy", Locale.ENGLISH))} bill",
        originalPriceSen = balanceSen, tenure = 1, schedule = listOf(Instalment(1, due, balanceSen)), chargeMode = ChargeMode.NONE, paidFromAccountId = payer,
        tracksInBills = tracks, paymentMode = if (mode == BillPayment.AUTOMATIC) BillPayment.ON_CHECK else mode))

// MARK: Plans

private fun Edit.checkPayer(id: String?) { if (id != null && book.account(id).let { it == null || it.provider == Provider.PAYLATER }) throw Problem(PayLaterProblem.PAYER) }

/** Adds or updates a plan and its down payment. Payments are never touched. */
fun Edit.savePurchase(input: Purchase): Purchase {
    val account = book.account(input.accountId)
    if (account == null || input.accountId !in book[Kinds.payLaterAccounts]) throw Problem(PayLaterProblem.NOT_PAY_LATER)
    var p = input.copy(item = checkName(input.item), merchant = input.merchant.clean())
    val amounts = listOf(p.originalPriceSen, p.discountSen, p.downPaymentSen, p.feesSen, p.taxSen)
    if (amounts.any { it > Money.maxSen }) throw Problem(PayLaterProblem.TOO_LARGE)
    if (p.originalPriceSen <= 0) throw Problem(PayLaterProblem.PRICE)
    if (amounts.any { it < 0 } || p.financedSen < 0) throw Problem(PayLaterProblem.DEDUCTIONS)
    p = p.copy(schedule = p.schedule.sortedBy { it.due }.mapIndexed { i, line -> line.copy(number = i + 1) }, tenure = p.schedule.size)
    if (p.tenure !in 1..60) throw Problem(PayLaterProblem.TENURE)
    if (p.schedule.any { it.amountSen < 0 } || p.agreedTotalSen <= 0) throw Problem(PayLaterProblem.SCHEDULE)
    if (p.agreedTotalSen > Money.maxSen) throw Problem(PayLaterProblem.TOO_LARGE)
    if (p.categoryId != null && book.category(p.categoryId) == null) throw Problem(missing)
    if (p.paidBeforeCount !in 0..p.tenure) throw Problem(PayLaterProblem.PAID_BEFORE)
    if (p.downPaymentSen == 0L) p = p.copy(downPaymentAccountId = null)
    checkPayer(p.paidFromAccountId)
    checkPayer(p.downPaymentAccountId)

    val old = book[Kinds.purchases][p.id]
    if (old != null) {
        p = p.copy(adjustments = old.adjustments, expenseTransactionId = old.expenseTransactionId, downPaymentTransactionId = old.downPaymentTransactionId, createdAt = old.createdAt,
            reminderPaidNumbers = old.reminderPaidNumbers.filter { it <= p.tenure }, autoProcessedThrough = old.autoProcessedThrough)
        // Less than the refunds already given would make the debt negative.
        if (p.totalRepaymentSen < 0) throw Problem(PayLaterProblem.REDUCTION)
    } else p = p.copy(createdAt = now)
    p = p.copy(updatedAt = now)

    // Adding a plan is not spending. An expense written for the whole plan by iPhone builds before 65 goes.
    p.expenseTransactionId?.let { id ->
        for (t in book.transactions) if (t.linkedId == id) put(Kinds.transactions, t.copy(linkedId = null, updatedAt = now))
        if (id in book[Kinds.transactions]) remove(Kinds.transactions, id)
        p = p.copy(expenseTransactionId = null)
    }
    // A down payment left an account at checkout, so it is spending on that day.
    val down = book[Kinds.transactions][p.downPaymentTransactionId]
    if (p.downPaymentSen > 0 && p.downPaymentAccountId != null) {
        val t = (down ?: Transaction(newId(), TransactionType.EXPENSE, 0, 0, "", createdAt = now, updatedAt = now)).copy(type = TransactionType.EXPENSE, amountSen = p.downPaymentSen,
            occurredAt = p.purchasedAt, accountId = p.downPaymentAccountId!!, categoryId = p.categoryId, autoCategory = p.categoryId?.let { false }, merchant = p.merchant ?: p.item,
            note = "Down payment", status = Status.CONFIRMED, updatedAt = now).with(p.pick)
        check(t)
        put(Kinds.transactions, t)
        p = p.copy(downPaymentTransactionId = t.id)
    } else {
        if (down != null) remove(Kinds.transactions, down.id)
        p = p.copy(downPaymentTransactionId = null)
    }
    // Payments follow the plan's category (a plan that never had one leaves theirs alone) and, for transfers from old builds, its provider account.
    for (t in book.transactions) if (t.payLaterPurchaseId == p.id) {
        var moved = t
        if (t.type == TransactionType.EXPENSE && (p.categoryId != null || old?.categoryId != null)
            // A subcategory the user gave one payment stays until the plan's own changes.
            && (t.categoryId != p.categoryId || old?.pick != p.pick && t.pick != p.pick)) moved = moved.with(p.pick).copy(autoCategory = null)
        if (old != null && old.accountId != p.accountId && t.destinationId == old.accountId) moved = moved.copy(destinationId = p.accountId)
        if (moved != t) put(Kinds.transactions, moved.copy(updatedAt = now))
    }
    put(Kinds.purchases, p)
    // The plan may be what was missing to explain a payment that is already there.
    combinePlanPayments()
    return p
}

/** Its payments and down payment stay in Transactions, since that money really left the account; they are only unlinked. */
fun Edit.deletePurchase(id: String) {
    val p = book[Kinds.purchases][id] ?: throw Problem(gone)
    for (t in p.adjustments.mapNotNull { it.transactionId } + listOfNotNull(p.expenseTransactionId)) if (t in book[Kinds.transactions]) remove(Kinds.transactions, t)
    for (t in book.transactions) if (t.payLaterPurchaseId == id) put(Kinds.transactions, t.copy(payLaterPurchaseId = null, payLaterInstalment = null, updatedAt = now))
        else if (t.pays(id)) put(Kinds.transactions, without(t, id))
    remove(Kinds.purchases, id)
}

/** A refund, cancellation or fee correction. It changes what is still owed, not past spending. */
fun Edit.addAdjustment(purchaseId: String, adjustment: Adjustment) {
    val p = book[Kinds.purchases][purchaseId] ?: throw Problem(gone)
    val delta = adjustment.totalDeltaSen
    if (delta == 0L) throw Problem(PayLaterProblem.NO_CHANGE)
    if (abs(delta) > Money.maxSen) throw Problem(PayLaterProblem.TOO_LARGE)
    if (-delta > p.totalRepaymentSen) throw Problem(PayLaterProblem.REDUCTION)
    put(Kinds.purchases, p.copy(adjustments = p.adjustments + adjustment.copy(note = adjustment.note.clean(), transactionId = null), updatedAt = now))
}

fun Edit.deleteAdjustment(purchaseId: String, adjustmentId: String) {
    val p = book[Kinds.purchases][purchaseId] ?: throw Problem(gone)
    val adjustment = p.adjustments.find { it.id == adjustmentId } ?: throw Problem(gone)
    adjustment.transactionId?.let { if (it in book[Kinds.transactions]) remove(Kinds.transactions, it) }
    put(Kinds.purchases, p.copy(adjustments = p.adjustments - adjustment, updatedAt = now))
}

/** A confirmed late charge joins the overdue bill it belongs to. */
fun Edit.confirmLateCharge(accountId: String, due: LocalDate, sen: Long) {
    // A second tap must not charge the bill twice.
    if (book.purchases.any { it.isCharge && it.accountId == accountId && it.schedule.firstOrNull()?.let { line -> YearMonth.from(line.due) } == YearMonth.from(due) }) return
    savePurchase(Purchase(accountId = accountId, item = "Late charge", purchasedAt = due.startMs, originalPriceSen = sen, schedule = listOf(Instalment(1, due, sen)),
        isCharge = true, createdAt = now, updatedAt = now))
}

// MARK: Payments

/** For [Edit.loggedPayment]: record a new payment. */
const val ANOTHER_PAYMENT = ""

/**
 * A repayment is an expense from the paying account, in the plan's category: that is when the purchase counts as
 * spending, once. Without [purchaseId] the payment is for the whole bill and is split per plan, oldest first.
 * Throws [LoggedPaymentFound] when the payment may already be in Transactions, by itself or as part of one payment to the
 * lender for several instalments ([PlanPayments]), until [Edit.loggedPayment] has the user's answer.
 */
fun Edit.recordPayment(accountId: String, payer: String, sen: Long, at: Long, note: String?, purchaseId: String? = null, instalment: Int? = null,
    checkRepeat: Boolean = true, stableName: String? = null) {
    val provider = book[Kinds.payLaterAccounts][accountId]?.provider ?: throw Problem(PayLaterProblem.NOT_PAY_LATER)
    checkPayer(payer)
    if (sen <= 0 || sen > Money.maxSen) throw Problem("Amount must be above RM0.00.")
    val plans = book.purchases.filter { it.accountId == accountId }
    // A double tap or a repeated save must not pay twice.
    if (checkRepeat) {
        val ids = plans.map { it.id }.toSet()
        val recent = book.confirmed.filter { it.accountId == payer && it.payLaterPurchaseId in ids && abs(it.createdAt - now) < 120_000 }
        if (if (purchaseId == null) recent.isNotEmpty() && recent.sumOf { it.amountSen ?: 0 } == sen
            else recent.any { it.payLaterPurchaseId == purchaseId && it.payLaterInstalment == instalment && it.amountSen == sen }) throw Problem(PayLaterProblem.DUPLICATE)
    }
    val parts = linkedMapOf<Purchase, Long>()
    if (purchaseId != null) parts[plans.find { it.id == purchaseId } ?: throw Problem(gone)] = sen
    else {
        var left = sen
        for (line in book.ledger.lines.filter { it.accountId == accountId && it.remainingSen > 0 }.sortedWith(compareBy({ it.due }, { it.number }))) {
            val take = minOf(left, line.remainingSen)
            if (take > 0) parts.merge(plans.first { it.id == line.purchaseId }, take, Long::plus)
            left -= take
        }
        // Paying more than is owed: the rest sits with the latest plan as credit.
        if (left > 0) parts.merge(parts.keys.lastOrNull() ?: plans.maxByOrNull { it.purchasedAt } ?: throw Problem(PayLaterProblem.NO_CHANGE), left, Long::plus)
    }
    // An older app version counts a matched payment towards the plan's first unpaid instalment. On an automatic plan it
    // would then pay a later one again by itself.
    fun canMatch(plan: Purchase) = plan.paymentMode != BillPayment.AUTOMATIC || instalment == null || book.ledger.lines(plan.id).find { it.remainingSen > 0 }?.number == instalment
    if (checkRepeat) {
        val answer = loggedPayment
        val same = if (parts.size > 1 || canMatch(parts.keys.single())) LoggedPaymentFound.candidates(sen, payer, at, book.confirmed) else emptyList()
        val shared = PlanPayments.offers(sen, provider, payer, at, book.confirmed).filter { it.freeSen != sen || it.planParts.isNotEmpty() }
        val found = (same + shared).filter { !book.isPlanRecord(it.id) }
        if (answer == null && found.isNotEmpty()) throw LoggedPaymentFound(found.take(3), sen)
        // The user said that none of these is it, so Trekk must not put it there by itself either.
        if (answer == ANOTHER_PAYMENT) for (t in PlanPayments.offers(sen, provider, payer, at, book.confirmed)) if (t.extra.plans == null)
            put(Kinds.transactions, t.copy(extra = t.extra.copy(plans = emptyList()), updatedAt = now))
        if (answer != null && answer != ANOTHER_PAYMENT) {
            val t = found.find { it.id == answer } ?: throw Problem(gone)
            if (parts.size > 1 || same.none { it.id == t.id }) {
                val covered = PlanPayments.parts(sen, purchaseId, instalment, book.ledger.lines.filter { it.accountId == accountId }).ifEmpty { throw Problem(gone) }
                return put(Kinds.transactions, PlanPayments.link(t, covered, book.purchases).copy(updatedAt = now))
            }
            val plan = parts.keys.single()
            return put(Kinds.transactions, // One already in the plan's category keeps the subcategory it has.
                (if (plan.categoryId == null || plan.categoryId == t.categoryId && plan.detail == null) t else t.with(plan.pick)).let { it.copy(payLaterPurchaseId = plan.id,
                autoCategory = if (plan.categoryId != null) false else t.autoCategory, extra = it.extra.copy(matchedPayment = instalment ?: 0), updatedAt = now) })
        }
    }
    val label = "${book.account(accountId)?.name} instalment"
    for ((plan, part) in parts) {
        val t = Transaction(stableName?.let { freeId(it) } ?: newId(), TransactionType.EXPENSE, part, at, payer, categoryId = plan.categoryId, merchant = plan.item,
            note = note.clean() ?: label, autoCategory = plan.categoryId?.let { false }, createdAt = now, updatedAt = now, payLaterPurchaseId = plan.id, payLaterInstalment = instalment).with(plan.pick)
        check(t)
        put(Kinds.transactions, t)
    }
}

/** Ticks the instalments that a payment from the bank covered. See [PlanPayments]. Runs after every alert and sync, when Trekk opens and when a plan is saved, because either can come last. */
fun Edit.combinePlanPayments(): List<PlanPayments.Match> {
    val matches = if (book.purchases.isEmpty()) emptyList() else PlanPayments.find(book.transactions, book.purchases, book.payLaterAccounts)
    if (matches.isEmpty()) return matches
    val untold = db.untoldPlanPayments(book).map { it.id }  // before they change
    matches.forEach { match ->
        put(Kinds.transactions, PlanPayments.link(book[Kinds.transactions].getValue(match.payment), match.parts, book.purchases).copy(updatedAt = now))
        match.replaced.forEach { remove(Kinds.transactions, it) }
    }
    db.setMeta(untoldKey, (untold + matches.map { it.payment }).joinToString(","))
    return matches
}

private const val untoldKey = "plans.untold"

/** Payments whose instalments Trekk ticked by itself, until this phone has told the user. */
fun SQLiteDatabase.untoldPlanPayments(book: Book): List<Transaction> {
    // The first time: what was ticked before Trekk said so.
    val ids = meta(untoldKey)?.split(",")?.toSet() ?: book.transactions.filter { it.planParts.isNotEmpty() }.map { it.id }.toSet()
    setMeta(untoldKey, ids.joinToString(","))
    return book.transactions.filter { it.id in ids && (it.planParts.isNotEmpty() || it.extra.matchedPayment != null) }
}

fun Edit.toldPlanPayments(ids: List<String>) = db.setMeta(untoldKey, db.meta(untoldKey).orEmpty().split(",").filter { it !in ids }.joinToString(","))

/** Takes the instalments off again. The payments stay, and Trekk doesn't tick by them again. */
fun Edit.undoPlanTicks(ids: List<String>) {
    // One that no longer covers anything would be deleted instead.
    ids.mapNotNull { book[Kinds.transactions][it] }.filter { it.planParts.isNotEmpty() || it.extra.matchedPayment != null }.forEach { reversePayment(it.id) }
    toldPlanPayments(ids)
}

/** Takes a payment back. One that was already in Transactions when it was linked stays there. With a [plan], a payment for several instalments only loses that plan's. */
fun Edit.reversePayment(id: String, plan: String? = null) {
    val t = book[Kinds.transactions][id] ?: throw Problem(gone)
    if (t.planParts.isNotEmpty()) put(Kinds.transactions, without(t, plan))
    else if (t.extra.matchedPayment != null) {
        val provider = book[Kinds.payLaterAccounts][book[Kinds.purchases][t.payLaterPurchaseId]?.accountId]?.provider
        // Without a list, Trekk would put it back by itself.
        put(Kinds.transactions, t.copy(payLaterPurchaseId = null, extra = t.extra.copy(matchedPayment = null, plans = if (provider?.isNamed(t.detectedName) == true) emptyList() else t.extra.plans), updatedAt = now))
    } else deleteTransaction(id)
}

private fun Edit.without(t: Transaction, plan: String?, number: Int? = null) =
    t.copy(extra = t.extra.copy(plans = t.planParts.filterNot { (plan == null || it.purchaseId == plan) && (number == null || it.instalment == number) }), updatedAt = now)

/** Reminder-only plans mark it paid; others record what is left of it from the plan's paying account. */
fun Edit.tickInstalment(purchaseId: String, number: Int, at: Long = now) {
    val p = book[Kinds.purchases][purchaseId] ?: throw Problem(gone)
    if (p.paymentMode == BillPayment.REMINDER) {
        if (number !in p.reminderPaidNumbers) put(Kinds.purchases, p.copy(reminderPaidNumbers = p.reminderPaidNumbers + number, updatedAt = now))
        return
    }
    val payer = p.paidFromAccountId ?: throw Problem(PayLaterProblem.NEEDS_PAYER)
    val line = book.ledger.lines(purchaseId).find { it.number == number }?.takeIf { it.remainingSen > 0 } ?: return
    recordPayment(p.accountId, payer, line.remainingSen, at, null, purchaseId, number)
}

/** Removes the tick, or the payments made for that instalment. */
fun Edit.untickInstalment(purchaseId: String, number: Int) {
    val p = book[Kinds.purchases][purchaseId] ?: throw Problem(gone)
    if (number in p.reminderPaidNumbers) return put(Kinds.purchases, p.copy(reminderPaidNumbers = p.reminderPaidNumbers - number, updatedAt = now))
    if (number <= p.paidBeforeCount) throw Problem(PayLaterProblem.PAID_BEFORE_TRACKING)
    val payments = book.confirmed.filter { (it.payLaterPurchaseId == purchaseId && it.paidInstalment == number) || it.planParts.any { part -> part.purchaseId == purchaseId && part.instalment == number } }
    if (payments.isEmpty()) throw Problem(PayLaterProblem.PAID_ELSEWHERE)
    payments.forEach { if (it.planParts.isNotEmpty()) put(Kinds.transactions, without(it, purchaseId, number)) else if (it.extra.matchedPayment != null) reversePayment(it.id) else remove(Kinds.transactions, it.id) }
}

/** Automatic plans: instalments due from the day the plan was added up to today, once each. */
fun Edit.payDueInstalments() {
    val today = Ledger.today(now)
    for (p in book.purchases) {
        val payer = p.paidFromAccountId ?: continue
        if (!p.tracksInBills || p.paymentMode != BillPayment.AUTOMATIC || p.autoProcessedThrough == today) continue
        val start = maxOf(Ledger.day(p.createdAt), p.autoProcessedThrough?.plusDays(1) ?: LocalDate.MIN)
        for (line in book.ledger.lines(p.id)) if (line.remainingSen > 0 && line.due in start..today)
            recordPayment(p.accountId, payer, line.remainingSen, line.due.startMs, null, p.id, line.number, checkRepeat = false,
                stableName = "paylater|${p.id.uppercase()}|${line.number}")
        put(Kinds.purchases, p.copy(autoProcessedThrough = today))
    }
}

/** Early settlement at the lender's quote: the difference becomes a fee correction, then one payment clears the rest. */
fun Edit.settlePurchase(purchaseId: String, quotedSen: Long, at: Long, payer: String) {
    val p = book[Kinds.purchases][purchaseId] ?: throw Problem(gone)
    val remaining = book.ledger.remainingSen(purchaseId)
    if (quotedSen <= 0 && remaining <= 0) throw Problem(PayLaterProblem.NO_CHANGE)
    if (quotedSen != remaining) addAdjustment(purchaseId, Adjustment(kind = AdjustmentKind.FEE_CORRECTION, at = at, principalDeltaSen = 0, feeDeltaSen = quotedSen - remaining, note = "Early settlement quote"))
    if (quotedSen > 0) recordPayment(p.accountId, payer, quotedSen, at, "Settled in full", purchaseId)
}
