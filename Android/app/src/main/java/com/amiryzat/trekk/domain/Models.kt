package com.amiryzat.trekk.domain

import java.time.LocalDate

// The same cases as the iPhone app. In the cloud they are written its way: NEEDS_REVIEW is "needsReview".
enum class TransactionType(val label: String) {
    EXPENSE("Expense"), INCOME("Income"), TRANSFER("Transfer"), REFUND("Refund"),
    /** Records of "Adjust balance". */
    BALANCE_INCREASE("Balance adjustment"), BALANCE_DECREASE("Balance adjustment");

    /** What the field for the other side of a payment is called. */
    val merchantTitle get() = if (this == INCOME) "Received from (optional)" else "Merchant (optional)"
    val isAdjustment get() = this == BALANCE_INCREASE || this == BALANCE_DECREASE
}
enum class Source { MANUAL, NOTIFICATION, WALLET, RECEIPT, SCREENSHOT, CSV }
enum class Status { CONFIRMED, NEEDS_REVIEW, DISCARDED }
/** [symbol]: its icon everywhere, under the iPhone's name for it. */
enum class PaymentMethod(val label: String, val symbol: String) {
    CARD("Card", "creditcard"), QR("QR", "qrcode"), BANK_TRANSFER("Bank transfer", "building.columns"), DEBIT_CARD("Debit card", "creditcard.fill"),
    MOBILE_PAYMENT("Mobile payment", "iphone"), WEB_PAYMENT("Web payment", "globe"), VOUCHER("Voucher", "ticket")
}

val Enum<*>.wire: String get() = name.lowercase().split("_").reduce { all, part -> all + part.replaceFirstChar(Char::uppercase) }
inline fun <reified T : Enum<T>> fromWire(text: String?): T? = enumValues<T>().find { it.wire == text }

enum class Provider(val label: String) {
    MAYBANK("Maybank"), GXBANK("GXBank"), RYT("Ryt Bank"), TNG("Touch 'n Go"), BANK_ISLAM("Bank Islam"), AEON("AEON Bank"), CASH("Cash"),
    CREDIT_CARD("Credit Card"), PAYLATER("PayLater"), OTHER("Other");

    companion object {
        /** From the app's name on the phone. Whole words for "mae", so "Maestro" isn't Maybank. */
        fun fromAppName(name: String): Provider? {
            val words = CategoryRules.normalized(name).split(" ")
            val joined = words.joinToString("")
            return when {
                "ryt" in words || "rytbank" in joined -> RYT
                "gxbank" in joined -> GXBANK
                "tng" in words || "touchngo" in joined -> TNG
                "mae" in words || "maybank" in joined || "maybank2u" in joined -> MAYBANK
                "bankislam" in joined || "bimb" in words -> BANK_ISLAM
                "aeonbank" in joined -> AEON
                else -> null
            }
        }

        /** For an account's name in a file. Only a bank's plain name: "Maybank Savings" could be another account. */
        fun named(name: String): Provider? = when (name.lowercase().filter(Char::isLetterOrDigit)) {
            "ryt", "rytbank" -> RYT
            "gx", "gxbank" -> GXBANK
            "tng", "tngewallet", "touchngo", "touchngoewallet" -> TNG
            "mae", "maybank", "maybank2u" -> MAYBANK
            "bimb", "bankislam" -> BANK_ISLAM
            "aeonbank" -> AEON
            else -> entries.find { it.label.equals(name, ignoreCase = true) }
        }
    }
}

/** Records are kept by id. */
interface Record : java.io.Serializable { val id: String }

/** [baselineAt]: when the balance was last set directly. Only what was recorded from then on counts towards it. */
data class Account(override val id: String, val name: String, val provider: Provider, val startingSen: Long, val createdAt: Long,
    val baselineAt: Long? = null, val updatedAt: Long = createdAt, val extra: AccountExtra = AccountExtra()) : Record

/** "tag" means the icon follows the name. */
data class Category(override val id: String, val name: String, val createdAt: Long = 0, val symbolName: String = "tag",
    val colorHex: Int = defaultColor, val updatedAt: Long = createdAt, val extra: CategoryExtra = CategoryExtra()) : Record {
    val symbol get() = if (symbolName == "tag") CategoryRules.suggestedSymbol(name) else symbolName
    /** [defaultColor] is stored when nobody chose one, so it follows the name too. */
    val color get() = if (colorHex == defaultColor) CategoryRules.suggestedColor(name) else colorHex
    /** Every row of a list asks for them, so they are worked out once. See `workedOut` in Subcategory.kt. */
    val subcategories by lazy { workedOut }
    companion object { const val defaultColor = 0xE8742E }
}

