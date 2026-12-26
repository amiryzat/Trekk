package com.amiryzat.trekk

import android.graphics.*
import com.amiryzat.trekk.domain.SplitReceipt
import com.amiryzat.trekk.ui.recognizeSplitPhoto
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Test

class SplitReceiptOcrTest {
    @Test fun syntheticImage() = runBlocking {
        val image = Bitmap.createBitmap(1320, 840, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        canvas.drawColor(Color.WHITE)
        val font = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.BLACK; textSize = 76f; typeface = Typeface.MONOSPACE }
        listOf("SYNTHETIC CAFE", "TEA  3.50", "COFFEE  5.00", "TOTAL  8.50").forEachIndexed { i, row ->
            canvas.drawText(row, 90f, 140f + 160 * i, font)
        }
        val start = System.nanoTime()
        val read = SplitReceipt.read(recognizeSplitPhoto(image))
        println("Synthetic ML Kit OCR elapsed " + (System.nanoTime() - start) / 1_000_000 + " ms")
        assertEquals(850L, read?.totalSen)
        assertEquals(listOf(350L, 500L), read?.items?.map { it.amountSen })
        assertTrue(read?.reconciled == true)
    }
}
