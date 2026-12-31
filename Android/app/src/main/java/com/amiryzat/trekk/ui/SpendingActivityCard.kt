package com.amiryzat.trekk.ui

import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculateCentroidSize
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.amiryzat.trekk.domain.Money
import com.amiryzat.trekk.domain.SpendingActivity
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import java.time.LocalDate
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sin

private val activityEasing = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)
private val activityBands = floatArrayOf(0f, 0.28f, 0.45f, 0.63f, 0.82f)

@Composable
fun SpendingActivityCard(activity: SpendingActivity, wave: MutableFloatState) {
    var selected by rememberSaveable { mutableStateOf<String?>(null) }
    var depth by rememberSaveable { mutableStateOf(false) }
    val index = activity.days.indexOfFirst { it.inRange && it.date.toString() == selected }
    val day = activity.days.getOrNull(index)
    val camera = remember { mutableStateOf(ActivityCamera()) }
    val scope = rememberCoroutineScope()
    var resetting by remember { mutableStateOf<Job?>(null) }
    fun stopReset() { resetting?.cancel() }
    fun moveCamera(to: ActivityCamera, duration: Int = 320) {
        stopReset()
        val from = camera.value
        resetting = scope.launch {
            animate(0f, 1f, animationSpec = tween(duration, easing = activityEasing)) { p, _ ->
                camera.value = ActivityCamera(from.yaw + (to.yaw - from.yaw) * p, from.pitch + (to.pitch - from.pitch) * p,
                    from.zoom + (to.zoom - from.zoom) * p, from.focus + (to.focus - from.focus) * p)
            }
        }
    }

    Column(Modifier.fillMaxWidth().card(20.dp).padding(14.dp), Arrangement.spacedBy(8.dp)) {
        FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text("Spending Activity", Modifier.align(Alignment.CenterVertically).semantics { heading() }, style = F.headline, color = c.text)
            Segments(listOf(false, true), depth, { if (it) "3D" else "2D" }, Modifier.width(126.dp), inCard = true,
                icon = { symbolIcon(if (it) "shippingbox" else "square.grid.2x2") }) {
                if (depth != it) { depth = it; moveCamera(ActivityCamera(), 600) }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(Money.format(activity.total), style = F.title3, color = c.text)
            Note("${activity.start.show("d MMM yyyy")} – ${activity.today.show("d MMM yyyy")}")
        }
        ActivityGraph(activity, day?.date, depth, camera, wave, select = { selected = it.toString() },
            reset = { moveCamera(ActivityCamera()) }, stopReset = ::stopReset)
        val zoomed by remember(camera) { derivedStateOf { camera.value.zoom > 1.001f } }
        val reset = depth || zoomed
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Note("Less")
            for (band in 0..4) Box(Modifier.size(9.dp).background(lerp(c.raised, c.controlAccent, activityBands[band]), RoundedCornerShape(2.dp)))
            Note("More")
            Spacer(Modifier.weight(1f))
            TextButton({
                if (reset) moveCamera(ActivityCamera())
                else moveCamera(camera.value.copy(zoom = 2.6f, focus = if (index < 0) 1f else (index / 7 + 0.5f) * 2 / activity.weeks - 1))
            }, contentPadding = PaddingValues(horizontal = 8.dp)) {
                Text(if (reset) "Reset view" else "Zoom in", style = F.caption.semi, color = c.apricot)
            }
        }

        val caption: String
        val details: String
        val highest = activity.highest
        if (day != null) {
            caption = if (!day.tracked) "No tracked history" else "${day.count} ${if (day.count == 1) "transaction" else "transactions"}"
            details = "${day.date.show("d MMM yyyy")} · ${Money.format(day.sen)}"
        } else if (highest != null) {
            caption = "Highest spending day"
            details = "${highest.date.show("d MMM")} · ${Money.format(highest.sen)}"
        } else {
            caption = "Spending Activity"
            details = "No positive spending days"
        }
        val first = activity.days.indexOfFirst { it.inRange }
        val last = activity.days.indexOfLast { it.inRange }
        Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {
            liveRegion = LiveRegionMode.Polite
            customActions = listOf(
                CustomAccessibilityAction("Previous day") {
                    val date = activity.days.getOrNull(if (index < 0) last else index - 1)?.takeIf { it.inRange }
                    if (date != null) selected = date.date.toString()
                    date != null
                },
                CustomAccessibilityAction("Next day") {
                    val date = activity.days.getOrNull(if (index < 0) first else index + 1)?.takeIf { it.inRange }
                    if (date != null) selected = date.date.toString()
                    date != null
                }
            )
        }, Arrangement.spacedBy(2.dp)) {
            Note(caption)
            Text(details, style = F.subhead.semi, color = c.text)
        }
    }
}

