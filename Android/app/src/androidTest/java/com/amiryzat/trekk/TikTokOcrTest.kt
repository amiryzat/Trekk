package com.amiryzat.trekk

import android.graphics.*
import com.amiryzat.trekk.domain.TikTokParser
import com.google.mlkit.vision.common.InputImage
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

/** Drawn pages with TikTok's layout and made-up values: a label on the left and its value on the right are one line. */
class TikTokOcrTest {
    private class Page {
        val image: Bitmap = Bitmap.createBitmap(1206, 2622, Bitmap.Config.ARGB_8888)
        private val canvas = Canvas(image).apply { drawColor(0xFF121212.toInt()) }
        private fun paint(size: Float, grey: Int, bold: Boolean) = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            color = Color.rgb(grey, grey, grey); textSize = size; typeface = Typeface.create("sans-serif", if (bold) Typeface.BOLD else Typeface.NORMAL)
        }
        fun left(text: String, x: Float, y: Float, size: Float = 46f, grey: Int = 235, bold: Boolean = false) = canvas.drawText(text, x, y, paint(size, grey, bold))
        fun right(text: String, x: Float, y: Float, size: Float = 46f, grey: Int = 235, bold: Boolean = false) = paint(size, grey, bold).let { canvas.drawText(text, x - it.measureText(text), y, it) }
        fun middle(text: String, y: Float, size: Float, grey: Int = 235) = paint(size, grey, true).let { canvas.drawText(text, 603f - it.measureText(text) / 2, y, it) }
        init { left("1:05", 145f, 115f, 50f, 255, true); right("58", 1075f, 112f, 38f, 255, true) }
        fun text() = runBlocking { ReceiptOcr.text(InputImage.fromBitmap(image, 0)) }
    }

    private fun details() = Page().apply {
        middle("Installment details", 282f, 52f)
        left("Total amount", 108f, 492f, 44f, 160)
        left("RM1,234.00", 108f, 625f, 98f, 245, true)
        left("Installment time", 108f, 805f, 44f); right("Oct 30, 2026, 5:06 AM", 1097f, 805f, 44f)
        left("Order details", 108f, 895f, 44f); right("[Promo] Sample Phone 17  ›", 1097f, 895f, 44f)
        listOf("Dec", "Jan", "Feb", "Mar", "Apr", "May", "Jun").forEachIndexed { i, month ->
            val y = 1141f + 223 * i
            left("${i + 1}/12 installment", 49f, y); right("RM102.83", 1157f, y)
            left("Due date $month 1", 49f, y + 69, 40f, 145)
        }
    }

    private fun order() = Page().apply {
        middle("Order details", 282f, 52f)
        middle("TikTok PayLater", 537f, 50f, 150)
        middle("RM45.50", 692f, 130f)
        left("Product name", 97f, 988f, 46f, 150); right("Sample Centella", 1108f, 990f); right("Ampoule Foam 125ml", 1108f, 1054f)
        left("Installment tenor", 97f, 1206f, 46f, 150); right("9", 1108f, 1208f)
        left("Transaction time", 97f, 1361f, 46f, 150); right("Oct 3, 2026, 12:38 AM", 1108f, 1363f)
        left("Order number", 97f, 1516f, 46f, 150); right("000000000000000000", 1108f, 1518f)
    }

    @Test fun labelsAndValuesShareALine() {
        val details = details().text()
        val order = order().text()
        val lines = details.lines()
        for (n in 1..7) assertTrue("row $n in:\n$details", lines.any { it.matches(Regex("$n/12 installment RM102[.]83")) })
        assertTrue(details, lines.any { it.matches(Regex("Order details .*Sample Phone 17.*")) })
        assertTrue(order, order.lines().any { it.matches(Regex("Installment tenor 9")) })
        val plans = TikTokParser.read(listOf(details, order)).plans
        assertEquals(details + order, listOf("Sample Centella Ampoule Foam 125ml" to 4_550L, "Sample Phone 17" to 123_400L), plans.map { it.name to it.totalSen })
    }
}
