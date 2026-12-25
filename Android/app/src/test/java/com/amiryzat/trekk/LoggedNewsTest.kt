package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** The same cases as LoggedNewsTests.swift. All data is synthetic. */
class LoggedNewsTest {
    private val day = 86_400_000L
    private fun row(id: String, createdAt: Long, source: Source = Source.NOTIFICATION, status: Status = Status.CONFIRMED) =
        Transaction(id, TransactionType.EXPENSE, 100, createdAt, "bank", source = source, status = status, createdAt = createdAt, updatedAt = createdAt)
    private fun new(rows: List<Transaction>, seen: LoggedNews.Seen) = LoggedNews.list(rows, seen).map { it.id }

    @Test fun onlyWhatWasLoggedByItselfSinceThen() {
        val rows = listOf(row("old", 5), row("alert", 11), row("pay", 12, Source.WALLET), row("typed", 13, Source.MANUAL), row("file", 14, Source.CSV),
            row("unread", 15, status = Status.NEEDS_REVIEW), row("gone", 16, status = Status.DISCARDED))
        assertEquals(listOf("alert", "pay"), new(rows, LoggedNews.Seen(10)))
    }

    @Test fun aLatePaymentFromAnotherPhoneIsStillNew() {
        val first = listOf(row("here", 20 * day))
        val seen = LoggedNews.mark(listOf("here"), first, LoggedNews.Seen(10 * day), 20 * day + 5)
        assertEquals(emptyList<String>(), new(first, seen))
        assertEquals(listOf("there"), new(first + row("there", 20 * day - 1000), seen)) // logged earlier, synced later
    }

    @Test fun forgetsAfterAWeekWithoutShowingItAgain() {
        val rows = listOf(row("old", 20 * day), row("recent", 26 * day))
        val seen = LoggedNews.mark(listOf("old", "recent"), rows, LoggedNews.Seen(10 * day), 28 * day)
        assertEquals(LoggedNews.Seen(21 * day, setOf("recent")), seen)
        assertEquals(emptyList<String>(), new(rows, seen))
    }

    @Test fun countsInWords() {
        assertEquals("Logged 1 new transaction", LoggedNews.title(1))
        assertEquals("Logged 2 new transactions", LoggedNews.title(2))
    }
}
