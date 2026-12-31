package com.amiryzat.trekk.ui

import androidx.compose.animation.core.animate
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.Money
import com.amiryzat.trekk.domain.SpendingActivity
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.YearMonth
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.sin

@Composable
fun SpendingActivityCard(activity: SpendingActivity) {
    var month by rememberSaveable(activity.period.start.toString(), activity.period.end.toString()) { mutableStateOf<String?>(null) }
    var selected by rememberSaveable(activity.period.start.toString(), activity.period.end.toString()) { mutableStateOf<String?>(null) }
    var depth by rememberSaveable { mutableStateOf(false) }
    val shown = month?.let(YearMonth::parse) ?: activity.defaultMonth
    val days = remember(activity, shown) { activity.days(shown) }
    val chosen = days.firstOrNull { it.inPeriod && it.date.toString() == selected }
    val chosenDate = chosen?.date
    val camera = remember { mutableStateOf(ActivityCamera()) }
    val scope = rememberCoroutineScope()
    var resetting by remember { mutableStateOf<Job?>(null) }
    fun stopReset() { resetting?.cancel() }
    fun reset() {
        stopReset()
        val from = camera.value
        val to = ActivityCamera()
        resetting = scope.launch {
            animate(0f, 1f, animationSpec = tween(320)) { p, _ ->
                camera.value = ActivityCamera(from.yaw + (to.yaw - from.yaw) * p, from.pitch + (to.pitch - from.pitch) * p, from.zoom + (to.zoom - from.zoom) * p)
            }
        }
    }

    Column(Modifier.fillMaxWidth().card(20.dp).padding(16.dp), Arrangement.spacedBy(10.dp)) {
        // The switch and title stay together if they fit, and wrap at larger system text sizes.
        FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Spending Activity", Modifier.align(Alignment.CenterVertically).semantics { heading() }, style = F.headline, color = c.text)
            Segments(listOf(false, true), depth, { if (it) "3D" else "2D" }, Modifier.width(126.dp), inCard = true,
                icon = { symbolIcon(if (it) "shippingbox" else "square.grid.2x2") }) { depth = it }
        }
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(Money.format(activity.total), style = F.title3, color = c.text)
            Note("Net spending · ${activity.period.title}")
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            ActivityArrow("Previous month", false, shown > activity.firstMonth) { month = shown.minusMonths(1).toString(); selected = null }
            Text(shown.show("MMMM yyyy"), Modifier.weight(1f), style = F.subhead.semi, color = c.text, textAlign = TextAlign.Center)
            ActivityArrow("Next month", true, shown < activity.lastMonth) { month = shown.plusMonths(1).toString(); selected = null }
        }
        ActivityGraph(days, chosenDate, depth, camera, select = { selected = it.toString() }, reset = ::reset, stopReset = ::stopReset)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Note("Less")
            for (level in 0..4) Box(Modifier.size(12.dp).background(activityTint(level), RoundedCornerShape(3.dp)))
            Note("More")
            Spacer(Modifier.weight(1f))
            TextButton(::reset, if (depth) Modifier else Modifier.alpha(0f).clearAndSetSemantics {}, enabled = depth) {
                Text("Reset view", style = F.caption.semi, color = c.apricot)
            }
        }
        Note("3D heights use a square-root scale.")
        val available = remember(days) { days.filter { it.inPeriod } }
        val index = available.indexOf(chosen)
        Row(Modifier.fillMaxWidth().background(c.canvas, RoundedCornerShape(12.dp)), verticalAlignment = Alignment.CenterVertically) {
            ActivityArrow("Previous day", false, if (index < 0) available.isNotEmpty() else index > 0) {
                selected = (if (index < 0) available.last() else available[index - 1]).date.toString()
            }
            Column(Modifier.weight(1f).padding(vertical = 8.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(3.dp)) {
                if (chosen == null) {
                    Text("Select a day", style = F.subhead.semi, color = c.text)
                    Note(if (depth) "Drag to rotate · Pinch to zoom" else "Dashed outlines mark future days.")
                } else {
                    Note(chosen.date.show("EEE d MMM yyyy"))
                    Text(Money.format(chosen.sen), style = F.subhead.semi, color = c.text)
                    val entries = "${chosen.count} ${if (chosen.count == 1) "transaction" else "transactions"}"
                    Note(when { chosen.future -> "Future date · $entries"; chosen.sen < 0 -> "Net refund · $entries"; else -> entries })
                }
            }
            ActivityArrow("Next day", true, index < available.lastIndex) {
                selected = available[index + 1].date.toString()
            }
        }
    }
}

