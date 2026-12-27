package com.amiryzat.trekk

import com.amiryzat.trekk.domain.NumberRoll
import org.junit.Assert.*
import org.junit.Test

class NumberRollTest {
    private fun still(text: String) = NumberRoll.still(text, (0..text.length).map { it.toFloat() })

    @Test fun endsOnTheNewNumberAlsoWhenInterrupted() {
        for ((a, b) in listOf("RM151.90" to "RM1,775.28", "-RM1,304.49" to "+RM3,165.04", "53% · 4 entries" to "8% · 1 entry")) {
            val roll = NumberRoll.of(still(a), still(b))!!
            assertEquals(a.length.toFloat(), roll.look(0f).width, 0f)
            assertEquals(still(b).pieces, roll.look(1f).pieces)
            assertEquals(still(a).pieces, NumberRoll.of(roll.look(0.3f), still(a))!!.look(1f).pieces)
        }
        assertNull(NumberRoll.of(still("RM ••••"), still("RM1.00")))
        assertNull(NumberRoll.of(still("RM1.00"), still("RM1.00")))
    }

    @Test fun turnsUpWhenItGrowsAndDownWhenItShrinks() {
        assertEquals(12f, NumberRoll.stop(8f, 2f, 1), 0f)
        assertEquals(-2f, NumberRoll.stop(2f, 8f, -1), 0f)
        assertEquals(5f, NumberRoll.stop(5f, 5f, 1), 0f)
        assertEquals(listOf(-130_440L), still("-RM1,304.4").values)
        // Below zero it goes by the digits: the 2 turns up to the 3, not down through 1 and 0.
        val wheel = NumberRoll.of(still("-RM220.00"), still("-RM300.00"))!!.look(0.1f).pieces.last { it.wheel != null }.wheel!!
        assertTrue("$wheel", wheel > 2f && wheel < 3f)
    }
}
