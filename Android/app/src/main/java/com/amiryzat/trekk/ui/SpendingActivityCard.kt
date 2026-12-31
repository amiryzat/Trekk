package com.amiryzat.trekk.ui

import androidx.compose.animation.*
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
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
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
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.Money
import com.amiryzat.trekk.domain.ReportPeriod
import com.amiryzat.trekk.domain.SpendingActivity
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import java.time.LocalDate
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.sin

private val activityEasing = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)
private val weekdays = listOf("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun")

@Composable
fun SpendingActivityCard(activity: SpendingActivity, wave: MutableFloatState, open: (LocalDate) -> Unit) {
    var selected by rememberSaveable { mutableStateOf<String?>(null) }
    var depth by rememberSaveable { mutableStateOf(false) }
    var pageStart by rememberSaveable { mutableStateOf<String?>(null) }
    val index = activity.starts.indexOfFirst { it.toString() == pageStart }.takeIf { it >= 0 } ?: activity.starts.lastIndex
    val page = remember(activity, index) { activity.page(index) }
    val selectedDays = remember(page) { page.days.filter { it.selected } }
    val at = selectedDays.indexOfFirst { it.date.toString() == selected }
    val day = selectedDays.getOrNull(at)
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
    LaunchedEffect(page.start, page.end, page.monthly) { stopReset(); camera.value = ActivityCamera() }
    LaunchedEffect(activity.period) {
        if (selected?.let(LocalDate::parse)?.let { it !in activity.period } == true) selected = null
    }

    var visible by remember { mutableStateOf(false) }
    val front = LocalUi.current.top == null
    val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateFlow.collectAsState()
    val density = LocalDensity.current
    val window = LocalView.current
    val top = WindowInsets.statusBars.getTop(density)
    val bottom = WindowInsets.navigationBars.getBottom(density) + with(density) { (tabBarHeight + panelHeight).roundToPx() }
    LaunchedEffect(visible, lifecycle, front) {
        val from = wave.floatValue
        if (visible && front && lifecycle.isAtLeast(Lifecycle.State.RESUMED) && from < 1f) {
            animate(from, 1f, animationSpec = tween((840 * (1 - from)).toInt(), easing = LinearEasing)) { p, _ -> wave.floatValue = p }
        }
    }

    ReportCard("Spending Activity", gap = 10, trailing = {
        Segments(listOf(false, true), depth, { if (it) "3D" else "2D" }, Modifier.width(116.dp), inCard = true,
            icon = { symbolIcon(if (it) "shippingbox" else "square.grid.2x2") }) {
            if (depth != it) { depth = it; moveCamera(ActivityCamera(), 600) }
        }
    }) {
        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            RollingText(Money.format(activity.total), F.title3, c.text, maxLines = 1, least = 0.65f)
            Note(activity.title, Modifier.semantics {
                customActions = listOf(
                    CustomAccessibilityAction("Previous day") {
                        val date = selectedDays.getOrNull(if (at < 0) selectedDays.lastIndex else at - 1)
                        if (date != null) selected = date.date.toString()
                        date != null
                    },
                    CustomAccessibilityAction("Next day") {
                        val date = selectedDays.getOrNull(at + 1)
                        if (date != null) selected = date.date.toString()
                        date != null
                    }
                )
            })
        }
        if (activity.starts.size > 1) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                PageArrow(false, index > 0) { pageStart = activity.starts[index - 1].toString(); selected = null }
                Text("${page.start.show("MMM yyyy")} – ${page.end.minusDays(1).show("MMM yyyy")}", Modifier.weight(1f),
                    style = F.caption.semi, color = c.muted, textAlign = TextAlign.Center)
                PageArrow(true, index < activity.starts.lastIndex) { pageStart = activity.starts[index + 1].toString(); selected = null }
            }
        } else if (page.monthly && activity.period.kind != ReportPeriod.Kind.MONTH) {
            Text(page.start.show("MMMM yyyy"), style = F.caption.semi, color = c.muted)
        }
        AnimatedContent(page, Modifier.onGloballyPositioned {
            val shown = it.boundsInWindow()
            val threshold = if (page.rows > 7) 0.35f else 0.58f
            visible = it.size.height > 0 && minOf(shown.bottom, window.height.toFloat() - bottom) -
                maxOf(shown.top, top.toFloat()) >= it.size.height * threshold
        }, transitionSpec = { fadeIn(tween(240)) togetherWith fadeOut(tween(160)) },
            contentKey = { Triple(it.start, it.end, it.monthly) }, label = "activity calendar") { shown ->
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val chartHeight = if (shown.monthly) 22.dp + maxWidth / 7 * (0.625f * shown.rows) else 124.dp
                ActivityGraph(shown, day?.date, chartHeight, depth, camera, wave,
                    select = { if (it in activity.period) selected = it.toString() },
                    reset = { moveCamera(ActivityCamera()) }, stopReset = ::stopReset)
            }
        }
        val zoomed by remember(camera) { derivedStateOf { camera.value.zoom > 1.001f } }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Note("Less")
            for (band in 0..4) Box(Modifier.size(9.dp).background(lerp(c.raised, c.controlAccent, band / 4f * 0.76f), RoundedCornerShape(2.dp)))
            Note("More")
            Spacer(Modifier.weight(1f))
            if (depth || !page.monthly) {
                TextButton({
                    if (depth || zoomed) moveCamera(ActivityCamera())
                    else moveCamera(camera.value.copy(zoom = 2.6f,
                        focus = day?.let { (it.column + 0.5f) * 2 / page.columns - 1 } ?: 1f))
                }, contentPadding = PaddingValues(horizontal = 8.dp)) {
                    Text(if (depth || zoomed) "Reset view" else "Zoom in", style = F.caption.semi, color = c.apricot)
                }
            }
        }
        if (day != null) Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(2.dp)) {
                val count = "${day.count} ${if (day.count == 1) "transaction" else "transactions"}"
                val detail = if (day.future) "Future date · $count" else if (!day.tracked) "No tracked history" else count
                Note("${day.date.show("d MMM yyyy")} · $detail")
                RollingText(Money.format(day.sen), F.subhead.semi, c.text)
            }
            if (day.count > 0) TextButton({ open(day.date) }) { Text("Transactions", color = c.apricot, style = F.caption.semi) }
        }
    }
}

