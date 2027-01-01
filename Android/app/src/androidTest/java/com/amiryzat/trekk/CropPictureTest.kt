package com.amiryzat.trekk

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.Paint
import android.media.ExifInterface
import android.util.Base64
import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.ImageCrop
import com.amiryzat.trekk.ui.CropPicture
import com.amiryzat.trekk.ui.CropUse
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer

/** The files that are made of a picture. The same cases as ImageCropTests.swift, with made-up pictures. */
class CropPictureTest {
    /** Red on the left and clear on the right; a JPEG is black there. */
    private fun file(width: Int, height: Int, turn: Int = 0): ByteArray {
        val image = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888).also { Canvas(it).drawRect(0f, 0f, width / 2f, height.toFloat(), Paint().apply { color = Color.RED }) }
        val file = File(InstrumentationRegistry.getInstrumentation().targetContext.cacheDir, "crop.test")
        file.outputStream().use { image.compress(if (turn == 0) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG, 95, it) }
        if (turn != 0) ExifInterface(file.path).apply { setAttribute(ExifInterface.TAG_ORIENTATION, "$turn"); saveAttributes() }
        return file.readBytes().also { file.delete() }
    }
    private fun read(bytes: ByteArray) = CropPicture.read(ImageDecoder.createSource(ByteBuffer.wrap(bytes)))
    private fun CropPicture.made(use: CropUse, crop: ImageCrop = ImageCrop()) = read(Base64.decode(cut(crop, use).file, Base64.DEFAULT)).image

    @Test fun aLogoKeepsItsTransparencyAndIsNeverEnlarged() {
        val logo = read(file(1200, 600)).made(CropUse.LOGO)
        assertEquals(512 to 512, logo.width to logo.height)
        assertEquals(Color.RED, logo.getPixel(20, 256)); assertEquals(0, logo.getPixel(490, 256))
        assertEquals(Color.RED, read(file(1200, 600)).made(CropUse.LOGO, ImageCrop(2.0, 0.0, 0.5)).getPixel(490, 256))
        assertEquals(40, read(file(80, 40)).made(CropUse.LOGO).width)
    }

    @Test fun aProfilePictureIsASmallJpegOnWhite() {
        val picture = read(file(1200, 600))
        assertEquals(listOf(0xFF, 0xD8), Base64.decode(picture.cut(ImageCrop(), CropUse.PROFILE).file, Base64.DEFAULT).take(2).map { it.toInt() and 0xFF })
        picture.made(CropUse.PROFILE).run { assertEquals(320 to 320, width to height); assertTrue(Color.green(getPixel(300, 160)) > 245 && Color.green(getPixel(20, 160)) < 10) }
    }

    @Test fun aPhotoStandsUprightAndABigOneIsReadSmaller() {
        read(file(400, 200, turn = 6)).image.run { assertEquals(200 to 400, width to height); assertTrue(Color.red(getPixel(100, 20)) > 240 && Color.red(getPixel(100, 380)) < 10) }
        assertEquals(2048, read(file(6000, 4000)).image.width)
        assertEquals(1024, read(file(6000, 1500)).image.height)
        assertThrows(IOException::class.java) { read(byteArrayOf(1, 2, 3)) }
    }
}
