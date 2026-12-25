package com.amiryzat.trekk.ui

import android.os.Build
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.math.ceil

/**
 * What scrolls away under the status bar blurs and fades instead of being cut off, as on the iPhone.
 * [covered] is how much of the top lies under the status bar. Nothing shows until the list has moved.
 * The list keeps its own background clear, so the page's light stays as it is. Everything is read while drawing: scrolling rebuilds nothing.
 */
@Composable
fun Modifier.softTop(state: LazyListState, covered: Dp): Modifier {
    val page = rememberGraphicsLayer()
    val blurred = rememberGraphicsLayer()
    val weak = if (c.dark) 1f else 0.45f // the account cards are black in Light too, and so are the clock and the icons there
    return drawWithContent {
        val under = covered.toPx()
        val end = ceil(under + 22.dp.toPx()) // on a whole pixel, or a line shows where it ends
        val moved = if (state.firstVisibleItemIndex > 0) 1f else (state.firstVisibleItemScrollOffset / 24.dp.toPx()).coerceIn(0f, 1f)
        if (moved == 0f) { drawContent(); return@drawWithContent }
        page.record { this@drawWithContent.drawContent() }
        clipRect(top = end) { drawLayer(page) }
        val clock = under / end
        val sharp = (1 + clock) / 2 // from here down the list is sharp, and the blur under it runs out
        // Android 12 and later can blur. Before that it only fades.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val radius = 12.dp.toPx()
            blurred.renderEffect = BlurEffect(radius, radius, TileMode.Clamp)
            blurred.record(size = IntSize(size.width.toInt(), (end + radius * 2).toInt())) { drawLayer(page) }
            // Weaker towards the top, so the clock and the icons stay readable. Whole where the sharp list fades, or the page shines through.
            strip(end, 0f to 0.3f * weak * moved, clock * 0.55f to 0.5f * weak * moved, clock to moved, sharp to moved, 1f to 0f) { drawLayer(blurred) }
        }
        strip(end, 0f to 1 - moved, clock * 0.8f to 1 - moved, sharp to 1f, 1f to 1f) { drawLayer(page) }
    }
}

/** Draws [content] in the top [height] pixels, as opaque as [stops] say from top to bottom. */
private fun DrawScope.strip(height: Float, vararg stops: Pair<Float, Float>, content: DrawScope.() -> Unit) = clipRect(bottom = height) {
    val area = Size(size.width, height)
    drawIntoCanvas {
        it.saveLayer(Rect(Offset.Zero, area), Paint())
        content()
        drawRect(Brush.verticalGradient(*stops.map { (at, alpha) -> at to Color.Black.copy(alpha = alpha) }.toTypedArray(), endY = height), size = area, blendMode = BlendMode.DstIn)
        it.restore()
    }
}
