package com.amiryzat.trekk

import com.amiryzat.trekk.domain.ChartDrawing
import org.junit.Assert.*
import org.junit.Test

class ChartDrawingTest {
    @Test fun startsEmptyEndsWholeAndNeverGoesBack() {
        for (count in listOf(1, 2, 31)) for (i in 0 until count) {
            val steps = (0..100).map { ChartDrawing.bar(i, count, it / 100f) }
            assertEquals(0f, steps.first(), 0f); assertEquals(1f, steps.last(), 0f)
            assertTrue(steps.zipWithNext().all { (a, b) -> a <= b })
        }
        assertTrue(ChartDrawing.bar(0, 31, 0.3f) > ChartDrawing.bar(20, 31, 0.3f))
        assertEquals(0f, ChartDrawing.line(0f), 0f); assertEquals(1f, ChartDrawing.line(1f), 0f)
        assertEquals(0f, ChartDrawing.dot(0.75f), 0f); assertEquals(1f, ChartDrawing.dot(1f), 0f)
    }
}
