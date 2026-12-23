package com.amiryzat.trekk.domain

import java.util.Locale

/** One time something was bought. [unitSen]: for one piece, rounded to the nearest sen. */
data class ItemPurchase(val unitSen: Long, val quantity: Int, val at: Long, val shop: String?)

/** Everything recorded about one thing the user buys, newest first. Never empty. [name]: as written the last time. */
data class ItemPrice(val key: String, val name: String, val purchases: List<ItemPurchase>) {
    val last get() = purchases.first()
    /** The latest one, when several had the same price. */
    val lowest get() = purchases.minBy { it.unitSen }
    val highest get() = purchases.maxBy { it.unitSen }
}

/** Port of ItemPrices.swift; change both. */
object ItemPrices {
    /** By name. Discounts and refunds aren't prices. */
    fun list(transactions: List<Transaction>): List<ItemPrice> {
        val items = sortedMapOf<String, Pair<String, MutableList<ItemPurchase>>>()
        for (t in transactions.filter { it.status == Status.CONFIRMED && it.type == TransactionType.EXPENSE && it.extra.items != null }
            .sortedWith(compareByDescending<Transaction> { it.occurredAt }.thenByDescending { it.createdAt })) {
            for (line in t.extra.items.orEmpty()) {
                val name = line.name.trim()
                if (line.amountSen <= 0 || name.isEmpty()) continue
                val quantity = (line.quantity ?: 1).coerceAtLeast(1)
                items.getOrPut(name.lowercase(Locale.ROOT)) { name to mutableListOf() }.second += ItemPurchase((line.amountSen + quantity / 2) / quantity, quantity, t.occurredAt, t.merchant)
            }
        }
        return items.map { (key, item) -> ItemPrice(key, item.first, item.second) }
    }
}
