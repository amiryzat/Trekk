package com.amiryzat.trekk

import com.amiryzat.trekk.domain.Account
import com.amiryzat.trekk.domain.AccountExtra
import com.amiryzat.trekk.domain.Provider
import com.amiryzat.trekk.ui.DeckMath
import com.amiryzat.trekk.ui.pageAt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same cases as PagerMathTests on the iPhone. All data here is synthetic. */
class AccountCardsTest {
    @Test fun catchingNeverMovesTheCards() {
        for (shown in listOf(-0.2f, -0.05f, 0f, 0.1f)) assertEquals(shown, DeckMath.give(DeckMath.pull(shown)), 0.0001f)
        // Caught half way from that side: not an edge pull.
        assertFalse(DeckMath.pullsEdge(-0.5f, -0.5f, false))
        assertEquals(-0.5f, DeckMath.held(-0.5f, -0.5f))
        // At rest, or in the last tiny overshoot, a pull there does move the edge.
        assertTrue(DeckMath.pullsEdge(-0.3f, 0f, false))
        assertTrue(DeckMath.pullsEdge(-0.3f, -0.003f, false))
        // Several quick taps: more than one card behind.
        assertEquals(-1.3f, DeckMath.held(-1.3f, -1.3f))
        assertEquals(-1f, DeckMath.held(-1.6f, -0.2f))
    }

    @Test fun aSwipeMovesOneCardOrNone() {
        assertEquals(1, DeckMath.step(0f, 0f, 0.5f))
        assertEquals(-1, DeckMath.step(0f, 0f, -0.5f))
        assertEquals(1, DeckMath.step(0f, 0.2f, 0.9f))
        assertEquals(-1, DeckMath.step(0f, -0.2f, -0.9f))
        assertEquals(0, DeckMath.step(0f, 0.08f, 0.1f))
        // Pulled far, then flicked back.
        assertEquals(0, DeckMath.step(0f, 0.4f, -0.8f))
        // A second swipe while the first is still settling.
        assertEquals(1, DeckMath.step(-0.6f, -0.05f, 1.1f))
    }

    @Test fun theCardStillLeavingIsDrawn() {
        assertEquals(1, DeckMath.first(2, 0f))
        assertEquals(1, DeckMath.first(2, -0.4f))
        assertEquals(0, DeckMath.first(2, -1.6f))
    }

    @Test fun nothingIsDrawnBehindTheLastPageOrBeforeTheFirst() {
        // Six accounts and the Manage page, at rest.
        fun drawn(page: Int, count: Int = 7, drag: Float = 0f) = DeckMath.slots(page, DeckMath.first(page, drag), minOf(count - 1, 2), count)
        assertEquals(0..3, drawn(0))
        assertEquals(2..6, drawn(3))
        assertEquals(4..6, drawn(5)) // the last account: only the Manage page behind it
        assertEquals(5..6, drawn(6))
        // Pulled past either end, and one account only.
        assertEquals(0..3, drawn(0, drag = -0.3f))
        assertEquals(5..6, drawn(6, drag = 0.3f))
        assertEquals(0..1, drawn(0, count = 2))
        assertEquals(0..1, drawn(1, count = 2))
    }

    @Test fun theMiddleOfEveryDotIsItsOwnPage() {
        for (count in listOf(2, 5, 13)) for (current in 0..<count) for (page in 0..<count) {
            // Dots 6 wide, the active one 18, the plus 13, gaps of 7.
            val start = page * 13 + if (page > current) 12 else 0
            val width = if (page == count - 1) 13 else if (page == current) 18 else 6
            assertEquals(page, pageAt(start + width / 2f, current, count))
        }
        assertEquals(0, pageAt(-30f, 2, 5))
        assertEquals(4, pageAt(300f, 2, 5))
    }

    @Test fun availableFundsAreWhatCanBeSpent() {
        fun account(id: String, provider: Provider, sen: Long, extra: AccountExtra = AccountExtra()) =
            Account(id, id, provider, sen, createdAt = 0, extra = extra)
        val all = listOf(account("Test Bank", Provider.RYT, 10_000), account("Test Cash", Provider.CASH, -500),
            account("Test Card", Provider.CREDIT_CARD, -70_000), account("Test Child", Provider.OTHER, 9_000, AccountExtra(leftOutOfNetWorth = true)))
        assertEquals(9_500L, Book(mapOf(Kinds.accounts to all.associateBy { it.id })).availableSen)
    }
}