data class Budget(override val id: String, val categoryId: String?, val limitSen: Long, val createdAt: Long, val updatedAt: Long, val extra: BudgetExtra = BudgetExtra()) : Record

data class SavingsGoal(override val id: String, val name: String, val targetSen: Long, val savedSen: Long, val createdAt: Long, val updatedAt: Long,
    val extra: GoalExtra = GoalExtra()) : Record

data class RecurringItem(override val id: String, val type: TransactionType, val amountSen: Long, val accountId: String, val categoryId: String?,
    val merchant: String?, val note: String?, val dayOfMonth: Int, val nextDue: LocalDate, val isActive: Boolean,
    val createdAt: Long, val updatedAt: Long, val extra: RecurringExtra = RecurringExtra()) : Record

/** The user's own name and picture (Base64 JPEG, square). One per person, so the id is the same on every phone. */
data class Profile(val username: String?, val picture: String?, val createdAt: Long, val updatedAt: Long = createdAt, override val id: String = Profile.id) : Record {
    companion object { val id = stableId("profile") }
}

/**
 * A small record of its own: a template, debt, split, asset and so on. All kinds share one synced table.
 * [data] is the kind's JSON. Screens use Book.items and never this.
 */
data class Item(override val id: String, val kind: String, val data: String, val createdAt: Long, val updatedAt: Long) : Record

/** Cash buffer, essential spending, repayment budget. */
data class MoneySetting(override val id: String, val name: String, val sen: Long, val updatedAt: Long) : Record {
    companion object {
        const val buffer = "trekk.cashBufferSen"
        const val essential = "trekk.essentialMonthlySen"
        const val repayment = "trekk.repaymentBudgetSen"
        fun id(name: String) = stableId("setting|$name")
    }
}

/** A bank app the user linked. Only these apps' notifications are ever read. */
data class LinkedApp(val packageName: String, val label: String, val accountId: String, val linkedAt: Long, val lastAlertAt: Long?)

/** Which bill of which subscription an expense paid. */
data class SubscriptionLink(val subscriptionId: String, val date: LocalDate, val previousPaymentId: String?, val automatic: Boolean = false)

/** Review items may miss type, amount and so on; confirmed rows have type, amount, date and account. Times are epoch ms. */
data class Transaction(
    override val id: String,
    val type: TransactionType?,
    val amountSen: Long?,
    val occurredAt: Long,
    val accountId: String,
    val destinationId: String? = null,
    val categoryId: String? = null,
    val merchant: String? = null,
    val note: String? = null,
    val source: Source = Source.MANUAL,
    val status: Status = Status.CONFIRMED,
    val method: PaymentMethod? = null,
    val rawText: String? = null,
    val reviewReason: String? = null,
    /** True when Trekk picked the category. Null on rows from before that was recorded, and without a category. */
    val autoCategory: Boolean? = null,
    val createdAt: Long,
    val updatedAt: Long,
    /** The expense a refund belongs to. */
    val linkedId: String? = null,
    /** The phone that logged it automatically. */
    val loggedBy: String? = null,
    val providerReference: String? = null,
    val csvMetadata: String? = null,
    val csvImportKey: String? = null,
    val subscription: SubscriptionLink? = null,
    /** A PayLater repayment made for one plan and, when ticked in Bills, one instalment. */
    val payLaterPurchaseId: String? = null,
    val payLaterInstalment: Int? = null,
    val extra: TransactionExtra = TransactionExtra(),
) : Record {
    /** Counts in totals: confirmed, and not left out by the user. */
    val counts get() = status == Status.CONFIRMED && extra.leftOut != true

    /** Only what the user kept: the note and the merchant. The category stands in when there is neither. Ported from `rowTitle` in Models.swift; change both. */
    fun title(categoryName: String?): String {
        if (type?.isAdjustment == true) return "Balance adjustment"
        fun filled(vararg texts: String?) = texts.mapNotNull { it?.trim() }.filter { it.isNotEmpty() }
        return filled(note, merchant).joinToString(" - ").ifEmpty { filled(categoryName).firstOrNull() ?: type?.label ?: "Transaction" }
    }
}


/** The saved card arrangement, with unplaced accounts following in name order. */
val Iterable<Account>.inOrder: List<Account>
    get() = sortedWith(compareBy({ it.extra.order ?: Int.MAX_VALUE }, { it.name.lowercase() }, { it.id }))