@Composable
private fun ActivityArrow(label: String, next: Boolean, enabled: Boolean, action: () -> Unit) {
    IconButton(action, Modifier.size(44.dp), enabled = enabled) {
        Icon(painterResource(symbolIcon(if (next) "chevron.right" else "chevron.left")), label, Modifier.size(16.dp),
            if (enabled) c.apricot else c.muted.copy(alpha = 0.35f))
    }
}

@Composable
private fun activityTint(band: Int): Color = lerp(c.raised, c.controlAccent, activityBands[band])
private val activityBands = floatArrayOf(0f, 0.28f, 0.46f, 0.67f, 0.9f)

private data class ActivityCamera(val yaw: Float = 0.43f, val pitch: Float = 0.88f, val zoom: Float = 1f) {
    fun moved(drag: Offset, scale: Float): ActivityCamera {
        val angle = yaw + drag.x * 0.012f
        return ActivityCamera(atan2(sin(angle), cos(angle)), (pitch + drag.y * 0.008f).coerceIn(0.26f, 1.23f), (zoom * scale).coerceIn(0.68f, 1.42f))
    }
}

@Composable
private fun ActivityGraph(days: List<SpendingActivity.Day>, selected: LocalDate?, depth: Boolean, camera: MutableState<ActivityCamera>,
    select: (LocalDate) -> Unit, reset: () -> Unit, stopReset: () -> Unit) {
    val progress = animateFloatAsState(if (depth) 1f else 0f, tween(600), label = "activity depth")
    val density = LocalDensity.current.density
    val text = rememberTextMeasurer(cacheSize = 32)
    val palette = c
    val shades = activityBands.map { lerp(palette.raised, palette.controlAccent, it) }
    val selectDay by rememberUpdatedState(select)
    val resetCamera by rememberUpdatedState(reset)
    val stop by rememberUpdatedState(stopReset)
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val step = minOf(44.dp, maxWidth / 7)
        val p = progress.value.coerceIn(0f, 1f)
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            if (p < 1f) Row(Modifier.height(22.dp * (1 - p)).clipToBounds()) {
                for (day in listOf("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"))
                    Text(day, Modifier.width(step), style = F.caption2, color = palette.muted.copy(alpha = 1 - p), textAlign = TextAlign.Center, maxLines = 1)
            }
            val gesture = Modifier.pointerInput(days, depth, density) {
                fun pick(point: Offset): Boolean {
                    val at = progress.value
                    if (at in 0.02f..0.98f) return true
                    val scene = ActivityProjection(days, Size(size.width.toFloat(), size.height.toFloat()), 44 * density, at, camera.value)
                    val hit = scene.faces.asReversed().firstOrNull { it.contains(point) } ?: return false
                    val day = days[hit.index]
                    if (!day.inPeriod) return false
                    selectDay(day.date)
                    return true
                }
                detectTapGestures(onDoubleTap = if (depth) ({ if (!pick(it)) resetCamera() }) else null, onTap = { pick(it) })
            }.then(if (depth) Modifier.pointerInput(density) {
                detectTransformGestures { _, pan, zoom, _ ->
                    if (progress.value > 0.98f) {
                        stop()
                        camera.value = camera.value.moved(pan / density, zoom)
                    }
                }
            } else Modifier)
            Canvas(Modifier.fillMaxWidth().height(maxOf(1.dp, step * (days.size / 7) + 76.dp * p)).clipToBounds().then(gesture)) {
                val scene = ActivityProjection(days, size, 44.dp.toPx(), p, camera.value)
                val path = Path()
                for (face in scene.faces) {
                    val day = days[face.index]
                    val band = ceil(day.level * 4).toInt().coerceIn(0, 4)
                    val outline = day.inPeriod && day.future
                    path.reset()
                    path.moveTo(face.points[0].x, face.points[0].y)
                    face.points.drop(1).forEach { path.lineTo(it.x, it.y) }
                    path.close()
                    drawPath(path, when { !day.inPeriod -> palette.canvas.copy(alpha = 0.45f); outline -> palette.canvas; else -> shades[band] })
                    if (face.shade > 0) drawPath(path, Color.Black.copy(alpha = face.shade))
                    if (outline || selected == day.date || day.inPeriod && day.sen < 0) {
                        drawPath(path, if (selected == day.date) palette.text else palette.muted, style = Stroke(
                            (if (selected == day.date) 1.5.dp else 0.8.dp).toPx(),
                            pathEffect = if (outline) PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 2.dp.toPx())) else null))
                    }
                    if (day.inPeriod && face.top && p < 0.65f && scene.scale >= 18.dp.toPx()) {
                        val words = text.measure(day.date.dayOfMonth.toString(), style = F.caption2.semi, maxLines = 1, softWrap = false)
                        val ink = if (band >= 3 && !outline) palette.onAction else if (day.future) palette.muted else palette.text
                        if (words.size.width <= scene.scale * 0.75f && words.size.height <= scene.scale * 0.75f) {
                            drawText(words, ink.copy(alpha = (1 - p / 0.65f).coerceAtLeast(0f)),
                                topLeft = face.center - Offset(words.size.width / 2f, words.size.height / 2f))
                        }
                    }
                }
            }
        }
    }
}

