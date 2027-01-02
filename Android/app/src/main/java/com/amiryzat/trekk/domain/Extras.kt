package com.amiryzat.trekk.domain

import java.time.LocalDate

// Port of Extras.swift: optional details of the existing records. How they are written is in Records.kt.
// Every field is optional: older rows don't have it.

/** [amountSen] is for the whole line, not for one piece. Negative for a discount. */
data class ReceiptLine(val name: String, val amountSen: Long, val quantity: Int? = null)

data class TransactionExtra(
    /** Leaves the row out of spending, income, budgets and reports. It still moves the account's balance. */
    val leftOut: Boolean? = null,
    override val detail: String? = null,
    /** The debt this row lent, borrowed or paid back. */
    val debtId: String? = null,
    /** The bill split this expense belongs to. */
    val splitId: String? = null,
    val items: List<ReceiptLine>? = null,
    /**
     * Already in Transactions when the user linked it to a plan, so undoing the payment keeps it. The instalment it paid,
     * or 0 for the plan as a whole. It isn't in `payLaterInstalment`, because app versions before this delete a payment
     * with an instalment there when that instalment is undone.
     */
    val matchedPayment: Int? = null,
    /** A shared bill's purchase or settlement. Only the purchase has a personal share. */
    val groupId: String? = null,
    val personalSen: Long? = null,
    /** The merchant or person as the bank or a file wrote it. `merchant` is what Trekk shows ([SmartName]). Null on rows typed in. */
    val detected: String? = null,
    /** The user named this row, or removed its name: it no longer follows [detected]. */
    val renamed: Boolean? = null,
    override val subcategoryId: String? = null,
    val matchedSubscription: Boolean? = null,
    /** Several instalments this one payment covered ([PlanPayments]). Empty: the user said it isn't for them, so it is never linked by itself. */
    val plans: List<PlanPart>? = null,
    /** This row paid that person back, or was paid by them ([PaybackLedger]). */
    val personId: String? = null,
    /** Their name in Paybacks. `merchant` is the bank's. */
    val person: String? = null,
    /** It was in Transactions before it was linked to a person or a loan, so unlinking keeps it. */
    val linkedPerson: Boolean? = null,
    /** The category the user had chosen before it was linked, which comes back with unlinking. */
    val before: CategoryPick? = null,
    /** The user said it isn't somebody paying back, or took it out of Paybacks: Trekk never links it by itself ([PaybackMatch]). */
    val notPayback: Boolean? = null,
) : Subcategorised {
    /** It belongs to Paybacks. Nothing that works by itself may turn it into something else. */
    val isBetweenPeople get() = debtId != null || groupId != null || personId != null
    /** Only money between people, not something that was bought. */
    val isRepayment get() = debtId != null || personId != null || groupId != null && personalSen == null
}

/**
 * Its subcategories ([Category.subcategories]): [details] are the names of those on offer, for app versions before 0.14.0. No [subs] means
 * it was last changed by one of those. [starters]: up to which [CategoryRules.starterVersion] the user has seen Trekk's own ones.
 */
data class CategoryExtra(val details: List<String>? = null, val subs: List<Subcategory>? = null, val starters: Int? = null)

/** [leftOutOfNetWorth]: money that isn't the user's own, such as a child's savings. [order]: its place on Home and in lists, from 0; null comes after those, by name. [logo], [design], [icon]: how the card looks, ids from CardStyle.kt; null follows the provider.
 * [qr], [qrColor]: what the bank's QR says and its colour ([PaymentQr]); the picture isn't kept. [holder], [number]: whose account it is and its number, for the card's other side and a shared QR, as the user wrote them. */
data class AccountExtra(val leftOutOfNetWorth: Boolean? = null, val note: String? = null, val order: Int? = null,
    val logo: String? = null, val design: String? = null, val icon: String? = null,
    val qr: String? = null, val qrColor: Int? = null, val holder: String? = null, val number: String? = null) : java.io.Serializable

