package com.amiryzat.trekk.domain

import com.amiryzat.trekk.*
import java.time.LocalDate

/** Port of TransactionFilter.swift: what the Transactions tab shows. Saved ones have a name. Both dates are included. */
data class TransactionFilter(override val id: String = newId(), val name: String = "", val query: String? = null, val type: TransactionType? = null, val categoryId: String? = null,
    val accountId: String? = null, val from: LocalDate? = null, val to: LocalDate? = null) : Record {
    /** Whether type, category or account leaves anything out. Search and dates have their own controls. */
    val isOn get() = type != null || categoryId != null || accountId != null

    /** Only type, category and account; Ledger.filter does the search and the dates. */
    fun matches(t: Transaction) = (type == null || t.type == type) && (categoryId == null || t.categoryId == categoryId) &&
        (accountId == null || t.accountId == accountId || t.destinationId == accountId)

    /** "Expense · Food · Synthetic Bank". The search and dates come last. */
    fun summary(book: Book) = listOfNotNull(type?.label, book.category(categoryId)?.name, book.account(accountId)?.name, query?.let { "“$it”" },
        from?.let { from -> if (to == null || to == from) from.short else "${from.short} – ${to.short}" }).joinToString(" · ")

    /** A deleted account or category leaves nothing to filter by. */
    fun known(book: Book) = copy(categoryId = categoryId?.takeIf { book.category(it) != null }, accountId = accountId?.takeIf { book.account(it) != null })

    companion object {
        /** The types to choose from. Balance adjustments aren't payments. */
        val types = listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER, TransactionType.REFUND)
    }
}

val FilterType = ItemType<TransactionFilter>("filter", {
    put("name", it.name); putOpt("query", it.query); putOpt("type", it.type?.wire); putId("categoryID", it.categoryId); putId("accountID", it.accountId)
    putDay("from", it.from); putDay("to", it.to)
}, { id -> TransactionFilter(id, getString("name"), text("query"), text("type")?.let { fromWire<TransactionType>(it)!! }, id("categoryID"), id("accountID"), appleDay("from"), appleDay("to")) })

/** The same payment again, as typed in now: nothing of where it came from or what it was linked to. */
fun Transaction.duplicate(now: Long) = Transaction(newId(), type, amountSen, now, accountId, destinationId, categoryId, merchant, note, method = method, createdAt = now, updatedAt = now,
    // Left out because it was a debt; the copy isn't one.
    extra = extra.copy(leftOut = extra.leftOut.takeIf { extra.debtId == null }, debtId = null, splitId = null, matchedPayment = null))
