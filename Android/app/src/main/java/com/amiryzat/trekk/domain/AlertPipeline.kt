package com.amiryzat.trekk.domain

import kotlin.math.abs

data class Alert(val title: String, val body: String, val occurredAt: Long)

sealed interface Outcome {
    data object Ignore : Outcome
    /** For the user to look at, or put away when the reason is one of [AlertNoise]. */
    data class Review(val reason: String) : Outcome
    /** [merchant] is as the bank wrote it. */
    data class Log(val type: TransactionType, val amountSen: Long, val merchant: String?, val method: PaymentMethod?, val pick: CategoryPick?) : Outcome
    /** The other half of a move between the user's own accounts: [existing] becomes this transfer. */
    data class Pair(val existing: Transaction, val transfer: Transaction) : Outcome
}

/** Decides what one notification means. Plain Kotlin with no Android types; the store only applies the answer. */
object AlertPipeline {
    const val transferWindowMs = 10 * 60_000L

    /** Nothing about an OTP message may be stored, not even that it arrived. */
    fun isOtp(alert: Alert) = NotificationFilter.isOtp("${alert.title}\n${alert.body}")

    fun decide(alert: Alert, appLabel: String, account: Account, transactions: List<Transaction>, categories: List<Category>): Outcome {
        val full = "${alert.title}\n${alert.body}"
        if (isOtp(alert)) return Outcome.Ignore
        if (FuelHold.isSetel(appLabel)) return if (FuelHold.charged(full) != null) Outcome.Review(FuelHold.waitingReason) else Outcome.Ignore
        val provider = Provider.fromAppName(appLabel) ?: account.provider
        // Body first, so an amount or name in the title can't be mistaken for the payment's.
        val parsed = NotificationParser.parse(provider, alert.body).let {
            if (it == ParseResult.Unrecognised) NotificationParser.parse(provider, full) else it
        }
        return when (parsed) {
            ParseResult.Skip -> Outcome.Ignore
            ParseResult.Unrecognised -> when (val noise = AlertNoise.reason(full, transactions)) {
                AlertNoise.noAmount -> Outcome.Ignore // no payment alert comes without one, so it isn't kept either
                else -> Outcome.Review(noise ?: "Unrecognised ${provider.label} notification")
            }
            is ParseResult.Parsed -> match(parsed, alert.occurredAt, account.id, transactions) ?: Outcome.Log(
                parsed.type, parsed.amountSen, parsed.merchant, parsed.method,
                suggestCategory(parsed.merchant, transactions, categories, parsed.type))
        }
    }

    /** Port of TransferMatching.swift: opposite bank-transfer alerts, same amount, two owned accounts, within 10 minutes. */
    private fun match(p: ParseResult.Parsed, at: Long, accountId: String, transactions: List<Transaction>): Outcome? {
        val names = OwnTransfers.ownNames(transactions)
        if (!OwnTransfers.isMove(p.type, p.method, p.merchant, names)) return null
        val opposite = if (p.type == TransactionType.EXPENSE) TransactionType.INCOME else TransactionType.EXPENSE
        val candidates = transactions.filter {
            it.status == Status.CONFIRMED && it.extra.groupId == null && it.source == Source.NOTIFICATION && OwnTransfers.isMove(it.type, it.method, it.detectedName, names) &&
                (if (p.type == TransactionType.EXPENSE) OwnTransfers.fits(p.method, it.detectedName, names) else OwnTransfers.fits(it.method, p.merchant, names)) &&
                it.type == opposite && it.amountSen == p.amountSen && it.accountId != accountId && it.payLaterPurchaseId == null &&
                abs(it.occurredAt - at) <= transferWindowMs
        }
        if (candidates.isEmpty()) return null
        val key = CategoryRules.merchantKey(p.merchant)
        val existing = candidates.singleOrNull()
            ?: candidates.filter { key != null && CategoryRules.merchantKey(it.detectedName) == key }.singleOrNull()
            ?: return Outcome.Review("Ambiguous internal transfer match")
        val outgoing = p.type == TransactionType.EXPENSE
        return Outcome.Pair(existing, existing.copy(
            type = TransactionType.TRANSFER,
            occurredAt = if (outgoing) at else existing.occurredAt,
            accountId = if (outgoing) accountId else existing.accountId,
            destinationId = if (outgoing) existing.accountId else accountId,
            merchant = if (outgoing) p.merchant else existing.merchant,
            extra = if (outgoing) existing.extra.copy(detected = null, renamed = null) else existing.extra,
            method = PaymentMethod.BANK_TRANSFER, autoCategory = null).with(null))
    }

    /** The category last confirmed for this shop, also its subcategory, then keyword rules, then Other. The rules only know main categories: a name isn't enough for more. */
    fun suggestCategory(merchant: String?, transactions: List<Transaction>, categories: List<Category>, type: TransactionType = TransactionType.EXPENSE): CategoryPick? {
        val key = CategoryRules.merchantKey(merchant) ?: return null
        val byId = categories.associateBy { it.id }
        val asked = mutableMapOf<String, Boolean>()
        fun isSame(name: String?) = name != null && asked.getOrPut(name) { CategoryRules.merchantKey(name) == key }
        val keyword = CategoryRules.categoryName(merchant)
        val subscriptions = CategoryRules.categoryKey("Subscriptions")
        transactions.filter { it.status == Status.CONFIRMED && it.autoCategory != true && it.categoryId in byId && (isSame(it.merchant) || isSame(it.extra.detected)) }
            .sortedWith(compareByDescending<Transaction> { it.updatedAt }.thenByDescending { it.createdAt })
            // Older automatic logs on the iPhone only ever assigned Subscriptions, and didn't record that it was automatic.
            .firstOrNull { !(it.autoCategory == null && (it.source == Source.NOTIFICATION || it.source == Source.WALLET) && keyword == "Subscriptions" &&
                CategoryRules.categoryKey(byId.getValue(it.categoryId!!).name) == subscriptions) }
            ?.let { t -> val category = byId.getValue(t.categoryId!!); return CategoryPick(category, category.subcategory(t.extra)?.takeIf { it.isOffered }) }
        // Who paid says nothing about what money in is for.
        return ((if (type == TransactionType.INCOME) listOf("Income", "Salary") else listOfNotNull(keyword)) + CategoryRules.other).firstNotNullOfOrNull { name ->
            categories.filter { CategoryRules.categoryKey(it.name) == CategoryRules.categoryKey(name) }.minWithOrNull(CategoryRules.preferred)?.let { CategoryPick(it) } }
    }
}