/** No [cycle] is monthly. [perDay]: the limit is for one spending day. [days] count for a daily limit, 1 = Monday to 7 = Sunday; null is every day. */
data class BudgetExtra(val cycle: RepeatCycle? = null, val perDay: Boolean? = null, val days: List<Int>? = null)

/** Money added by itself: [autoSen] every [autoCycle], next on [autoNext]. [autoDay]: the chosen day of the month, which a short month can't show in [autoNext]. */
data class GoalExtra(val deadline: LocalDate? = null, val autoSen: Long? = null, val autoCycle: RepeatCycle? = null, val autoNext: LocalDate? = null, val autoDay: Int? = null)

/**
 * No [cycle] is monthly, on the item's day. [skipDays]: days a daily item doesn't happen on, 1 = Monday. [destinationId]: where a
 * transfer goes. [active]: whether an item that isn't a plain monthly expense or income is running. Its isActive is stored as
 * false, because app versions before these existed would record it as a monthly payment.
 */
data class RecurringExtra(val cycle: RepeatCycle? = null, val skipDays: List<Int>? = null, val destinationId: String? = null, val active: Boolean? = null,
    override val detail: String? = null, override val subcategoryId: String? = null) : Subcategorised

/**
 * [isBill]: added as a bill, not a subscription. [varies]: the amount is asked for when it is ticked. [endsOn]: the last day it can fall due.
 * [automatic]: it records itself, though its payment is stored as "when I tick it": app versions without end dates would go on
 * recording after the last one. Only read and written together with the payment, in Records.kt.
 */
data class SubscriptionExtra(val isBill: Boolean? = null, val varies: Boolean? = null, val endsOn: LocalDate? = null, val automatic: Boolean? = null,
    override val detail: String? = null, override val subcategoryId: String? = null) : Subcategorised, java.io.Serializable

/** How often something repeats. */
enum class RepeatCycle(val label: String) {
    DAILY("Daily"), WEEKLY("Weekly"), FORTNIGHTLY("Every 2 weeks"), MONTHLY("Monthly"), QUARTERLY("Every 3 months"), SEMIANNUAL("Every 6 months"), YEARLY("Yearly");

    /** [anchorDay]: the chosen day of the month. A short month uses its last day without losing the choice. */
    fun next(after: LocalDate, anchorDay: Int): LocalDate = when (this) {
        DAILY -> after.plusDays(1)
        WEEKLY -> after.plusDays(7)
        FORTNIGHTLY -> after.plusDays(14)
        else -> after.withDayOfMonth(1).plusMonths(when (this) { QUARTERLY -> 3; SEMIANNUAL -> 6; YEARLY -> 12; else -> 1 })
            .let { it.withDayOfMonth(minOf(anchorDay, it.lengthOfMonth())) }
    }
}

/** How an account's shared bank QR looks: the same on every phone. The one with [ID] is from when all accounts had one look. The twin of `QRLook` in Swift. */
data class QrLookItem(
    /** A card design, `photo`, or null for the card's own. */
    val design: String? = null,
    val layout: String? = null,
    val hidesNumber: Boolean? = null,
    /** Of the photo, from 0 to 1. */
    val blur: Double? = null,
    /** Zoom, x and y of the part of the photo each layout shows. */
    val poster: List<Double>? = null,
    val card: List<Double>? = null,
    override val id: String = ID,
) : Record {
    companion object {
        val ID = stableId("qrLook")
        fun idOf(account: String) = stableId("qrLook ${account.uppercase()}")
    }
}

/** The user's own picture behind it: a JPEG in base64, small enough for one database row, which is read only under 2 MB. */
data class QrBackground(val photo: String, override val id: String = ID) : Record {
    companion object {
        val ID = stableId("qrPhoto")
        fun idOf(account: String) = stableId("qrPhoto ${account.uppercase()}")
    }
}
