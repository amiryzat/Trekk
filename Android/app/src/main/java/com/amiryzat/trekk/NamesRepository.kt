package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*

// What a payment's merchant or person is called: the user's own name for it, else what SmartName makes of the detected one.
// Rows follow by themselves ([tidyNames]) until the user names one. The same rules as NamesRepository.swift; change both.

val LearnedNameType = ItemType<LearnedName>("name", { put("original", it.original); put("name", it.name) }, { id -> LearnedName(id, getString("original"), getString("name")) })

val Book.learnedNames get() = items(LearnedNameType)
fun Book.displayName(detected: String): String = item(LearnedNameType, LearnedName.id(detected))?.name ?: SmartName.display(detected)

/** The row with the name of a payment that a bank or a file named. */
fun Book.named(t: Transaction, detected: String?): Transaction =
    detected.clean().let { t.copy(merchant = it?.let(::displayName), extra = t.extra.copy(detected = it ?: t.extra.detected)) }

/** Two halves became one transfer, which carries the name of the outgoing one. */
fun Book.takeName(of: Transaction, t: Transaction): Transaction = t.copy(merchant = if (of.extra.renamed == true) of.merchant else of.detectedName?.let(::displayName),
    extra = t.extra.copy(detected = of.detectedName, renamed = of.extra.renamed))

/**
 * The row, still with its old name, with the name the user gives it. For a detected one Trekk remembers it for the next payments
 * too, unless it isn't [learning]. True when [tidyNames] has other rows to rename once this one is saved.
 */
fun Edit.renamed(t: Transaction, to: String?, learning: Boolean = true): Pair<Transaction, Boolean> {
    val name = to.clean()
    if (name == t.merchant) return t to false
    val detected = t.extra.detected
        ?: return t.copy(merchant = name, extra = if (t.source in setOf(Source.NOTIFICATION, Source.WALLET, Source.CSV)) t.extra.copy(renamed = true) else t.extra) to false
    val follows = learning && name == SmartName.display(detected)
    return t.copy(merchant = name, extra = t.extra.copy(renamed = if (follows) null else true)) to (learning && name != null && learn(name, detected))
}

/** From the list of learned names. */
fun Edit.changeLearnedName(learned: LearnedName, to: String) {
    if (learn(to.clean() ?: throw Problem("Enter a name."), learned.original)) tidyNames()
}

/** Rows that followed these get Trekk's own name again. Those the user named stay. */
fun Edit.forgetLearnedNames(ids: Collection<String>) {
    for (id in ids) if (id in book[Kinds.items]) remove(Kinds.items, id)
    tidyNames()
}

private fun Edit.learn(name: String, detected: String): Boolean {
    val id = LearnedName.id(detected)
    val old = book.item(LearnedNameType, id)
    if (old?.name == name) return false
    if (name == SmartName.display(detected)) { if (old != null) remove(Kinds.items, id); return old != null }
    saveItem(LearnedNameType, LearnedName(id, detected, name))
    // Rows the user gave the old name themselves move along: it is the same name, changed.
    if (old != null) for (t in book.transactions) if (t.merchant == old.name && t.extra.renamed == true && t.extra.detected?.let(LearnedName::id) == id)
        put(Kinds.transactions, t.copy(merchant = name, updatedAt = now))
    return true
}

/**
 * Gives every detected row that the user hasn't named the name it should have now. Every phone works this out for itself,
 * so it is saved without an upload and without counting as an edit.
 */
fun Edit.tidyNames() {
    val learned = book.learnedNames.associate { it.id to it.name }
    val names = mutableMapOf<String, String>()
    val rows = book.transactions
    // Rows from before Trekk kept the detected name (Android 0.13.0). Unless it is surely the bank's text, it is the user's.
    fun isAutomatic(t: Transaction) = t.source == Source.NOTIFICATION || t.source == Source.WALLET
    fun isUntouched(t: Transaction) = isAutomatic(t) && (t.updatedAt == t.createdAt || t.autoCategory == true)
    fun isOlder(t: Transaction) = t.merchant != null && t.source != Source.MANUAL && t.extra.detected == null && t.extra.renamed != true
    val surely = rows.filter { isOlder(it) && isUntouched(it) }.mapTo(mutableSetOf()) { it.merchant }
    for (t in rows) {
        var row = t
        if (isOlder(t) && (isUntouched(t) || SmartName.looksDetected(t.merchant!!) || (isAutomatic(t) && t.merchant in surely))) row = t.copy(extra = t.extra.copy(detected = t.merchant))
        val detected = row.extra.detected
        if (detected != null && row.extra.renamed != true) row = row.copy(merchant = names.getOrPut(detected) { learned[LearnedName.id(detected)] ?: SmartName.display(detected) })
        if (row != t) putQuietly(Kinds.transactions, row)
    }
}
