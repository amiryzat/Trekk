package com.amiryzat.trekk.domain

import java.security.MessageDigest
import java.util.UUID
import kotlin.math.abs

/** The same name gives the same id on every phone, so a bill recorded by two phones is one record. Ids inside [name] are upper case. */
fun stableId(name: String): String {
    val b = MessageDigest.getInstance("SHA-256").digest(name.toByteArray())
    b[6] = (b[6].toInt() and 0x0F or 0x80).toByte()
    b[8] = (b[8].toInt() and 0x3F or 0x80).toByte()
    fun long(from: Int) = (from until from + 8).fold(0L) { all, i -> (all shl 8) or (b[i].toLong() and 0xFF) }
    return UUID(long(0), long(8)).toString()
}

/**
 * Port of CrossPhone.swift; change both. Two phones on one account can both log the same payment, or each log one
 * side of a transfer. Compares rows that just arrived with rows already here. Every phone reaches the same answer.
 */
object CrossPhone {
    const val duplicateReason = "Same payment logged by another phone"
    const val possibleReason = "Another phone logged the same amount. Add it only if it was a separate payment."
    private const val windowMs = 5 * 60_000L

    data class Result(val discard: List<String>, val review: List<String>, val pairs: List<Pair>)
    data class Pair(val keep: String, val remove: String, val outgoing: Transaction, val incoming: Transaction)

    private val order = compareBy<Transaction>({ it.createdAt }, { it.id })

    fun resolve(incoming: List<Transaction>, existing: List<Transaction>): Result {
        val discard = mutableListOf<String>()
        val review = mutableListOf<String>()
        val pairs = mutableListOf<Pair>()
        val used = mutableSetOf<String>()
        val here = existing.filter(::isAutomatic)
        val arrived = incoming.filter(::isAutomatic).sortedWith(order)
        val names = OwnTransfers.ownNames(existing + incoming)
        fun isMove(t: Transaction) = t.extra.groupId == null && OwnTransfers.isMove(t.type, t.method, t.detectedName, names)

        for (new in arrived) {
            fun other(old: Transaction, window: Long = windowMs) =
                old.id != new.id && old.loggedBy != new.loggedBy && old.id !in used && near(old, new, window)
            if (new.status == Status.NEEDS_REVIEW) {
                val old = here.find { new.rawText != null && it.rawText == new.rawText && other(it) } ?: continue
                used += old.id
                discard += if (old.status == Status.NEEDS_REVIEW) later(old, new).id else new.id
                continue
            }
            if (new.status != Status.CONFIRMED) continue
            // Each copy already dropped for this phone used up one of the rows here: a second real payment stays.
            val spent = (here + arrived).count {
                it.status == Status.DISCARDED && it.reviewReason == duplicateReason && it.loggedBy == new.loggedBy &&
                    it.amountSen == new.amountSen && it.accountId == new.accountId && near(it, new, windowMs)
            }
            val old = here.filter { it.status == Status.CONFIRMED && other(it) && samePayment(it, new, ::isMove) }
                .sortedBy { abs(it.occurredAt - new.occurredAt) }.drop(spent).firstOrNull()
            if (old != null) {
                used += old.id
                if (old.extra.groupId != null || new.extra.groupId != null) {
                    if (old.extra.groupId == null || new.extra.groupId == null) {
                        val copy = if (new.extra.groupId == null) new else old
                        if (clear(old, new)) discard += copy.id else review += copy.id
                    }
                } else if (old.type != new.type) discard += if (old.type == TransactionType.TRANSFER) new.id else old.id
                else if (old.amountSen != new.amountSen) discard += if (isHold(old)) old.id else new.id
                else if (clear(old, new)) discard += later(old, new).id
                else review += later(old, new).id
                continue
            }
            if (new.source != Source.NOTIFICATION || !isMove(new) || new.destinationId != null ||
                (new.type != TransactionType.EXPENSE && new.type != TransactionType.INCOME)) continue
            val opposite = if (new.type == TransactionType.EXPENSE) TransactionType.INCOME else TransactionType.EXPENSE
            val legs = here.filter {
                val (out, into) = if (new.type == TransactionType.EXPENSE) new to it else it to new
                it.status == Status.CONFIRMED && it.source == Source.NOTIFICATION && isMove(it) && OwnTransfers.fits(out.method, into.detectedName, names) &&
                    it.type == opposite && it.amountSen == new.amountSen && it.accountId != new.accountId && it.destinationId == null && it.payLaterPurchaseId == null &&
                    other(it, AlertPipeline.transferWindowMs)
            }
            if (legs.isEmpty()) continue
            val key = CategoryRules.merchantKey(new.detectedName)
            val leg = legs.singleOrNull() ?: legs.filter { key != null && CategoryRules.merchantKey(it.detectedName) == key }.singleOrNull()
            if (leg == null) { review += new.id; continue }
            used += leg.id
            val (first, second) = listOf(leg, new).sortedWith(order)
            val (out, into) = if (new.type == TransactionType.EXPENSE) new to leg else leg to new
            pairs += Pair(first.id, second.id, out, into)
        }
        return Result(discard, review, pairs)
    }

    private fun isAutomatic(t: Transaction) = (t.source == Source.NOTIFICATION || t.source == Source.WALLET) && t.loggedBy != null
    private fun near(a: Transaction, b: Transaction, window: Long) = abs(a.occurredAt - b.occurredAt) <= window
    /** The copy to drop. One the user linked to a plan's instalment stays, or that instalment would open again. */
    private fun later(a: Transaction, b: Transaction) = maxOf(a, b, compareBy<Transaction> { it.payLaterPurchaseId == null }.then(order))

    private fun samePayment(a: Transaction, b: Transaction, isMove: (Transaction) -> Boolean): Boolean {
        if (a.amountSen == null || b.amountSen == null) return false
        // One phone may have the amount on hold and the other the final price.
        if (a.amountSen != b.amountSen) return FuelHold.isFuel(a) && FuelHold.isFuel(b) && a.accountId == b.accountId && isHold(a) != isHold(b)
        if (a.type == b.type) return a.accountId == b.accountId && a.destinationId == b.destinationId
        val transfer = listOf(a, b).find { it.type == TransactionType.TRANSFER } ?: return false
        val leg = if (transfer === a) b else a
        return isMove(leg) && when (leg.type) {
            TransactionType.EXPENSE -> leg.accountId == transfer.accountId
            TransactionType.INCOME -> leg.accountId == transfer.destinationId
            else -> false
        }
    }

    private fun isHold(t: Transaction) = t.reviewReason != FuelHold.doneReason

    /** Wallet and a bank spell one shop differently, so the name only decides between two of the same kind. */
    private fun clear(a: Transaction, b: Transaction): Boolean {
        val x = CategoryRules.merchantKey(a.detectedName) ?: return true
        val y = CategoryRules.merchantKey(b.detectedName) ?: return true
        return a.source != b.source || x == y
    }
}
