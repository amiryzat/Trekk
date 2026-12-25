package com.amiryzat.trekk.domain

/** Payments logged by themselves since the user last looked, for the bar above the tabs. Port of LoggedNews.swift; change both. */
object LoggedNews {
    /** What the user has been told about: nothing from before [since], and none of [ids]. Kept on this phone only. */
    data class Seen(val since: Long, val ids: Set<String> = emptySet())

    private const val memoryMs = 7 * 86_400_000L

    /** By id and not only by time, because another phone's payment can arrive long after it was logged. */
    fun list(transactions: Collection<Transaction>, seen: Seen) = transactions.filter {
        it.status == Status.CONFIRMED && (it.source == Source.NOTIFICATION || it.source == Source.WALLET) && it.createdAt > seen.since && it.id !in seen.ids
    }

    /** [ids] are known now. After a week they are forgotten, together with everything as old as they are. */
    fun mark(ids: Collection<String>, transactions: Collection<Transaction>, seen: Seen, now: Long): Seen {
        val since = maxOf(seen.since, now - memoryMs)
        val known = seen.ids + ids
        return Seen(since, transactions.filter { it.id in known && it.createdAt > since }.mapTo(mutableSetOf()) { it.id })
    }

    fun title(count: Int) = if (count == 1) "Logged 1 new transaction" else "Logged $count new transactions"
}
