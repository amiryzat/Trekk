package com.amiryzat.trekk.domain

import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId

enum class TransactionType(val label: String) { EXPENSE("Expense"), INCOME("Income"), TRANSFER("Transfer"), REFUND("Refund") }
enum class Source { MANUAL, NOTIFICATION }
enum class Status { CONFIRMED, NEEDS_REVIEW, DISCARDED }
enum class PaymentMethod(val label: String) { CARD("Card"), QR("QR"), BANK_TRANSFER("Bank transfer") }

enum class Provider(val label: String) {
    RYT("Ryt Bank"), GXBANK("GXBank"), TNG("Touch 'n Go"), MAYBANK("Maybank"), CASH("Cash"), OTHER("Other");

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
                else -> null
            }
        }
    }
}

data class Account(val id: String, val name: String, val provider: Provider, val startingSen: Long, val createdAt: Long)
data class Category(val id: String, val name: String)

/** A bank app the user linked. Only these apps' notifications are ever read. */
data class LinkedApp(val packageName: String, val label: String, val accountId: String, val linkedAt: Long, val lastAlertAt: Long?)

/** Review items may miss type, amount and so on; confirmed rows have type, amount, date and account. Times are epoch ms. */
data class Transaction(
    val id: String,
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
    val autoCategory: Boolean = false,
    val createdAt: Long,
    val updatedAt: Long,
)

/** Months and days use Kuala Lumpur time, whatever the phone is set to. */
object Ledger {
    val zone: ZoneId = ZoneId.of("Asia/Kuala_Lumpur")
    fun day(ms: Long): LocalDate = Instant.ofEpochMilli(ms).atZone(zone).toLocalDate()

    /** Spending (expenses minus refunds) and income. Transfers are neither. */
    fun totals(transactions: List<Transaction>, month: YearMonth): Pair<Long, Long> {
        var spending = 0L
        var income = 0L
        for (t in transactions) {
            if (t.status != Status.CONFIRMED || YearMonth.from(day(t.occurredAt)) != month) continue
            val sen = t.amountSen ?: continue
            when (t.type) {
                TransactionType.EXPENSE -> spending += sen
                TransactionType.REFUND -> spending -= sen
                TransactionType.INCOME -> income += sen
                TransactionType.TRANSFER, null -> {}
            }
        }
        return spending to income
    }

    fun balanceSen(account: Account, transactions: List<Transaction>): Long {
        var balance = account.startingSen
        for (t in transactions) {
            if (t.status != Status.CONFIRMED) continue
            val sen = t.amountSen ?: continue
            if (t.accountId == account.id) when (t.type) {
                TransactionType.EXPENSE, TransactionType.TRANSFER -> balance -= sen
                TransactionType.INCOME, TransactionType.REFUND -> balance += sen
                null -> {}
            } else if (t.destinationId == account.id && t.type == TransactionType.TRANSFER) balance += sen
        }
        return balance
    }

    /** What stops a transaction from being confirmed, or null. Any date is allowed. */
    fun problem(t: Transaction): String? = when {
        t.type == null -> "Choose a type."
        t.amountSen == null || t.amountSen <= 0 -> "Enter an amount above RM0.00."
        t.amountSen > Money.maxSen -> "Amount is too large."
        t.type == TransactionType.TRANSFER && t.destinationId == null -> "Choose the account the money went to."
        t.type == TransactionType.TRANSFER && t.destinationId == t.accountId -> "A transfer needs two different accounts."
        t.type == TransactionType.TRANSFER && t.categoryId != null -> "Transfers have no category."
        t.type != TransactionType.TRANSFER && t.destinationId != null -> "Only transfers have a second account."
        else -> null
    }
}
