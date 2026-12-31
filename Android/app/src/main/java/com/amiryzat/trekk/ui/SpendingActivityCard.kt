package com.amiryzat.trekk.ui

import android.os.SystemClock
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculateZoom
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
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.pointerInput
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
import androidx.compose.ui.semantics.stateDescription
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
    val selectedDays = remember(page) { page.days.filter { it.inspectable } }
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
                    from.zoom + (to.zoom - from.zoom) * p, from.focus + (to.focus - from.focus) * p, from.focusY + (to.focusY - from.focusY) * p)
            }
        }
    }
    LaunchedEffect(page.start, page.end, activity.period) { stopReset(); camera.value = ActivityCamera() }
    LaunchedEffect(activity.period) {
        pageStart = null
        if (selected?.let(LocalDate::parse)?.let { it !in activity.period } == true) selected = null
    }

    var visible by remember { mutableStateOf(false) }
    val front = LocalUi.current.top == null
    val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateFlow.collectAsState()
    val density = LocalDensity.current
    val window = LocalView.current
    val top = WindowInsets.statusBars.getTop(density)
    val bottom = WindowInsets.navigationBars.getBottom(density) + with(density) { (tabBarHeight + panelHeight).roundToPx() }
    LaunchedEffect(wave, visible, lifecycle, front) {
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
                stateDescription = if (selectedDays.isEmpty()) "No available dates" else "Only elapsed dates in this period are available"
                customActions = if (selectedDays.isEmpty()) emptyList() else listOf(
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
        }
        BoxWithConstraints(Modifier.fillMaxWidth().onGloballyPositioned {
            val shown = it.boundsInWindow()
            visible = it.size.height > 0 && minOf(shown.bottom, window.height.toFloat() - bottom) -
                maxOf(shown.top, top.toFloat()) >= it.size.height * 0.45f
        }) {
            val width = maxWidth
            val bands = remember(page, width) { page.bands(width.value) }
            val amounts = remember(page) {
                buildMap<Any, Float> {
                    for (day in page.days) {
                        put(day.date, day.level)
                        put(day.date to true, if (day.selected) 1f else 0f)
                    }
                    for (label in page.labels) put(label.date.withDayOfMonth(1) to "label", if (label.emphasized) 1f else 0f)
                }
            }
            val glide = remember(wave) { Gliding() }
            remember(glide, amounts) { glide.to(amounts, amounts) { _, _ -> 0f } }
            val clock = glide.clock
            LaunchedEffect(clock) { clock?.animateTo(1f, tween(340, easing = activityEasing)) }
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                for ((index, band) in bands.withIndex()) key(index) {
                    val chartHeight = 17.dp + (width - 26.dp).coerceAtLeast(0.dp) / band.columns * 7
                    ActivityGraph(band, bands.firstOrNull { it.start != band.start }, activity.period, day?.date, chartHeight, depth, camera, wave, glide,
                        select = { if (it != day?.date && it in activity.period) selected = it.toString() },
                        reset = { moveCamera(ActivityCamera()) }, stopReset = ::stopReset)
                }
            }
        }
        val zoomed by remember(camera) { derivedStateOf { camera.value.zoom > 1.001f } }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Note("Less")
            for (band in 0..4) Box(Modifier.size(9.dp).background(lerp(c.raised, c.controlAccent, band / 4f * 0.76f), RoundedCornerShape(2.dp)))
            Note("More")
            Spacer(Modifier.weight(1f))
            if (depth || page.columns >= 10) {
                TextButton({
                    if (depth || zoomed) moveCamera(ActivityCamera())
                    else {
                        val focus = if (page.focused) day?.let { (it.column + 0.5f) * 2 / page.columns - 1 } ?: 0f else 1f
                        moveCamera(ActivityCamera(zoom = 2.6f, focus = focus))
                    }
                }, contentPadding = PaddingValues(horizontal = 8.dp)) {
                    Text(if (depth || zoomed) "Reset view" else "Zoom in", style = F.caption.semi, color = c.apricot)
                }
            }
        }
        if (day != null) Row(Modifier.heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
                Arrangement.spacedBy(2.dp)) {
                val count = day.count
                val countText = "$count ${if (count == 1) "transaction" else "transactions"}"
                Note(day.date.show("d MMMM yyyy"))
                Note(if (!day.tracked) "No tracked history" else countText)
                Text(Money.format(day.sen), style = F.subhead.semi, color = c.text)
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

private enum class ActivityTouch { PENDING, SCRUB, PAN, PINCH }

private data class ActivityCamera(val yaw: Float = 0.36f, val pitch: Float = 0.87f, val zoom: Float = 1f,
    val focus: Float = 0f, val focusY: Float = 0f) {
    fun moved(pan: Offset, viewport: Size, scale: Float, anchor: Offset?, depth: Boolean, room: Size): ActivityCamera {
        val angle = yaw + if (depth) pan.x / maxOf(1f, viewport.width) * 1.35f else 0f
        val x = when {
            zoom == 1f && anchor != null -> anchor.x
            !depth && room.width > 0 -> focus - pan.x / room.width
            else -> focus
        }
        val y = when {
            !depth && zoom == 1f && anchor != null -> anchor.y
            !depth && room.height > 0 -> focusY - pan.y / room.height
            else -> focusY
        }
        return ActivityCamera(atan2(sin(angle), cos(angle)),
            (pitch + if (depth) pan.y / maxOf(1f, viewport.height) * 0.36f else 0f).coerceIn(0.32f, 1.20f),
            (zoom * scale).coerceIn(1f, if (depth) 2.8f else 3.2f), x.coerceIn(-1f, 1f), y.coerceIn(-1f, 1f))
    }
}

@Composable
private fun ActivityGraph(page: SpendingActivity.Page, neighbor: SpendingActivity.Page?, period: ReportPeriod, selected: LocalDate?, height: Dp, depth: Boolean,
    camera: MutableState<ActivityCamera>, wave: MutableFloatState, glide: Gliding, select: (LocalDate) -> Unit, reset: () -> Unit, stopReset: () -> Unit) {
    val progress = animateFloatAsState(if (depth) 1f else 0f, tween(600, easing = activityEasing), label = "activity depth")
    val density = LocalDensity.current.density
    val text = rememberTextMeasurer(cacheSize = 60)
    val palette = c
    val months = remember(page.labels) { page.labels.map { it to it.date.show("MMM") } }
    val latestPage by rememberUpdatedState(page)
    val latestNeighbor by rememberUpdatedState(neighbor)
    val selection by rememberUpdatedState(selected)

    val selectDay by rememberUpdatedState(select)
    val resetCamera by rememberUpdatedState(reset)
    val stop by rememberUpdatedState(stopReset)
    val modifier = Modifier.fillMaxWidth().height(height).clipToBounds()
        .pointerInput(wave, period, page.start, page.end, depth, density) {
            var lastEmptyTap = Long.MIN_VALUE
            awaitEachGesture {
                val first = awaitFirstDown()
                val viewport = Size(size.width.toFloat(), size.height.toFloat())
                val ready = if (depth) progress.value > 0.98f else progress.value < 0.02f
                if (!ready) return@awaitEachGesture
                val current = latestPage
                val initial = ActivityProjection(current, viewport, density, progress.value, camera.value, glide)
                val adjacent = latestNeighbor
                val other by lazy { adjacent?.let { ActivityProjection(it, viewport, density, progress.value, camera.value, glide) } }
                val bandOffset = (viewport.height + 8 * density) * if (adjacent != null && adjacent.start > page.start) 1 else -1
                fun hit(point: Offset): SpendingActivity.Day? {
                    initial.pick(point, depth)?.let { return latestPage.days[it] }
                    val y = point.y - bandOffset
                    if (adjacent == null || y !in 0f..viewport.height) return null
                    return other?.pick(Offset(point.x, y), depth)?.let { adjacent.days[it] }
                }
                val firstDay = hit(first.position)
                val waits = depth || camera.value.zoom > 1f
                val holdUntil = first.uptimeMillis + 200
                var mode = ActivityTouch.PENDING
                var travel = Offset.Zero
                var pointer = first.position
                var selectedDate: LocalDate? = null
                fun inspect(position: Offset) {
                    val day = hit(position) ?: return
                    if (day.inspectable && selectedDate != day.date) {
                        selectedDate = day.date
                        selectDay(day.date)
                    }
                }

                if (!waits) inspect(first.position)
                while (true) {
                    val shouldHold = mode == ActivityTouch.PENDING && firstDay?.inspectable == true
                    val event = if (shouldHold) withTimeoutOrNull((holdUntil - SystemClock.uptimeMillis()).coerceAtLeast(1)) { awaitPointerEvent() } else awaitPointerEvent()
                    if (event == null) {
                        mode = ActivityTouch.SCRUB
                        stop()
                        inspect(pointer)
                        continue
                    }
                    val touch = event.changes.firstOrNull { it.id == first.id }
                    if (event.changes.any { it.isConsumed }) break
                    val fingers = event.changes.count { it.pressed }
                    if (mode == ActivityTouch.PINCH && fingers < 2) break
                    if (fingers >= 2) {
                        if (!depth && page.columns < 10) break
                        mode = ActivityTouch.PINCH
                        stop()
                        val anchor = event.calculateCentroid(useCurrent = false)
                        if (anchor != Offset.Unspecified) {
                            camera.value = camera.value.moved(Offset.Zero, viewport, event.calculateZoom(),
                                Offset(anchor.x * 2 / size.width - 1, anchor.y * 2 / size.height - 1), depth, Size.Zero)
                        }
                        event.changes.forEach { it.consume() }
                        continue
                    }
                    if (touch == null || !touch.pressed) {
                        if (mode == ActivityTouch.PENDING && touch != null) {
                            if (firstDay?.inspectable == true) { inspect(touch.position); touch.consume() }
                            else if (depth && firstDay == null) {
                                if (lastEmptyTap != Long.MIN_VALUE && touch.uptimeMillis - lastEmptyTap in 40L..300L) {
                                    resetCamera()
                                    lastEmptyTap = Long.MIN_VALUE
                                } else lastEmptyTap = touch.uptimeMillis
                            }
                        }
                        break
                    }
                    pointer = touch.position
                    val delta = touch.position - touch.previousPosition
                    travel += delta
                    val slop = viewConfiguration.touchSlop
                    if (mode == ActivityTouch.PENDING && travel.getDistance() > slop) {
                        mode = when {
                            waits -> ActivityTouch.PAN
                            abs(travel.y) > abs(travel.x) -> break
                            firstDay?.inspectable == true -> ActivityTouch.SCRUB
                            else -> break
                        }
                        stop()
                        if (mode == ActivityTouch.SCRUB) inspect(first.position)
                        touch.consume()
                        continue
                    }
                    when (mode) {
                        ActivityTouch.SCRUB -> { inspect(pointer); touch.consume() }
                        ActivityTouch.PAN -> {
                            val room = ActivityProjection.panRoom(viewport, camera.value.zoom, density)
                            camera.value = camera.value.moved(delta, viewport, 1f, null, depth, room)
                            touch.consume()
                        }
                        else -> Unit
                    }
                }
            }
        }

    Box(modifier.drawWithCache {
        val p = progress.value.coerceIn(0f, 1f)
        val scene = ActivityProjection(page, size, density, p, camera.value, glide)
        val path = Path()
        val labelsAlpha = (1 - p / 0.42f).coerceAtLeast(0f)
        val later = if (neighbor != null && neighbor.start > page.start) neighbor.days.size / 7 else 0
        val weeks = (page.days.size + (neighbor?.days?.size ?: 0)) / 7
        onDrawBehind {
            val reveal = wave.floatValue
            val neutral = lerp(palette.card, palette.raised, 0.25f)
            clipRect(scene.plot.left, scene.plot.top, scene.plot.right, scene.plot.bottom) {
                if (reveal < 1f) for (floor in scene.floors) {
                    if (!floor.bounds.overlaps(scene.plot)) continue
                    if (p < 0.001f) {
                        val radius = CornerRadius(minOf(4.dp.toPx(), floor.bounds.height * 0.16f))
                        drawRoundRect(neutral, floor.bounds.topLeft, floor.bounds.size, radius)
                    } else {
                        path.reset()
                        path.moveTo(floor.points[0].x, floor.points[0].y)
                        for (point in floor.points.drop(1)) path.lineTo(point.x, point.y)
                        path.close()
                        drawPath(path, neutral)
                    }
                }
                for (face in scene.faces) {
                    val day = page.days[face.index]
                    if (!face.bounds.overlaps(scene.plot)) continue
                    val start = 0.70f * (later + page.days.size / 7 - 1 - day.column) / maxOf(1, weeks - 1) + day.row % 4 * 0.012f
                    val t = ((reveal - start) / 0.25f).coerceIn(0f, 1f)
                    if (t <= 0f) continue
                    val eased = 1 - (1 - t) * (1 - t) * (1 - t)
                    val level = glide[day.date]
                    val weight = if (day.selected) glide[day.date to true].coerceIn(0f, 1f) else 0f
                    val base = if (level < 0) lerp(palette.raised, palette.muted, minOf(0.35f, -level))
                        else lerp(palette.raised, palette.controlAccent, level.coerceIn(0f, 1f) * 0.76f)
                    val includedTint = if (abs(level) < 0.001f && (day.future || !day.tracked))
                        lerp(palette.card, palette.raised, if (day.future) 0.47f else 0.76f) else base
                    val tint = lerp(neutral, includedTint, weight)
                    val color = lerp(tint, Color.Black, face.shade).copy(alpha = eased)
                    val shrink = 0.65f + 0.35f * eased
                    val border = selection == day.date
                    val outline = palette.text
                    val line = Stroke(minOf(1.25.dp.toPx(), scene.scale * 0.17f))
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
                }
            }

            if (labelsAlpha > 0) {
                val ink = palette.muted.copy(alpha = labelsAlpha)
                var lastLabel = Float.NEGATIVE_INFINITY
                for ((month, name) in months) {
                    val position = scene.origin.x + month.column * scene.scale
                    val x = minOf(position, size.width - 18.dp.toPx())
                    if (x >= 25.dp.toPx() && position < size.width && x - lastLabel >= 23.dp.toPx()) {
                        val label = text.measure(name, style = F.caption2.semi.copy(fontSize = 9.sp, lineHeight = 10.sp), maxLines = 1)
                        val contrast = if (page.focused) glide[month.date.withDayOfMonth(1) to "label"].coerceIn(0f, 1f) else 0f
                        drawText(label, lerp(ink, palette.text.copy(alpha = labelsAlpha), contrast * 0.75f),
                            Offset(x, 14.dp.toPx() - label.size.height))
                        lastLabel = x
                    }
                }
                weekdays.forEachIndexed { row, name ->
                    val y = scene.origin.y + (row + 0.5f) * scene.rowStep
                    if (y >= scene.plot.top + 4.dp.toPx() && y <= scene.plot.bottom - 4.dp.toPx()) {
                        val font = minOf(9f, scene.rowStep / density - 1).coerceAtLeast(1f)
                        val label = text.measure(name, style = F.caption2.copy(fontSize = font.sp, lineHeight = font.sp), maxLines = 1)
                        drawText(label, ink, Offset(1.dp.toPx(), y - label.size.height / 2f))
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
    val floors: List<Face>
    val scale: Float
    val rowStep: Float
    val origin: Offset
    private val days = page.days
    val plot = Rect(26 * density * (1 - p), 17 * density * (1 - p), size.width, size.height)

    fun pick(point: Offset, depth: Boolean): Int? {
        if (!plot.contains(point) || scale <= 0 || rowStep <= 0) return null
        if (depth) return faces.asReversed().firstOrNull { it.bounds.contains(point) && it.contains(point) }?.index
        val x = floor((point.x - origin.x) / scale).toInt()
        val y = floor((point.y - origin.y) / rowStep).toInt()
        val index = x * 7 + y
        return if (x in 0 until days.size / 7 && y in 0..6 && !days[index].placeholder) index else null
    }

    init {
        val halfWidth = page.columns / 2f
        val halfHeight = 3.5f
        val yaw = camera.yaw * p; val pitch = camera.pitch * p
        val cy = cos(yaw); val sy = sin(yaw); val cp = cos(pitch); val sp = sin(pitch)
        val rise = ((p - 0.10f) / 0.90f).coerceIn(0f, 1f)
        val height = minOf(4.6f, 1.1f + page.columns * 0.12f) * rise * rise * (3 - 2 * rise)
        val distance = maxOf(36f, page.columns * 2f)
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
        scale = fit * camera.zoom
        rowStep = scale
        val pan = maxOf(0f, (scale * (right - left) - width) / 2) * camera.focus
        val centerX = plot.center.x - pan
        val centerY = plot.center.y - maxOf(0f, (scale * (bottom - top) - room) / 2) * camera.focusY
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
            val dy = day.row + 0.5f - halfHeight - eyeY
            return dx * dx + dy * dy
        }
        val order = if (p < 0.001f) days.indices.toList() else days.indices.sortedByDescending(::distanceToCell)
        val baseFaces = mutableListOf<Face>()
        faces = buildList {
            for (i in order) {
                val day = days[i]
                if (day.placeholder) continue
                val x = day.column + 0.5f - halfWidth
                val y = day.row + 0.5f - halfHeight
                val dx = 0.44f
                val dy = 0.44f
                val corners = listOf(Offset(x - dx, y - dy), Offset(x + dx, y - dy), Offset(x + dx, y + dy), Offset(x - dx, y + dy))
                val z = if (day.selected) height * maxOf(0f, levels[day.date]) else 0f
                val floor = corners.map { project(it.x, it.y, 0f) }
                val roof = if (z > 0f) corners.map { project(it.x, it.y, z) } else floor
                baseFaces += Face(i, floor, 0f)
                if (z > 0f) {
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
        floors = baseFaces
    }

    companion object {
        fun panRoom(size: Size, zoom: Float, density: Float) =
            Size(maxOf(0f, (size.width - 26 * density) * (zoom - 1) / 2),
                maxOf(0f, (size.height - 17 * density) * (zoom - 1) / 2))
    }
}