@Composable
private fun PageArrow(forward: Boolean, enabled: Boolean, action: () -> Unit) {
    IconButton(action, Modifier.size(44.dp, 36.dp), enabled = enabled) {
        Icon(painterResource(if (forward) R.drawable.ic_chevron_right else R.drawable.ic_chevron_left),
            if (forward) "Later months" else "Earlier months", tint = if (enabled) c.apricot else c.muted.copy(alpha = 0.35f))
    }
}

private data class ActivityCamera(val yaw: Float = 0.36f, val pitch: Float = 0.87f, val zoom: Float = 1f, val focus: Float = 0f) {
    fun moved(pan: Offset, viewport: Size, scale: Float, anchor: Float?, depth: Boolean, room: Float): ActivityCamera {
        val angle = yaw + if (depth) pan.x / maxOf(1f, viewport.width) * 1.35f else 0f
        val focus = when {
            zoom == 1f && anchor != null -> anchor
            !depth && room > 0 -> focus - pan.x / room
            else -> focus
        }
        return ActivityCamera(atan2(sin(angle), cos(angle)),
            (pitch + if (depth) pan.y / maxOf(1f, viewport.height) * 0.36f else 0f).coerceIn(0.32f, 1.20f),
            (zoom * scale).coerceIn(1f, if (depth) 2.8f else 3.2f), focus.coerceIn(-1f, 1f))
    }
}

