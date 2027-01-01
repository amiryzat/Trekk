package com.amiryzat.trekk.domain

/** Merchants and notes written before, offered while the user fills in a transaction. They only ever fill the field they were picked for.
 *  Port of PastDetails.swift; change both. */
object PastDetails {
    const val limit = 5

    /** Newest first, each once, spelled as the last time. Only from the same kind of transaction: a transfer's payee is no shop. */
    fun list(transactions: Collection<Transaction>, type: TransactionType, field: (Transaction) -> String?): List<String> {
        fun kind(type: TransactionType?) = if (type == TransactionType.REFUND) TransactionType.EXPENSE else type
        return transactions.filter { it.status == Status.CONFIRMED && kind(it.type) == kind(type) }
            .sortedWith(compareByDescending<Transaction> { it.occurredAt }.thenByDescending { it.createdAt })
            .mapNotNull { field(it)?.trim()?.ifEmpty { null } }.distinctBy(CategoryRules::normalized)
    }

    /** The latest ones for an empty field. Otherwise names that start with what was typed, then a word that does, then any that contain it. */
    fun matches(typed: String, past: List<String>): List<String> {
        val text = typed.trim()
        if (text.isEmpty()) return past.take(limit)
        val query = CategoryRules.normalized(text)
        return past.filter { it != text }.mapNotNull {
            val name = CategoryRules.normalized(it)
            when { name.startsWith(query) -> 0; " $query" in name -> 1; query in name -> 2; else -> null }?.let { rank -> rank to it }
        }.sortedBy { it.first }.map { it.second }.take(limit)
    }

    /** Whether a note, as [CategoryRules.normalized] leaves it, stands in another as whole words. Very short ones say too little. */
    fun isPart(part: String, whole: String) = part.length >= 4 && " $part " in " $whole "
}
