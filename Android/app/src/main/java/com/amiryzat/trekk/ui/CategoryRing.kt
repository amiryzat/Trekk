package com.amiryzat.trekk.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.domain.*
import kotlin.math.roundToInt

// The twin of CategoryRing.swift.

/** The category that was touched in a ring. Only what draws it reads it, so the page around isn't composed again. */
class RingChoice { var name by mutableStateOf<String?>(null) }

/** By name, as reports have it. */
fun Palette.chart(name: String, categories: List<Category>): Color = category(categories.firstOrNull { it.name == name }?.color)
/** Several categories in one part are grey: "Other" would look like Finance. */
fun Palette.chart(part: CategorySpend, categories: List<Category>): Color = if (part.categoryIds.size > 1) category(null) else chart(part.name, categories)

private fun DrawScope.part(color: Color, thick: Float, inset: Float, from: Float, sweep: Float) =
    drawArc(color, from, sweep, false, Offset(inset + thick / 2, inset + thick / 2), Size(size.width - 2 * inset - thick, size.height - 2 * inset - thick), style = Stroke(thick))

/** The parts of a whole in their categories' colours. A picture only: see [CategoryRing]. */
@Composable
fun Ring(slices: List<CategorySpend>, modifier: Modifier = Modifier) {
    val book = LocalBook.current
    val total = slices.sumOf { it.amountSen }.coerceAtLeast(1)
    val colors = slices.map { c.chart(it, book.categories) }
    val none = c.divider
    Canvas(modifier) {
        val thick = size.width / 2 * 0.26f
        if (slices.isEmpty()) part(none, thick, 0f, 0f, 360f)
        var at = -90f
        slices.forEachIndexed { i, slice ->
            val sweep = 360f * slice.amountSen / total
            val gap = if (slices.size > 1) minOf(2.4f, sweep / 2) else 0f
            part(colors[i], thick, 0f, at + gap / 2, sweep - gap)
            at += sweep
        }
    }
}

/** Categories as parts of a ring, in their own colours. A tap picks a part, a finger that moves sideways goes from one to the next,
 *  and the middle says what it is. The same part again, or the middle, lets go of it. */
@Composable
fun CategoryRing(parts: List<CategorySpend>, title: String, totalSen: Long, choice: RingChoice, modifier: Modifier = Modifier, large: Boolean = false) {
    val book = LocalBook.current
    val haptic = LocalHapticFeedback.current
    val chosen = parts.firstOrNull { it.name == choice.name }
    val total = parts.sumOf { it.amountSen }.coerceAtLeast(1)
    val colors = parts.map { c.chart(it, book.categories) }
    val none = c.divider
    val lifts = parts.map { part -> key(part.name) { animateFloatAsState(if (part.name == chosen?.name) 1f else 0f, springy(0.3f, 0.15f), label = "lift") } }
    val faded = animateFloatAsState(if (chosen != null) 1f else 0f, springy(0.3f, 0.15f), label = "faded")
    val drawn = if (large) drawnIn("ring") else ({ 1f })
    fun pick(name: String?) { if (name != choice.name) { choice.name = name; haptic.performHapticFeedback(HapticFeedbackType.SegmentTick) } }
    Box(modifier.size(if (large) 220.dp else 130.dp).pointerInput(parts) {
        fun at(place: Offset) = RingMath.part(place.x / (size.width / 2.0) - 1, place.y / (size.height / 2.0) - 1, parts.map { it.amountSen })?.let { parts[it].name }
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            // Up or down still scrolls the page.
            val moved = awaitHorizontalTouchSlopOrCancellation(down.id) { change, _ -> change.consume() }
            if (moved != null) {
                at(moved.position)?.let(::pick)
                drag(moved.id) { it.consume(); at(it.position)?.let(::pick) }
            } else if (currentEvent.changes.all { !it.pressed && !it.isConsumed }) at(down.position).let { pick(if (it == choice.name) null else it) }
        }
    }, Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val radius = size.width / 2
            if (parts.isEmpty()) part(none, radius * 0.2f, radius * 0.05f, 0f, 360f)
            val end = 360f * ChartDrawing.line(drawn())
            var at = 0f
            parts.forEachIndexed { i, one ->
                val sweep = 360f * one.amountSen / total
                val gap = if (parts.size > 1) minOf(if (large) 1.8f else 2.4f, sweep / 2) else 0f
                val lift = lifts[i].value
                val seen = minOf(sweep - gap, end - at - gap / 2)
                if (seen > 0) part(colors[i].copy(alpha = 1 - 0.7f * faded.value * (1 - lift)), radius * (0.24f + 0.08f * lift), radius * 0.06f * (1 - lift), at + gap / 2 - 90, seen)
                at += sweep
            }
        }
        Column(Modifier.fillMaxWidth(0.6f).semantics(mergeDescendants = true) {}, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Fit(chosen?.name ?: title, if (large) F.subhead else F.caption2, c.muted, least = 0.7f)
            RollingText(Money.format(chosen?.amountSen ?: totalSen), if (large) F.title3 else F.caption.bold, c.text, least = 0.65f)
            if (large && chosen != null && totalSen > 0) RollingText("${chosen.amountSen * 100 / totalSen}%", F.caption.semi, c.chart(chosen, book.categories), maxLines = 1)
        }
    }
}

/** A small ring with its categories beside it. [notes]: lines under the title. [show] narrows the page to a category; without it, a tap on a name picks its part of the ring. */
@Composable
fun CategoryRingCard(title: String, notes: List<String>, slices: List<CategorySpend>, net: Long, income: Boolean = false, show: ((CategorySpend) -> Unit)? = null) =
    Column(Modifier.movingCard(22.dp).padding(18.dp), Arrangement.spacedBy(16.dp)) {
        val book = LocalBook.current
        val choice = remember { RingChoice() }
        val total = slices.sumOf { it.amountSen }.coerceAtLeast(1)
        Column { Text(title, Modifier.semantics { heading() }, style = F.headline, color = c.text); for (note in notes) RollingText(note, F.caption, c.muted) }
        Row(horizontalArrangement = Arrangement.spacedBy(18.dp), verticalAlignment = Alignment.CenterVertically) {
            CategoryRing(slices, if (income) "Received" else "Spent", net, choice, Modifier.glides())
            Column(Modifier.weight(1f).glides()) {
                if (slices.isEmpty()) Note(if (income) "No income to show" else "No spending to show")
                // "Other" can stand for several categories and also be one of the user's own.
                MovingRows(slices, { "${it.name} ${it.categoryIds.size > 1}" }, inset = null) { slice -> Row(Modifier.clip(RoundedCornerShape(8.dp)).clickable(onClickLabel = if (show != null) "Show only these" else null, role = Role.Button) {
                    if (show != null) show(slice) else choice.name = slice.name.takeIf { it != choice.name }
                }.padding(vertical = 5.5.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Box(Modifier.size(10.dp).clip(RoundedCornerShape(3.dp)).background(c.chart(slice, book.categories)))
                    Fit(slice.name, F.caption, c.text, Modifier.weight(1f))
                    RollingText("${(100.0 * slice.amountSen / total).roundToInt()}%", F.caption.semi, c.muted)
                } }
            }
        }
    }
