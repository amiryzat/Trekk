package com.amiryzat.trekk

import com.amiryzat.trekk.domain.RingMath
import org.junit.Assert.*
import org.junit.Test

class RingMathTest {
    @Test fun aFingerIsOnThePartItTouches() {
        val amounts = listOf(50L, 25L, 25L) // the right half, then the lower left and the upper left quarter
        assertEquals(listOf(0, 0, 1, 2), listOf(0.8 to 0.0, 0.01 to 0.8, -0.5 to 0.6, -0.01 to -0.8).map { (x, y) -> RingMath.part(x, y, amounts) })
        assertNull(RingMath.part(0.2, 0.2, amounts))
        assertNull(RingMath.part(1.0, 1.0, amounts))
        assertNull(RingMath.part(0.8, 0.0, emptyList()))
    }

    @Test fun coloursOnWhiteStayAsTheyAreWhenTheyCan() {
        assertEquals(0x7C3AED, RingMath.onWhite(0x7C3AED))
        assertNotEquals(0xFACC15, RingMath.onWhite(0xFACC15))
        assertEquals(0, RingMath.onWhite(0))
    }
}
