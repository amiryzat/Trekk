package com.amiryzat.trekk

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import com.amiryzat.trekk.ui.Palette
import org.junit.Assert.assertTrue
import org.junit.Test

/** The twin of ThemeTests.swift: the colours as they end up on screen, against WCAG 2.2 AA. 4.5 for text, 3 for icons, controls and charts. */
class PaletteTest {
    private class Look(val dark: Boolean, val strong: Boolean) {
        val c = Palette(dark, strong)
        override fun toString() = (if (dark) "Dark" else "Light") + if (strong) ", more contrast" else ""
    }
    private val looks = listOf(Look(false, false), Look(false, true), Look(true, false), Look(true, true))
    private val Palette.pages get() = mapOf("canvas" to canvas, "card" to card, "raised" to raised)

    /** [over]: something see-through between the two. */
    private fun Look.check(least: Double, name: String, ink: Color, surface: Color, over: Color = Color.Transparent) {
        val below = over.compositeOver(surface)
        val (a, b) = ink.compositeOver(below).luminance() to below.luminance()
        val ratio = (maxOf(a, b) + 0.05) / (minOf(a, b) + 0.05)
        assertTrue("$this, $name: $ratio", ratio >= least)
    }

    @Test fun textIsReadable() = looks.forEach { with(it) {
        for ((place, surface) in c.pages) for ((name, ink) in mapOf("text" to c.text, "muted" to c.muted, "amber" to c.amber, "apricot" to c.apricot,
            "income" to c.income, "error" to c.error, "warning" to c.warning, "caution" to c.caution)) check(4.5, "$name on $place", ink, surface)
        check(4.5, "a button's label", c.onAction, c.actionFill)
        check(4.5, "a chosen word", c.onSelected, c.selected)
        check(4.5, "a provider's initials when chosen", c.onSelected, c.selected, Color.Black.copy(alpha = 0.12f))
        check(4.5, "burntOrange on a card", c.burntOrange, c.card)
        for ((name, color) in mapOf("apricot" to c.apricot, "warning" to c.warning, "income" to c.income, "muted" to c.muted)) check(4.5, "a tag in $name", color, c.card, c.tint(color))
        check(4.5, "amber on its wash", c.amber, c.card, c.amberWash)
        check(4.5, "apricot on its wash", c.apricot, c.canvas, c.amberWash)
        check(4.5, "text on its wash", c.text, c.card, c.amberWash)
        check(4.5, "a finished step", Color.White, c.success)
        check(4.5, "a note on a charcoal card", Color.White.copy(alpha = 0.62f), c.account)
        check(4.5, "what was logged", Color.White, c.notice)
        check(4.5, "Review", c.noticeLink, c.notice)
    } }

    @Test fun iconsControlsAndChartsStandOut() = looks.forEach { with(it) {
        for ((place, surface) in c.pages) for ((name, ink) in mapOf("accentIcon" to c.accentIcon, "controlAccent" to c.controlAccent, "expenseIcon" to c.expenseIcon,
            "a selected chip" to c.selected, "the dot of another page" to c.inactive)) check(3.0, "$name on $place", ink, surface)
        c.chart.forEachIndexed { i, color -> check(3.0, "chart colour $i", color, c.card) }
        for (place in listOf(c.card, c.badge)) check(3.0, "no category in a chart", c.category(null), place)
        check(3.0, "an icon on its badge", c.accentIcon, c.badge)
        check(4.5, "Delete", Color.White, c.delete)
        check(3.0, "Delete on a card", c.delete, c.card)
        for (hex in listOf(0xFF7938, 0xE8742E, 0x4ADE80, 0x60A5FA, 0xA78BFA, 0xF472B6, 0xFACC15, 0xFB7185, 0x22D3EE, 0x2DD4BF, 0xA3E635, 0x818CF8, 0xE879F9, 0xFDBA74, 0xF87171, 0x34D399, 0x94A3B8, 0xFFFFFF)) {
            for (place in listOf(c.card, c.badge)) check(3.0, "category ${hex.toString(16)}", c.category(hex), place)
            check(3.0, "an icon on ${hex.toString(16)}", c.onAction, c.category(hex))
            check(3.0, "a mark on ${hex.toString(16)}", c.onSwatch, Color(0xFF000000 or hex.toLong()))
        }
        if (!dark) check(3.0, "the trend line", c.trendStroke[0], c.card)
        if (strong) check(3.0, "a card's border", c.hairline, c.canvas)
    } }

    @Test fun surfacesAreToldApart() = looks.forEach { with(it) {
        check(1.08, "a card on the page", c.card, c.canvas)
        check(1.15, "a chip on a card", c.raised, c.card)
        check(1.3, "a border", c.hairline, c.card)
    } }

    @Test fun budgetStatusHasContrast() = looks.forEach { with(it) {
        for (ink in listOf(c.budgetWithin, c.budgetOver)) {
            check(4.5, "budget text and progress arc", ink, c.raised)
            check(3.0, "budget symbol on its fill", ink, c.raised, c.tint(ink))
            check(3.0, "budget progress arc on its track", ink, c.raised, ink.copy(alpha = 0.22f))
        }
    } }
}
