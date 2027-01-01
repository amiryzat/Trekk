package com.amiryzat.trekk

import android.content.Context
import android.net.Uri
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.io.IOException
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * Reads the text in a photo on this phone. Android has no reader of its own, so this uses Google's ML Kit with its model
 * inside the app. The parts of ML Kit that report usage to Google are removed in AndroidManifest.xml.
 */
object ReceiptOcr {
    @Throws(IOException::class)
    suspend fun text(context: Context, uri: Uri): String {
        return text(withContext(Dispatchers.IO) { InputImage.fromFilePath(context, uri) })
    }

    @Throws(IOException::class)
    suspend fun text(image: InputImage): String {
        val reader = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        try {
            val found = suspendCancellableCoroutine { next ->
                reader.process(image).addOnSuccessListener { next.resume(it) }.addOnFailureListener { next.resumeWithException(IOException(it)) }
            }
            // A receipt's name and price come back as separate blocks, so lines on the same height are joined again.
            val rows = mutableListOf<MutableList<Pair<android.graphics.Rect, String>>>()
            for (line in found.textBlocks.flatMap { it.lines }.mapNotNull { l -> l.boundingBox?.let { it to l.text } }.sortedBy { it.first.centerY() }) {
                val row = rows.lastOrNull()?.takeIf { line.first.centerY() - it.last().first.centerY() < line.first.height() / 2 }
                if (row != null) row += line else rows += mutableListOf(line)
            }
            // An i is now and then read as "¡", which no receipt or listing here means.
            return rows.joinToString("\n") { row -> row.sortedBy { it.first.left }.joinToString(" ") { it.second } }.replace('¡', 'i')
        } finally { reader.close() }
    }
}
