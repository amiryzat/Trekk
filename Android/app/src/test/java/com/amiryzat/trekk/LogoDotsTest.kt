package com.amiryzat.trekk

import com.amiryzat.trekk.domain.LogoDots
import org.junit.Assert.*
import org.junit.Test

/** The same rules as on the iPhone. */
class LogoDotsTest {
    private val logo = LogoDots.shared
    private fun inLogo(d: LogoDots.Dash) = LogoDots.isLogo(d.x / LogoDots.logoSize / 2 + 0.5, d.y / LogoDots.logoSize / 2 + 0.5)

    @Test fun theDashesFillTheLogo() {
        val cells = (0 until 30).map { (it + 0.5) / 30 }
        assertEquals(cells.sumOf { x -> cells.count { y -> LogoDots.isLogo(x, y) } }, logo.count)
        assertTrue(logo.still.all(::inLogo))
        assertTrue(LogoDots.isLogo(0.38, 0.38) && LogoDots.isLogo(0.62, 0.62) && !LogoDots.isLogo(0.62, 0.38) && !LogoDots.isLogo(0.1, 0.1))
    }

    @Test fun theyGatherAndStayOnThePage() {
        var time = 0.0
        while (time < LogoDots.round * 3) {
            for (d in logo.dashes(time)) assertTrue("$time $d", d.x in -1.1..1.1 && d.y in -1.1..1.1 && d.angle.isFinite() && d.length > 0 && d.alpha in 0.3..1.0)
            time += 0.05
        }
        assertTrue(logo.dashes(3.6).all(::inLogo))
        logo.dashes(3.6).zip(logo.still).forEach { (a, b) -> assertEquals(a.x, b.x, 1e-9); assertEquals(a.y, b.y, 1e-9); assertEquals(a.angle, b.angle, 1e-9) }
        assertFalse(logo.dashes(0.0).all(::inLogo))
    }

    @Test fun theLogoIsCalledTogetherAndFliesPast() {
        // From any moment of a round, and without a jump on the way.
        var start = 0.0
        while (start < LogoDots.round) {
            var last = logo.dashes(start)
            for (frame in 1..27) {
                val s = frame / 60.0; val now = logo.dashes(start + s, LogoDots.ease(s / LogoDots.callTime))
                last.zip(now).forEach { (a, b) -> assertEquals(a.x, b.x, 0.2); assertEquals(a.y, b.y, 0.2) }
                last = now
            }
            last.zip(logo.still).forEach { (a, b) -> assertEquals(a.x, b.x, 1e-9); assertEquals(a.y, b.y, 1e-9); assertEquals(a.angle, b.angle, 1e-9) }
            start += 0.37
        }
        assertTrue(LogoDots.isComplete(3.0) && LogoDots.isComplete(3 + LogoDots.round) && !LogoDots.isComplete(1.0) && !LogoDots.isComplete(5.0))
        assertTrue(LogoDots.zoom(0.0) == 1.0 && LogoDots.zoomAlpha(0.0) == 1.0 && LogoDots.zoomAlpha(LogoDots.zoomTime) == 0.0)
        assertTrue(LogoDots.zoom(0.25) in 0.88..0.95 && LogoDots.zoom(LogoDots.zoomTime) > 15)
        for (frame in 19..57) assertTrue(LogoDots.zoom(frame / 60.0) >= LogoDots.zoom((frame - 1) / 60.0))
    }
}