private data class ActivityCamera(val yaw: Float = 0.36f, val pitch: Float = 0.87f, val zoom: Float = 1f, val focus: Float = 0f) {
    fun moved(pan: Offset, density: Float, scale: Float, anchor: Float?, depth: Boolean, room: Float): ActivityCamera {
        val angle = yaw + if (depth) pan.x / density * 0.012f else 0f
        val focus = when {
            zoom == 1f && anchor != null -> anchor
            !depth && room > 0 -> focus - pan.x / room
            else -> focus
        }
        return ActivityCamera(atan2(sin(angle), cos(angle)),
            (pitch + if (depth) pan.y / density * 0.008f else 0f).coerceIn(0.32f, 1.20f),
            (zoom * scale).coerceIn(1f, if (depth) 2.8f else 3.2f), focus.coerceIn(-1f, 1f))
    }
}

@Composable
private fun ActivityGraph(activity: SpendingActivity, selected: LocalDate?, depth: Boolean, camera: MutableState<ActivityCamera>, wave: MutableFloatState,
    select: (LocalDate) -> Unit, reset: () -> Unit, stopReset: () -> Unit) {
    val progress = animateFloatAsState(if (depth) 1f else 0f, tween(600, easing = activityEasing), label = "activity depth")
    var visible by remember { mutableStateOf(false) }
    val front = LocalUi.current.top == null
    val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateFlow.collectAsState()
    val density = LocalDensity.current
    val window = LocalView.current
    val top = WindowInsets.statusBars.getTop(density)
    val bottom = WindowInsets.navigationBars.getBottom(density) + with(density) { (tabBarHeight + panelHeight).roundToPx() }
    val text = rememberTextMeasurer(cacheSize = 24)
    val palette = c
    val shades = activityBands.map { lerp(palette.raised, palette.controlAccent, it) }
    val months = remember(activity) { activity.months.map { (week, date) -> week to date.show("MMM") } }
    val selectDay by rememberUpdatedState(select)
    val resetCamera by rememberUpdatedState(reset)
    val stop by rememberUpdatedState(stopReset)

    LaunchedEffect(visible, lifecycle, front) {
        val from = wave.floatValue
        if (visible && front && lifecycle.isAtLeast(Lifecycle.State.RESUMED) && from < 1f) {
            animate(from, 1f, animationSpec = tween((840 * (1 - from)).toInt(), easing = LinearEasing)) { p, _ -> wave.floatValue = p }
        }
    }
    val modifier = Modifier.fillMaxWidth().height(112.dp).background(palette.canvas, RoundedCornerShape(10.dp)).clipToBounds()
        .onGloballyPositioned {
            val shown = it.boundsInWindow()
            visible = it.size.height > 0 && minOf(shown.bottom, window.height.toFloat() - bottom) - maxOf(shown.top, top.toFloat()) >= it.size.height * 0.6f
        }
        .pointerInput(activity, depth, density.density) {
            fun pick(point: Offset): Boolean {
                val p = progress.value
                if (p in 0.02f..0.98f) return true
                val projection = ActivityProjection(activity, Size(size.width.toFloat(), size.height.toFloat()), density.density, p, camera.value)
                val index = projection.pick(point, depth) ?: return false
                val day = activity.days[index]
                if (!day.inRange) return false
                selectDay(day.date)
                return true
            }
            detectTapGestures(onDoubleTap = if (depth) ({ if (!pick(it)) resetCamera() }) else null, onTap = { pick(it) })
        }
        .pointerInput(depth, activity.weeks, density.density) {
            awaitEachGesture {
                awaitFirstDown(requireUnconsumed = false)
                var dragging = false
                var travel = Offset.Zero
                var magnification = 1f
                do {
                    val event = awaitPointerEvent()
                    if (event.changes.any { it.isConsumed }) break
                    val multiple = event.changes.count { it.pressed && it.previousPressed } > 1
                    val pan = event.calculatePan()
                    val zoom = event.calculateZoom()
                    travel += pan
                    magnification *= zoom
                    val ready = if (depth) progress.value > 0.98f else progress.value < 0.02f
                    if (!dragging && ready) {
                        val slop = viewConfiguration.touchSlop
                        dragging = (multiple && abs(1 - magnification) * event.calculateCentroidSize(useCurrent = false) > slop) ||
                            (depth && travel.getDistance() > slop) ||
                            (!depth && camera.value.zoom > 1 && abs(travel.x) > slop && abs(travel.x) > abs(travel.y))
                    }
                    if (dragging && ready) {
                        stop()
                        val viewport = Size(size.width.toFloat(), size.height.toFloat())
                        val room = ActivityProjection.panRoom(viewport, activity.weeks, camera.value.zoom, density.density)
                        val anchor = if (multiple) event.calculateCentroid(useCurrent = false).x * 2 / size.width - 1 else null
                        camera.value = camera.value.moved(if (multiple) Offset.Zero else pan, density.density, zoom, anchor, depth, room)
                        event.changes.forEach { if (it.positionChanged()) it.consume() }
                    }
                } while (event.changes.any { it.pressed })
            }
        }

    Box(modifier.drawWithCache {
        val p = progress.value.coerceIn(0f, 1f)
        val scene = ActivityProjection(activity, size, density.density, p, camera.value)
        val path = Path()
        onDrawBehind {
            val reveal = wave.floatValue
            clipRect(scene.plot.left, scene.plot.top, scene.plot.right, scene.plot.bottom) {
                for (face in scene.faces) {
                    val day = activity.days[face.index]
                    if (!face.bounds.overlaps(scene.plot)) continue
                    val start = 0.72f * (activity.weeks - 1 - face.index / 7) / maxOf(1, activity.weeks - 1) + face.index % 3 * 0.018f
                    val t = ((reveal - start) / 0.24f).coerceIn(0f, 1f)
                    if (t <= 0f) continue
                    val eased = 1 - (1 - t) * (1 - t) * (1 - t)
                    val band = ceil(day.level * 4).toInt().coerceIn(0, 4)
                    val alpha = eased * if (day.tracked) 1f else 0.26f
                    val color = shades[band].let {
                        if (face.shade > 0) lerp(it, Color.Black, face.shade)
                        else if (day.sen < 0) lerp(it, palette.muted, 0.32f) else it
                    }.copy(alpha = alpha)
                    val shrink = 0.65f + 0.35f * eased
                    val selectedDay = selected == day.date
                    val ink = palette.apricot.copy(alpha = alpha)
                    val stroke = Stroke(minOf(1.25.dp.toPx(), scene.scale * 0.22f))
                    if (p < 0.001f) {
                        val w = face.bounds.width * shrink
                        val origin = face.bounds.center - Offset(w / 2, w / 2)
                        val radius = CornerRadius(minOf(1.5.dp.toPx(), w * 0.18f))
                        drawRoundRect(color, origin, Size(w, w), radius)
                        if (selectedDay) drawRoundRect(ink, origin, Size(w, w), radius, style = stroke)
                    } else {
                        path.reset()
                        val center = face.center
                        face.points.forEachIndexed { i, point ->
                            val q = center + (point - center) * shrink
                            if (i == 0) path.moveTo(q.x, q.y) else path.lineTo(q.x, q.y)
                        }
                        path.close()
                        drawPath(path, color)
                        if (selectedDay) drawPath(path, ink, style = stroke)
                    }
                }
            }

            if (p < 0.32f) {
                val ink = palette.muted.copy(alpha = 1 - p / 0.32f)
                var previous = -100.dp.toPx()
                for ((week, name) in months) {
                    val x = scene.origin.x + week * scene.scale
                    if (x >= 22.dp.toPx() && x + 20.dp.toPx() < size.width && x - previous >= 18.dp.toPx()) {
                        val label = text.measure(name, style = F.caption2.semi.copy(fontSize = 8.sp, lineHeight = 9.sp), maxLines = 1)
                        drawText(label, ink, Offset(x, scene.origin.y - label.size.height - 4.dp.toPx()))
                        previous = x
                    }
                }
                for ((row, name) in listOf(0 to "Mon", 2 to "Wed", 4 to "Fri")) {
                    val label = text.measure(name, style = F.caption2.copy(fontSize = 7.sp, lineHeight = 8.sp), maxLines = 1)
                    drawText(label, ink, Offset(3.dp.toPx(), scene.origin.y + (row + 0.5f) * scene.scale - label.size.height / 2f))
                }
            }
        }
    })
}