/** Same perspective and face ordering as iOS. Reverse drawing order is also the pick order. */
private class ActivityProjection(days: List<SpendingActivity.Day>, size: Size, maxStep: Float, p: Float, camera: ActivityCamera) {
    data class Face(val index: Int, val points: List<Offset>, val shade: Float, val top: Boolean) {
        val center get() = points.reduce(Offset::plus) / 4f
        fun contains(point: Offset) = points.indices.all { i ->
            val a = points[i]
            val b = points[(i + 1) % 4]
            (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) >= 0
        }
    }

    val faces: List<Face>
    val scale: Float

    init {
        val halfRows = (days.size / 7) / 2f
        val yaw = camera.yaw * p
        val pitch = camera.pitch * p
        val cy = cos(yaw); val sy = sin(yaw); val cp = cos(pitch); val sp = sin(pitch)
        val rise = ((p - 0.10f) / 0.90f).coerceIn(0f, 1f)
        val height = 2.8f * rise * rise * (3 - 2 * rise)
        val distance = 24f
        fun raw(x: Float, y: Float, z: Float): Offset {
            val v = x * sy + y * cy
            val factor = 1 / (1 - (v * sp + z * cp) * p / distance)
            return Offset((x * cy - y * sy) * factor, (v * cp - z * sp) * factor)
        }

        val bounds = listOf(-3.5f, 3.5f).flatMap { x -> listOf(-halfRows, halfRows).flatMap { y -> listOf(raw(x, y, 0f), raw(x, y, height)) } }
        val left = bounds.minOf { it.x }; val right = bounds.maxOf { it.x }
        val top = bounds.minOf { it.y }; val bottom = bounds.maxOf { it.y }
        val step = minOf(maxStep, size.width / 7)
        val padding = maxStep * 12 / 44 * p
        val zoom = step * (1 + (camera.zoom * 0.86f - 1) * p)
        scale = minOf(zoom, (size.width - padding) / maxOf(1f, right - left), (size.height - padding) / maxOf(1f, bottom - top)).coerceAtLeast(0f)
        fun project(x: Float, y: Float, z: Float): Offset {
            val q = raw(x, y, z)
            return Offset(size.width / 2 + (q.x - (left + right) / 2) * scale, size.height / 2 + (q.y - (top + bottom) / 2) * scale)
        }

        val eyeX = distance * sy * sp / maxOf(0.001f, p)
        val eyeY = distance * cy * sp / maxOf(0.001f, p)
        fun distanceToCell(index: Int): Float {
            val dx = index % 7 - 3 - eyeX
            val dy = index / 7 + 0.5f - halfRows - eyeY
            return dx * dx + dy * dy
        }

        faces = buildList {
            for (i in days.indices.sortedByDescending(::distanceToCell)) {
                val x = (i % 7 - 3).toFloat()
                val y = i / 7 + 0.5f - halfRows
                val edge = 0.43f
                val corners = listOf(Offset(x - edge, y - edge), Offset(x + edge, y - edge), Offset(x + edge, y + edge), Offset(x - edge, y + edge))
                val z = if (days[i].future) 0f else height * days[i].level
                val roof = corners.map { project(it.x, it.y, z) }
                if (z > 0f) {
                    val floor = corners.map { project(it.x, it.y, 0f) }
                    for (a in 0..3) {
                        val b = (a + 1) % 4
                        val u = floor[a]; val v = floor[b]; val w = roof[b]
                        if ((v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x) > 0)
                            add(Face(i, listOf(u, v, w, roof[a]), if (a % 2 == 0) 0.18f else 0.32f, false))
                    }
                }
                add(Face(i, roof, 0f, true))
            }
        }
    }
}