@Composable
private fun ActivityGraph(page: SpendingActivity.Page, selected: LocalDate?, height: Dp, depth: Boolean,
    camera: MutableState<ActivityCamera>, wave: MutableFloatState, select: (LocalDate) -> Unit, reset: () -> Unit, stopReset: () -> Unit) {
    val progress = animateFloatAsState(if (depth) 1f else 0f, tween(600, easing = activityEasing), label = "activity depth")
    val density = LocalDensity.current.density
    val text = rememberTextMeasurer(cacheSize = 60)
    val palette = c
    val months = remember(page.labels, page.monthly) { page.labels.map { (index, date) -> index to date.show(if (page.monthly) "MMMM" else "MMM") } }
    val selectDay by rememberUpdatedState(select)
    val resetCamera by rememberUpdatedState(reset)
    val stop by rememberUpdatedState(stopReset)
    val amounts = remember(page.days) {
        buildMap<Any, Float> {
            for (day in page.days) {
                put(day.date, day.level)
                put(day.date to true, if (day.selected) 1f else 0f)
            }
        }
    }
    val glide = remember { Gliding() }
    remember(amounts) { glide.to(amounts, amounts) { _, _ -> 0f } }
    val clock = glide.clock
    LaunchedEffect(clock) { clock?.animateTo(1f, tween(340, easing = activityEasing)) }
    val modifier = Modifier.fillMaxWidth().height(height).clipToBounds()
        .pointerInput(page, depth, density) {
            fun pick(point: Offset): Boolean {
                val p = progress.value
                if (p in 0.02f..0.98f) return true
                val projection = ActivityProjection(page, Size(size.width.toFloat(), size.height.toFloat()), density, p, camera.value, glide)
                val index = projection.pick(point, depth) ?: return false
                val day = page.days[index]
                if (day.selected) selectDay(day.date)
                return true
            }
            detectTapGestures(onDoubleTap = if (depth) ({ if (!pick(it)) resetCamera() }) else null, onTap = { pick(it) })
        }
        .pointerInput(depth, page.columns, page.monthly, density) {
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
                    if (!dragging && ready && (depth || !page.monthly)) {
                        val slop = viewConfiguration.touchSlop
                        dragging = (multiple && abs(1 - magnification) * event.calculateCentroidSize(useCurrent = false) > slop) ||
                            (depth && travel.getDistance() > slop) ||
                            (!depth && camera.value.zoom > 1 && abs(travel.x) > slop && abs(travel.x) > abs(travel.y))
                    }
                    if (dragging && ready) {
                        stop()
                        val viewport = Size(size.width.toFloat(), size.height.toFloat())
                        val room = ActivityProjection.panRoom(viewport, page, camera.value.zoom, density)
                        val anchor = if (multiple) event.calculateCentroid(useCurrent = false).x * 2 / size.width - 1 else null
                        camera.value = camera.value.moved(if (multiple) Offset.Zero else pan, viewport, zoom, anchor, depth, room)
                        event.changes.forEach { if (it.positionChanged()) it.consume() }
                    }
                } while (event.changes.any { it.pressed })
            }
        }

    Box(modifier.drawWithCache {
        val p = progress.value.coerceIn(0f, 1f)
        val scene = ActivityProjection(page, size, density, p, camera.value, glide)
        val path = Path()
        val labelsAlpha = (1 - p / 0.42f).coerceAtLeast(0f)
        onDrawBehind {
            val reveal = wave.floatValue
            clipRect(scene.plot.left, scene.plot.top, scene.plot.right, scene.plot.bottom) {
                for (face in scene.faces) {
                    val day = page.days[face.index]
                    if (!face.bounds.overlaps(scene.plot)) continue
                    val start = 0.70f * (page.columns - 1 - day.column) / maxOf(1, page.columns - 1) + day.row % 4 * 0.012f
                    val t = ((reveal - start) / 0.25f).coerceIn(0f, 1f)
                    if (t <= 0f) continue
                    val eased = 1 - (1 - t) * (1 - t) * (1 - t)
                    val level = glide[day.date]
                    val weight = glide[day.date to true].coerceIn(0f, 1f)
                    val base = if (level < 0) lerp(palette.raised, palette.muted, minOf(0.35f, -level))
                        else lerp(palette.raised, palette.controlAccent, level.coerceIn(0f, 1f) * 0.76f * (0.38f + 0.62f * weight))
                    val tint = if (day.future && day.count == 0) palette.card
                        else lerp(base, palette.card, if (!day.tracked && day.count == 0) 0.72f else (1 - weight) * 0.32f)
                    val color = lerp(tint, Color.Black, face.shade).copy(alpha = eased)
                    val shrink = 0.65f + 0.35f * eased
                    val picked = selected == day.date
                    val outline = if (picked) palette.apricot else palette.hairline
                    val line = if (picked) Stroke(minOf(1.4.dp.toPx(), scene.scale * 0.20f))
                        else Stroke(0.65.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 2.dp.toPx())))
                    val border = picked || day.future && face.shade == 0f
                    if (p < 0.001f) {
                        val rect = Size(face.bounds.width * shrink, face.bounds.height * shrink)
                        val origin = face.bounds.center - Offset(rect.width / 2, rect.height / 2)
                        val radius = CornerRadius(minOf(4.dp.toPx(), rect.height * 0.16f))
                        drawRoundRect(color, origin, rect, radius)
                        if (border) drawRoundRect(outline.copy(alpha = eased), origin, rect, radius, style = line)
                    } else {
                        path.reset()
                        face.points.forEachIndexed { i, point ->
                            val q = face.center + (point - face.center) * shrink
                            if (i == 0) path.moveTo(q.x, q.y) else path.lineTo(q.x, q.y)
                        }
                        path.close()
                        drawPath(path, color)
                        if (border) drawPath(path, outline.copy(alpha = eased), style = line)
                    }
                    if (page.monthly && face.shade == 0f && labelsAlpha > 0) {
                        val label = text.measure(day.date.dayOfMonth.toString(), style = F.caption2.semi, maxLines = 1)
                        val ink = if (weight < 0.5f || day.future) palette.muted
                            else if (palette.dark && level > 0.73f) palette.onAction else palette.text
                        if (label.size.height <= face.bounds.height && label.size.width <= face.bounds.width) {
                            drawText(label, ink.copy(alpha = labelsAlpha * eased), face.center - Offset(label.size.width / 2f, label.size.height / 2f))
                        }
                    }
                }
            }

            if (labelsAlpha > 0) {
                val ink = palette.muted.copy(alpha = labelsAlpha)
                if (page.monthly) {
                    weekdays.forEachIndexed { i, name ->
                        val label = text.measure(name, style = F.caption2, maxLines = 1)
                        val x = scene.origin.x + (i + 0.5f) * scene.scale
                        drawText(label, ink, Offset(x - label.size.width / 2f, 9.dp.toPx() - label.size.height / 2f))
                    }
                    for ((row, name) in months) {
                        val label = text.measure(name, style = F.caption2.semi, maxLines = 1)
                        drawText(label, ink, Offset(scene.origin.x + 3.dp.toPx(),
                            scene.origin.y + (row + 0.5f) * scene.rowStep - label.size.height / 2f))
                    }
                } else {
                    for ((week, name) in months) {
                        val x = scene.origin.x + week * scene.scale
                        if (x >= 20.dp.toPx() && x < size.width - 5.dp.toPx()) {
                            val label = text.measure(name, style = F.caption2.semi.copy(fontSize = 8.sp, lineHeight = 9.sp), maxLines = 1)
                            drawText(label, ink, Offset(minOf(size.width - 18.dp.toPx(), x), scene.origin.y - label.size.height - 4.dp.toPx()))
                        }
                    }
                    weekdays.forEachIndexed { row, name ->
                        val label = text.measure(name, style = F.caption2.copy(fontSize = 7.sp, lineHeight = 8.sp), maxLines = 1)
                        drawText(label, ink, Offset(1.dp.toPx(), scene.origin.y + (row + 0.5f) * scene.rowStep - label.size.height / 2f))
                    }
                }
            }
        }
    })
}

