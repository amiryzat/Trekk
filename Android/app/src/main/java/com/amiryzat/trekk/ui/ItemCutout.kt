package com.amiryzat.trekk.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import com.amiryzat.trekk.domain.ImageCrop
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import kotlin.coroutines.resume
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext

/** The item of a picture alone on white, framed like a product photo. It stays on the phone. The iPhone's is ItemCutout.swift. */
object ItemCutout {
    private fun segmenter() = SubjectSegmentation.getClient(SubjectSegmenterOptions.Builder().enableForegroundBitmap().build())

    /** Asks Google Play for the model, which it fetches once. */
    fun prepare(context: Context) {
        segmenter().use { ModuleInstall.getClient(context).installModules(ModuleInstallRequest.newBuilder().addApi(it).build()) }
    }

    /** Null when no item stands out, or the model can't be had. */
    suspend fun onWhite(context: Context, image: Bitmap): Bitmap? {
        val scale = minOf(1f, 1536f / maxOf(image.width, image.height))
        val small = if (scale >= 1) image else withContext(Dispatchers.Default) {
            Bitmap.createScaledBitmap(image, maxOf(1, (image.width * scale).roundToInt()), maxOf(1, (image.height * scale).roundToInt()), true)
        }
        segmenter().use { client ->
            // The first time, the model may still be on its way.
            repeat(8) {
                val (found, missing) = suspendCancellableCoroutine { wait ->
                    client.process(InputImage.fromBitmap(small, 0))
                        .addOnSuccessListener { wait.resume(it.foregroundBitmap to false) }
                        .addOnFailureListener { wait.resume(null to ((it as? MlKitException)?.errorCode == MlKitException.UNAVAILABLE)) }
                }
                if (!missing) return found?.let { withContext(Dispatchers.Default) { framed(it) } }
                prepare(context)
                delay(1000)
            }
        }
        return null
    }

    private fun framed(item: Bitmap): Bitmap? {
        var left = item.width
        var top = item.height
        var right = -1
        var bottom = -1
        val row = IntArray(item.width)
        for (y in 0 until item.height) {
            item.getPixels(row, 0, item.width, 0, y, item.width, 1)
            for (x in row.indices) if (Color.alpha(row[x]) > 25) {
                left = minOf(left, x); right = maxOf(right, x); top = minOf(top, y); bottom = maxOf(bottom, y)
            }
        }
        if (right < left) return null
        val width = right - left + 1
        val height = bottom - top + 1
        val side = (maxOf(width, height) / ImageCrop.ITEM_SHARE).roundToInt()
        val square = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        Canvas(square).apply {
            drawColor(Color.WHITE)
            val x = (side - width) / 2
            val y = (side - height) / 2
            drawBitmap(item, Rect(left, top, right + 1, bottom + 1), Rect(x, y, x + width, y + height), Paint(Paint.FILTER_BITMAP_FLAG))
        }
        return square
    }
}