/** Same annual mesh, projection and face order as iOS. */
private class ActivityProjection(activity: SpendingActivity, size: Size, density: Float, p: Float, camera: ActivityCamera) {
    class Face(val index: Int, val points: List<Offset>, val shade: Float) {
        val center = points.reduce(Offset::plus) / 4f
        val bounds = Rect(points.minOf { it.x }, points.minOf { it.y }, points.maxOf { it.x }, points.maxOf { it.y })
        fun contains(point: Offset) = points.indices.all { i ->
            val a = points[i]
            val b = points[(i + 1) % 4]
            (b.x - a.x) * (point.y - a.y) - (b.y - a.y) * (point.x - a.x) >= 0
        }
    }

    val faces: List<Face>
    val scale: Float
    val origin: Offset
    private val weeks = activity.weeks
    val plot = Rect(22 * density * (1 - p), 17 * density * (1 - p), size.width - 4 * density * (1 - p), size.height - 5 * density * (1 - p))

    fun pick(point: Offset, depth: Boolean): Int? {
        if (!plot.contains(point) || scale <= 0) return null
        if (depth) return faces.asReversed().firstOrNull { it.bounds.contains(point) && it.contains(point) }?.index
        val x = floor((point.x - origin.x) / scale).toInt()
        val y = floor((point.y - origin.y) / scale).toInt()
        return if (x in 0 until weeks && y in 0..6) x * 7 + y else null
    }

