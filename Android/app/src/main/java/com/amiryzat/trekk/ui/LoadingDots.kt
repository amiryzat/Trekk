package com.amiryzat.trekk.ui

import android.animation.ValueAnimator
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.progressSemantics
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.hypot
import kotlinx.coroutines.delay

/** The one loader while Trekk works on something: a ripple over nine dots. The iPhone's is LoadingDots.swift. */
@Composable
fun LoadingDots(color: Color = c.muted, size: Dp = 20.dp) {
    val moves = remember { ValueAnimator.areAnimatorsEnabled() }
    // Read while drawing only, so nothing is composed again at every frame.
    val time by rememberInfiniteTransition(label = "loading").animateFloat(0f, 1.6f, infiniteRepeatable(tween(1600, easing = LinearEasing)), label = "loading")
    Canvas(Modifier.size(size).progressSemantics()) {
        val side = this.size.width
        for (column in 0..2) for (row in 0..2) {
            val lit = if (moves) level(time, hypot(column - 1f, row - 1f)) else 1f
            drawCircle(color, side * 0.1f * (0.5f + 0.5f * lit), Offset(side * (0.1f + 0.4f * column), side * (0.1f + 0.4f * row)), alpha = 0.2f + 0.8f * lit)
        }
    }
}

/** 0 to 1: how lit a dot is. Each step out from the centre runs 0.26 s later, in a 1.6 s loop. */
private fun level(time: Float, distance: Float): Float {
    val at = (time - 0.26f * distance).mod(1.6f)
    fun ease(x: Float) = x * x * (3 - 2 * x)
    return when {
        at < 0.28f -> ease(at / 0.28f)
        at < 0.45f -> 1f
        at < 0.8f -> 1 - ease((at - 0.45f) / 0.35f)
        else -> 0f
    }
}

/** The loader beside what is being done. */
@Composable
fun LoadingRow(text: String) = FormRow { LoadingDots(); Text(text, style = F.subhead, color = c.muted) }

/** Form cards that were just filled in arrive one after another, from the top. [fill] counts the fillings, 0 for none. */
@Composable
fun Arriving(fill: Int, order: Int, content: @Composable () -> Unit) {
    // Hidden from the first frame of a new filling, or the new values would flash.
    val shown = remember(fill) { Animatable(if (fill == 0 || !ValueAnimator.areAnimatorsEnabled()) 1f else 0f) }
    LaunchedEffect(fill) {
        if (shown.value == 1f) return@LaunchedEffect
        delay(order * 90L)
        shown.animateTo(1f, tween(450, easing = FastOutSlowInEasing))
    }
    Column(Modifier.graphicsLayer { alpha = shown.value; translationY = (1 - shown.value) * 10.dp.toPx() }) { content() }
}
