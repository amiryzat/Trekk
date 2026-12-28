package com.amiryzat.trekk.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.layout
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import com.amiryzat.trekk.domain.NumberRoll
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.roundToInt

/** A text whose numbers roll to their new value, digit by digit, instead of jumping ([NumberRoll]). For everything that follows
 *  a filter, a search or a period. At rest it is a plain text; with a [least] it shrinks to stay on one line, like [Fit].
 *  [side]: where it stands in its place, from 0 (left) to 1 (right), when nothing beside it has to glide along. It has its new width at once then,
 *  and only this text is drawn again for every frame. Without it everything around is laid out again too, which costs far more. */
@Composable
fun RollingText(text: String, style: TextStyle, color: Color, modifier: Modifier = Modifier, least: Float = 1f, maxLines: Int = Int.MAX_VALUE, side: Float? = null) {
    val even = remember(style) { style.copy(fontFeatureSettings = "tnum") }  // or the digits push each other around while they turn
    val measurer = rememberTextMeasurer(cacheSize = 0)
    val roller = remember(even, measurer) { Roller { measurer.measure(it, even, softWrap = false, maxLines = 1) } }
    // Made while composing, so the new number is never seen before it starts to roll.
    val turn = remember(roller, text) { roller.turnTo(text) }
    val from = remember(turn) { roller.color ?: color }
    SideEffect { roller.color = color }
    LaunchedEffect(turn) { turn?.clock?.animateTo(1f, tween(NumberRoll.time, easing = LinearEasing)) }

    // The clock is read only while measuring and drawing, so nothing is composed again.
    val rolling = if (turn == null) modifier else modifier.then(if (side == null) Modifier else Modifier.graphicsLayer()).drawWithContent {
        // Before `layout`, so that its size is the width of this moment and not the one of the new text.
        val at = turn.clock.value
        if (at >= 1 || !turn.fits(size.height.roundToInt())) drawContent() else roll(turn, at, lerp(from, color, NumberRoll.faded(at)), even, side)
    }.layout { measurable, limits ->
        val placed = measurable.measure(limits)
        turn.baseline = placed[FirstBaseline]
        if (side != null) return@layout layout(placed.width, placed.height) { placed.place(0, 0) }
        val at = turn.clock.value
        // As much room as the number needs at that moment, so what stands beside it glides along.
        val extra = if (at < 1 && turn.fits(placed.height)) (turn.roll.width(at) - turn.roll.goal.width) * minOf(1f, placed.width / turn.roll.goal.width) else 0f
        layout((placed.width + extra.roundToInt()).coerceIn(limits.minWidth, maxOf(limits.minWidth, limits.maxWidth)), placed.height) { placed.place(0, 0) }
    }
    if (least < 1) Fit(text, even, color, rolling, least)
    else Text(text, rolling, style = even, color = color, maxLines = maxLines, overflow = if (maxLines == Int.MAX_VALUE) TextOverflow.Clip else TextOverflow.Ellipsis)
}

/** From one text to the next. [marks]: every digit and every word in it, measured. */
private class Turn(val roll: NumberRoll, val marks: Map<String, TextLayoutResult>) {
    val clock = Animatable(0f)
    var baseline = 0
    private val line = marks.getValue("0").size.height

    /** A text on several lines can't roll. */
    fun fits(height: Int) = height < line * 1.6f
}

private class Roller(private val measure: (String) -> TextLayoutResult) {
    /** The colour of the text on screen, for the next one to come from. */
    var color: Color? = null
    private var shown: String? = null
    private var turn: Turn? = null
    private val digits by lazy { ('0'..'9').map { "$it" }.associateWith(measure) }

    fun turnTo(text: String): Turn? {
        val before = shown
        shown = text
        if (before == null) return null
        val from = turn?.let { it.roll.look(it.clock.value) } ?: still(before)
        turn = NumberRoll.of(from, still(text))?.let { roll ->
            Turn(roll, (roll.goal.pieces + from.pieces).map { it.text }.filter { it.isNotEmpty() && it !in digits }.distinct().associateWith(measure) + digits)
        }
        return turn
    }

    private fun still(text: String): NumberRoll.Look {
        val line = measure(text)
        return NumberRoll.still(text, text.indices.map { line.getHorizontalPosition(it, true) } + line.getLineRight(0))
    }
}

private fun ContentDrawScope.roll(turn: Turn, at: Float, color: Color, style: TextStyle, side: Float?) {
    val look = turn.roll.look(at)
    val em = style.fontSize.toPx()
    val row = em * 1.1f
    val base = turn.marks.getValue("0").firstBaseline
    // The view is as wide as the text is now, so a text that had to shrink gives its scale away.
    val small = minOf(1f, size.width / maxOf(if (side == null) look.width else turn.roll.goal.width, 1f))
    translate(if (side == null) 0f else (size.width - look.width * small) * side, turn.baseline - base * small) {
        scale(small, Offset.Zero) {
            for (piece in look.pieces) {
                if (piece.alpha <= 0) continue
                val wheel = piece.wheel
                if (wheel == null) {
                    turn.marks[piece.text]?.let { drawText(it, color, Offset(piece.x, 0f), piece.alpha) }
                    continue
                }
                for (digit in listOf(floor(wheel), floor(wheel) + 1)) {
                    val y = (digit - wheel) * row
                    if (y > row * 0.99f) continue
                    val mark = turn.marks.getValue("${digit.toInt().mod(10)}")
                    if (abs(y) < 0.5f) drawText(mark, color, Offset(piece.x, y), piece.alpha)
                    // Small ones fade as a whole: it looks the same, and a gradient for each digit in each frame is slow.
                    else if (style.fontSize.value < 16) drawText(mark, color, Offset(piece.x, y), piece.alpha * ((0.9f - abs(y) / row) / 0.7f).coerceIn(0f, 1f))
                    // Digits fade out above and below their line.
                    else drawText(mark, Brush.verticalGradient(0f to color.copy(alpha = 0f), 0.19f to color, 0.81f to color, 1f to color.copy(alpha = 0f),
                        startY = base - em * 1.04f - y, endY = base + em * 0.33f - y), Offset(piece.x, y), piece.alpha)
                }
            }
        }
    }
}