    init {
        val halfWeeks = weeks / 2f
        val halfRows = 3.5f
        val yaw = camera.yaw * p; val pitch = camera.pitch * p
        val cy = cos(yaw); val sy = sin(yaw); val cp = cos(pitch); val sp = sin(pitch)
        val rise = ((p - 0.10f) / 0.90f).coerceIn(0f, 1f)
        val height = 5.2f * rise * rise * (3 - 2 * rise)
        val distance = 88f
        fun raw(x: Float, y: Float, z: Float): Offset {
            val v = x * sy + y * cy
            val factor = 1 / (1 - (v * sp + z * cp) * p / distance)
            return Offset((x * cy - y * sy) * factor, (v * cp - z * sp) * factor)
        }

        val bounds = listOf(-halfWeeks, halfWeeks).flatMap { x -> listOf(-halfRows, halfRows).flatMap { y -> listOf(raw(x, y, 0f), raw(x, y, height)) } }
        val left = bounds.minOf { it.x }; val right = bounds.maxOf { it.x }
        val top = bounds.minOf { it.y }; val bottom = bounds.maxOf { it.y }
        val width = size.width - (26 - 16 * p) * density
        val room = size.height - (22 - 10 * p) * density
        val fit = minOf((1 - p) * flatScale(size, weeks, density) + p * 12 * density, width / (right - left), room / (bottom - top)).coerceAtLeast(0f)
        val zoomed = fit * camera.zoom
        scale = zoomed - maxOf(0f, zoomed - room / 7) * maxOf(0f, 1 - 4 * p)
        val pan = maxOf(0f, (scale * (right - left) - width) / 2) * camera.focus
        val centerX = size.width / 2 + 9 * density * (1 - p) - pan
        val centerY = size.height / 2 + 6 * density * (1 - p)
        origin = Offset(centerX - halfWeeks * scale, centerY - halfRows * scale)
        fun project(x: Float, y: Float, z: Float): Offset {
            val q = raw(x, y, z)
            return Offset(centerX + (q.x - (left + right) / 2) * scale, centerY + (q.y - (top + bottom) / 2) * scale)
        }

        val eyeX = distance * sy * sp / maxOf(0.001f, p)
        val eyeY = distance * cy * sp / maxOf(0.001f, p)
        fun distanceToCell(index: Int): Float {
            val dx = index / 7 + 0.5f - halfWeeks - eyeX
            val dy = index % 7 - 3 - eyeY
            return dx * dx + dy * dy
        }
        val order = if (p < 0.001f) activity.days.indices.toList() else activity.days.indices.sortedByDescending(::distanceToCell)
        faces = buildList {
            for (i in order) {
                val day = activity.days[i]
                if (!day.inRange) continue
                val x = i / 7 + 0.5f - halfWeeks
                val y = (i % 7 - 3).toFloat()
                val edge = 0.43f
                val corners = listOf(Offset(x - edge, y - edge), Offset(x + edge, y - edge), Offset(x + edge, y + edge), Offset(x - edge, y + edge))
                val z = height * day.level
                val roof = corners.map { project(it.x, it.y, z) }
                if (z > 0f) {
                    val floor = corners.map { project(it.x, it.y, 0f) }
                    for (a in 0..3) {
                        val b = (a + 1) % 4
                        val u = floor[a]; val v = floor[b]; val w = roof[b]
                        if ((v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x) > 0)
                            add(Face(i, listOf(u, v, w, roof[a]), if (a % 2 == 0) 0.16f else 0.29f))
                    }
                }
                add(Face(i, roof, 0f))
            }
        }
    }

    companion object {
        private fun flatScale(size: Size, weeks: Int, density: Float) =
            minOf(12 * density, (size.width - 26 * density) / weeks, (size.height - 22 * density) / 7).coerceAtLeast(0f)

        fun panRoom(size: Size, weeks: Int, zoom: Float, density: Float) =
            ((minOf(flatScale(size, weeks, density) * zoom, (size.height - 22 * density) / 7) * weeks - size.width + 26 * density) / 2).coerceAtLeast(0f)
    }
}