/** Same date mesh, projection and face order as iOS. */
private class ActivityProjection(page: SpendingActivity.Page, size: Size, density: Float, p: Float, camera: ActivityCamera, levels: Gliding) {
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
    val rowStep: Float
    val origin: Offset
    private val days = page.days
    val plot = Rect((if (page.monthly) 0 else 22) * density * (1 - p), 20 * density * (1 - p), size.width, size.height)

    fun pick(point: Offset, depth: Boolean): Int? {
        if (!plot.contains(point) || scale <= 0 || rowStep <= 0) return null
        if (depth) return faces.asReversed().firstOrNull { it.bounds.contains(point) && it.contains(point) }?.index
        val x = floor((point.x - origin.x) / scale).toInt()
        val y = floor((point.y - origin.y) / rowStep).toInt()
        return days.indexOfFirst { it.column == x && it.row == y }.takeIf { it >= 0 }
    }

    init {
        val ratio = ratio(size, page, camera.zoom, density)
        val halfWidth = page.columns / 2f
        val halfHeight = page.rows * ratio / 2
        val yaw = camera.yaw * p; val pitch = camera.pitch * p
        val cy = cos(yaw); val sy = sin(yaw); val cp = cos(pitch); val sp = sin(pitch)
        val rise = ((p - 0.10f) / 0.90f).coerceIn(0f, 1f)
        val height = (if (page.monthly) 1.55f else 4.6f) * rise * rise * (3 - 2 * rise)
        val distance = if (page.monthly) 36f else 100f
        fun raw(x: Float, y: Float, z: Float): Offset {
            val v = x * sy + y * cy
            val factor = 1 / (1 - (v * sp + z * cp) * p / distance)
            return Offset((x * cy - y * sy) * factor, (v * cp - z * sp) * factor)
        }

        val bounds = listOf(-halfWidth, halfWidth).flatMap { x -> listOf(-halfHeight, halfHeight).flatMap { y -> listOf(raw(x, y, 0f), raw(x, y, height)) } }
        val left = bounds.minOf { it.x }; val right = bounds.maxOf { it.x }
        val top = bounds.minOf { it.y }; val bottom = bounds.maxOf { it.y }
        val width = (plot.width - 8 * density * p).coerceAtLeast(0f)
        val room = (plot.height - 8 * density * p).coerceAtLeast(0f)
        val fit = minOf(width / (right - left), room / (bottom - top))
        val zoomed = fit * camera.zoom
        scale = zoomed - maxOf(0f, zoomed - room / (2 * halfHeight)) * maxOf(0f, 1 - 4 * p)
        rowStep = scale * ratio
        val pan = maxOf(0f, (scale * (right - left) - width) / 2) * camera.focus
        val centerX = plot.center.x - pan
        val centerY = plot.center.y
        origin = Offset(centerX - halfWidth * scale, centerY - halfHeight * scale)
        fun project(x: Float, y: Float, z: Float): Offset {
            val q = raw(x, y, z)
            return Offset(centerX + (q.x - (left + right) / 2) * scale, centerY + (q.y - (top + bottom) / 2) * scale)
        }

        val eyeX = distance * sy * sp / maxOf(0.001f, p)
        val eyeY = distance * cy * sp / maxOf(0.001f, p)
        fun distanceToCell(index: Int): Float {
            val day = days[index]
            val dx = day.column + 0.5f - halfWidth - eyeX
            val dy = (day.row + 0.5f) * ratio - halfHeight - eyeY
            return dx * dx + dy * dy
        }
        val order = if (p < 0.001f) days.indices.toList() else days.indices.sortedByDescending(::distanceToCell)
        faces = buildList {
            for (i in order) {
                val day = days[i]
                val x = day.column + 0.5f - halfWidth
                val y = (day.row + 0.5f) * ratio - halfHeight
                val dx = if (page.monthly) 0.462f else 0.43f
                val dy = (if (page.monthly) 0.45f else 0.43f) * ratio
                val corners = listOf(Offset(x - dx, y - dy), Offset(x + dx, y - dy), Offset(x + dx, y + dy), Offset(x - dx, y + dy))
                val z = height * maxOf(0f, levels[day.date])
                val roof = corners.map { project(it.x, it.y, z) }
                if (z > 0f) {
                    val floor = corners.map { project(it.x, it.y, 0f) }
                    for (a in 0..3) {
                        val b = (a + 1) % 4
                        val u = floor[a]; val v = floor[b]; val w = roof[b]
                        if ((v.x - u.x) * (w.y - u.y) - (v.y - u.y) * (w.x - u.x) > 0)
                            add(Face(i, listOf(u, v, w, roof[a]), if (a % 2 == 0) 0.13f else 0.23f))
                    }
                }
                add(Face(i, roof, 0f))
            }
        }
    }

    companion object {
        private fun unit(size: Size, page: SpendingActivity.Page, density: Float) =
            maxOf(0f, (size.width - (if (page.monthly) 0 else 22) * density) / page.columns)

        private fun ratio(size: Size, page: SpendingActivity.Page, zoom: Float, density: Float) =
            if (page.monthly) 0.625f else maxOf(1f, 10.5f * density / maxOf(1f, unit(size, page, density) * zoom))

        fun panRoom(size: Size, page: SpendingActivity.Page, zoom: Float, density: Float): Float {
            if (page.monthly) return 0f
            val scale = minOf(unit(size, page, density) * zoom, (size.height - 20 * density) / (page.rows * ratio(size, page, zoom, density)))
            return maxOf(0f, (scale * page.columns - size.width + 22 * density) / 2)
        }
    }
}
