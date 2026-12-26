package com.amiryzat.trekk

import com.amiryzat.trekk.domain.ImageCrop
import com.amiryzat.trekk.domain.ImageCrop.Part
import org.junit.Assert.*
import org.junit.Test

/** The same cases as ImageCropTests.swift. */
class ImageCropTest {
    @Test fun itStartsAsTheBiggestSquareInTheMiddle() {
        assertEquals(Part(300, 0, 300), ImageCrop().pixels(900, 300))
        assertEquals(Part(0, 300, 300), ImageCrop().pixels(300, 900))
        assertEquals(Part(0, 0, 256), ImageCrop().pixels(256, 256))
    }

    @Test fun theSquareIsAlwaysFull() {
        for ((width, height) in listOf(900 to 300, 300 to 900, 500 to 500, 4000 to 3, 1 to 1, 3 to 5000)) for (zoom in listOf(-1.0, 0.0, 0.5, 1.0, 1.7, 3.0, 1000.0))
            for ((x, y) in listOf(-5.0 to 0.5, 0.0 to 0.0, 0.3 to 0.9, 1.0 to 1.0, 7.0 to -7.0)) {
                val crop = ImageCrop(zoom, x, y)
                val part = crop.pixels(width, height)
                assertTrue("$crop $part", part.side >= 1 && part.x >= 0 && part.y >= 0 && part.x + part.side <= width && part.y + part.side <= height)
                val near = crop.clamped(width, height)
                assertTrue(near.zoom in 1.0..ImageCrop.maxZoom(width, height))
                assertEquals(near, near.clamped(width, height))
            }
        assertEquals(Part(0, 100, 100), ImageCrop(2.0, 0.0, 1.0).pixels(400, 200))
    }

    @Test fun whatIsUnderTheFingersStaysThere() {
        val before = ImageCrop(1.5, 0.5, 0.5)
        val after = before.zoomed(2.0, 0.25, -0.4, 1000, 600)
        fun under(crop: ImageCrop) = crop.span(1000, 600).let { (wide, tall) -> crop.x + 0.25 * wide to crop.y - 0.4 * tall }
        assertEquals(3.0, after.zoom, 0.0)
        assertEquals(under(before).first, under(after).first, 1e-9)
        assertEquals(under(before).second, under(after).second, 1e-9)
        // Zooming out again ends on the whole square, also from a corner.
        assertEquals(ImageCrop(), ImageCrop(3.0, 0.9, 0.9).zoomed(0.01, width = 500, height = 500))
    }

    @Test fun bigPicturesZoomFurther() {
        assertEquals(8.0, ImageCrop.maxZoom(2048, 3000), 0.0)
        assertEquals(4.0, ImageCrop.maxZoom(256, 256), 0.0)
    }
}
