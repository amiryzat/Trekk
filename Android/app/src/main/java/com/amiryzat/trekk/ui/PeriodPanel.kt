package com.amiryzat.trekk.ui

import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.core.VisibilityThreshold
import androidx.compose.ui.unit.IntOffset
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitTouchSlopOrCancellation
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.toRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject
import java.time.LocalDate
import kotlin.math.abs
import kotlin.math.roundToInt

/** How much of the panel shows while it is closed, without the phone's navigation bar. */
val panelHeight = 92.dp

/** Kept as the text it would be saved as, so it survives Android closing the app. */
val filterSaver = androidx.compose.runtime.saveable.Saver<TransactionFilter, String>({ JSONObject().apply { FilterType.write(this, it) }.toString() }, { FilterType.read(JSONObject(it), newId()) })

/** Where the panel is. Only read while placing and drawing, so a moving panel rebuilds nothing. */
private class PanelMotion(page: PeriodPage) {
    /** 0 is closed, 1 is open. */
    val open = Animatable(0f)
    val page = Animatable(page.ordinal.toFloat())
    /** In pixels: from closed to open, and from one page to the next. */
    var lift = 1f
    var step = 1f
}
// The cards on Home move with the same one.
private val settle = spring(dampingRatio = 0.86f, stiffness = 280f, visibilityThreshold = 0.0005f)

/** Follows a finger from its first movement, which decides whether it goes sideways. The movement is counted from where it began. */
private suspend fun PointerInputScope.follow(start: (sideways: Boolean) -> Unit, move: (Offset) -> Unit, end: (Velocity) -> Unit) = awaitEachGesture {
    val down = awaitFirstDown(requireUnconsumed = false)
    var over = Offset.Zero
    val first = awaitTouchSlopOrCancellation(down.id) { change, past -> change.consume(); over = past } ?: return@awaitEachGesture
    // The panel moves under the finger, so positions in it say nothing. Steps do.
    val speed = VelocityTracker()
    speed.addPosition(down.uptimeMillis, Offset.Zero)
    speed.addPosition(first.uptimeMillis, over)
    start(abs(over.x) > abs(over.y))
    move(over)
    drag(first.id) { over += it.positionChange(); it.consume(); speed.addPosition(it.uptimeMillis, over); move(over) }
    end(speed.calculateVelocity())
}

/**
 * A page with its filters at the bottom: which days, with a swipe, and everything else when it is pulled up.
 * [count]: how many transactions are found now. [sorts]: whether the page has an order; Statistics adds everything up.
 * [rises]: the panel comes up once the page is nearly there.
 */
@Composable
fun FilterPanel(filter: TransactionFilter, count: Int, sorts: Boolean = false, rises: Boolean = false, onChange: (TransactionFilter) -> Unit, content: @Composable () -> Unit) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val today = Ledger.today()
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val haptic = LocalHapticFeedback.current
    var page by remember { mutableStateOf(filter.page(today)) }
    var open by remember { mutableStateOf(false) }
    val motion = remember { PanelMotion(page) }
    /** 1 is out of sight below. */
    val rise = remember { Animatable(if (rises) 1f else 0f) }
    LaunchedEffect(Unit) { if (rise.value > 0f) { delay(250); rise.animateTo(0f, settle) } }
    val scroll = rememberScrollState()
    /** The kind of filter whose choices show. */
    val unfolded = remember { mutableStateOf<String?>(null) }
    /** What each page shows. Swiping to it shows that again. */
    val kept = remember {
        mutableStateMapOf(PeriodPage.ROLLING to TransactionFilter(period = DatePeriod.LAST_30_DAYS), PeriodPage.CALENDAR to TransactionFilter(period = DatePeriod.THIS_MONTH),
            PeriodPage.CUSTOM to TransactionFilter(from = today.withDayOfMonth(1), to = today), page to TransactionFilter().withDates(filter))
    }
    // The filters are built once the page has arrived, so the first pull doesn't have to.
    var built by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(600); built = true }
    fun set(to: Boolean, speed: Float = motion.open.velocity) {
        if (!to) focus.clearFocus()
        open = to
        built = true
        scope.launch { motion.open.animateTo(if (to) 1f else 0f, settle, speed); if (!to) { scroll.scrollTo(0); unfolded.value = null } }
    }
    fun turn(to: PeriodPage, speed: Float = motion.page.velocity) { page = to; scope.launch { motion.page.animateTo(to.ordinal.toFloat(), settle, speed) } }
    fun choose(dates: TransactionFilter) { kept[page] = TransactionFilter().withDates(dates); onChange(filter.withDates(dates)) }
    val shown by rememberUpdatedState(filter)
    val change by rememberUpdatedState(onChange)
    var first by remember { mutableStateOf(true) }
    LaunchedEffect(page) {
        if (first) { first = false; return@LaunchedEffect }
        haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
        delay(300) // the list isn't built while the page still moves
        kept[page]?.let { if (!shown.hasDates(it)) change(shown.withDates(it)) }
    }
    // Changed by something else, such as a saved filter.
    LaunchedEffect(filter.period, filter.from, filter.to) {
        if (kept[page]?.hasDates(filter) == true) return@LaunchedEffect
        val to = filter.page(today)
        kept[to] = TransactionFilter().withDates(filter)
        turn(to)
    }
    BackHandler(open && ui.top === screen) { set(false) }
    if (screen == null) DisposableEffect(open) { ui.panelOpen = open; onDispose { ui.panelOpen = false } }

    val bar = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val inset = if (screen == null) 0.dp else bar // the tab bar lies under it
    val below = if (screen == null) bar + tabBarHeight else 0.dp
    val ime = WindowInsets.ime
    val status = WindowInsets.statusBars
    val fill = c.card
    val line = c.hairline
    Box(Modifier.fillMaxSize().clipToBounds()) {
        val change = LocalTabChange.current
        Box((if (open) Modifier.clearAndSetSemantics {} else Modifier).tabFade(change).then(if (change != null) Modifier.background(c.canvas) else Modifier)) { content() }
        Spacer(Modifier.fillMaxSize().tabFade(change).drawBehind { drawRect(Color.Black, alpha = 0.5f * motion.open.value.coerceIn(0f, 1f)) }.then(if (open) Modifier.pointerInput(Unit) { detectTapGestures { set(false) } } else Modifier))
        // Down behind the tab bar when the user goes to another tab, and up again when they come back.
        val away = with(LocalDensity.current) { (panelHeight + 4.dp).roundToPx() }
        val slides = if (change == null) Modifier else with(change) {
            Modifier.animateEnterExit(slideInVertically(spring(0.86f, 280f, IntOffset.VisibilityThreshold)) { away },
                slideOutVertically(spring(1f, 500f, IntOffset.VisibilityThreshold)) { away + (motion.open.value * motion.lift).roundToInt() })
        }
        Column(slides.layout { child, limits ->
            val head = (panelHeight + inset).roundToPx()
            // Open, it stands on the keyboard. Closed, the keyboard of the page's search covers it.
            val keyboard = maxOf(ime.getBottom(this) - below.roundToPx(), 0)
            val room = minOf((limits.maxHeight * 0.6f).roundToInt(), limits.maxHeight - keyboard - head - status.getTop(this) - 8.dp.roundToPx()).coerceAtLeast(0)
            motion.lift = maxOf(room + keyboard, 1).toFloat()
            val placed = child.measure(Constraints.fixed(limits.maxWidth, head + room))
            layout(limits.maxWidth, limits.maxHeight) { placed.placeWithLayer(0, limits.maxHeight - head) { translationY = -motion.open.value * (room + keyboard) + rise.value * (head + 4.dp.toPx()) } }
        }.drawBehind {
            // Reaches further down, for when it is pulled too far.
            val size = Size(size.width + 2.dp.toPx(), size.height + 600.dp.toPx())
            drawRoundRect(fill, Offset(-1.dp.toPx(), 0f), size, CornerRadius(26.dp.toPx()))
            drawRoundRect(line, Offset(-1.dp.toPx(), 0f), size, CornerRadius(26.dp.toPx()), Stroke(1.dp.toPx()))
        }.pointerInput(Unit) {}) {
            var sideways by remember { mutableStateOf(false) }
            var from by remember { mutableFloatStateOf(0f) }
            /** Past the end it only gives a little. */
            fun eased(value: Float, end: Float) = value.coerceIn(0f, end).let { it + DeckMath.give(value - it) / 2 }
            // Large text would push the periods out of their row.
            LimitedText(1.3f) {
                Column(Modifier.fillMaxWidth().height(panelHeight).pointerInput(Unit) {
                    follow({ sideways = it; from = if (it) motion.page.value else motion.open.value; built = true }, { by ->
                        scope.launch { if (sideways) motion.page.snapTo(eased(from - by.x / motion.step, 2f)) else motion.open.snapTo(eased(from - by.y / motion.lift, 1f)) }
                    }) { speed ->
                        if (sideways) {
                            val rate = -speed.x / motion.step
                            val start = from.roundToInt()
                            val turned = DeckMath.step(0f, motion.page.value - start, motion.page.value - start + rate * 0.2f)
                            turn(PeriodPage.entries[(start + turned).coerceIn(0, 2)], rate.coerceIn(-4f, 4f))
                        } else {
                            val rate = -speed.y / motion.lift
                            set(motion.open.value + rate * 0.2f > 0.5f, rate.coerceIn(-8f, 8f))
                        }
                    }
                }) {
                    val narrowed = filter.removing(FilterPart.Dates).isOn
                    Box(Modifier.fillMaxWidth().height(21.dp).clickable(null, null, onClickLabel = if (open) "Close" else "Open", role = Role.Button) { set(!open) }
                        .semantics { contentDescription = "Filters"; if (narrowed) stateDescription = "On" }, Alignment.Center) {
                        Spacer(Modifier.size(36.dp, 5.dp).clip(CircleShape).background(c.inactive))
                    }
                    val gap = with(LocalDensity.current) { 10.dp.toPx() }
                    Box(Modifier.padding(horizontal = 16.dp).fillMaxWidth().height(44.dp).onSizeChanged { motion.step = it.width + gap }.clip(CircleShape)) {
                        for (kind in PeriodPage.entries) Box(Modifier.fillMaxSize().graphicsLayer { translationX = (kind.ordinal - motion.page.value) * (size.width + gap) }
                            .clip(CircleShape).background(c.raised).then(if (kind == page) Modifier else Modifier.clearAndSetSemantics {})) {
                            when (kind) {
                                PeriodPage.ROLLING -> LimitedText(1.15f) { RollingPeriods(kept.getValue(kind).period) { choose(TransactionFilter(period = it)) } }
                                PeriodPage.CALENDAR -> CalendarPeriods(kept.getValue(kind), today, ::choose)
                                PeriodPage.CUSTOM -> OwnPeriod(kept.getValue(kind).days(today) ?: (today to today)) { a, b -> choose(TransactionFilter(from = a, to = b)) }
                            }
                        }
                    }
                    Row(Modifier.fillMaxWidth().height(27.dp).clearAndSetSemantics {
                        contentDescription = "Kind of period"
                        stateDescription = when (page) { PeriodPage.ROLLING -> "Last days"; PeriodPage.CALENDAR -> "Calendar"; PeriodPage.CUSTOM -> "Own dates" }
                        progressBarRangeInfo = ProgressBarRangeInfo(page.ordinal.toFloat(), 0f..2f, 1)
                        setProgress { turn(PeriodPage.entries[it.roundToInt().coerceIn(0, 2)]); true }
                    }, Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                        for (kind in PeriodPage.entries) {
                            val width by animateDpAsState(if (kind == page) 18.dp else 6.dp, spring(0.86f, 280f), label = "dot")
                            Box(Modifier.size(width, 6.dp).clip(CircleShape).background(if (kind == page) c.text else c.inactive))
                        }
                    }
                }
            }
            Box(Modifier.fillMaxWidth().weight(1f).graphicsLayer { alpha = (motion.open.value * 4).coerceIn(0f, 1f) }.then(if (open) Modifier else Modifier.clearAndSetSemantics {})) {
                // Closed, it waits until the page has come to rest: nobody sees it, and building it took part of the frame in which the list starts to move.
                val seen by remember { derivedStateOf { motion.open.value > 0f } }
                var options by remember { mutableStateOf(filter to count) }
                val isClosed = !open && !seen
                if (isClosed) LaunchedEffect(filter, count) { delay(1100); options = filter to count }
                else if (options != filter to count) options = filter to count
                val (filter, count) = options
                if (built) FilterOptions(filter, count, isClosed, sorts, onChange, scroll, unfolded, inset) { set(false) }
            }
        }
    }
}

@Composable
private fun LimitedText(most: Float, content: @Composable () -> Unit) =
    CompositionLocalProvider(LocalDensity provides LocalDensity.current.let { Density(it.density, minOf(it.fontScale, most)) }, content = content)

// MARK: Which days

@Composable
private fun RollingPeriods(chosen: DatePeriod?, onChoose: (DatePeriod) -> Unit) {
    val at = animateFloatAsState(DatePeriod.rolling.indexOf(chosen).coerceAtLeast(0).toFloat(), snappy(), label = "period")
    val fill = c.selected
    val edge = if (c.dark) null else c.amber
    Row(Modifier.fillMaxSize().padding(4.dp).drawBehind {
        val width = size.width / DatePeriod.rolling.size
        val start = Offset(at.value * width, 0f)
        drawRoundRect(fill, start, Size(width, size.height), CornerRadius(size.height / 2))
        if (edge != null) drawRoundRect(edge, start, Size(width, size.height), CornerRadius(size.height / 2), style = androidx.compose.ui.graphics.drawscope.Stroke(1.dp.toPx()))
    }.semantics { selectableGroup() }) {
        for (period in DatePeriod.rolling) {
            val on = period == chosen
            val ink by animateColorAsState(if (on) c.onSelected else c.text, snappy(), label = "period text")
            Box(Modifier.weight(1f).fillMaxHeight().clip(CircleShape).clickable(role = Role.RadioButton) { onChoose(period) }
                .semantics { selected = on; contentDescription = period.title }.padding(horizontal = 3.dp), Alignment.Center) {
                Fit(when (period) { DatePeriod.LAST_7_DAYS -> "7 days"; DatePeriod.LAST_30_DAYS -> "30 days"; DatePeriod.LAST_12_WEEKS -> "12 weeks"; DatePeriod.LAST_6_MONTHS -> "6 months"; else -> "1 year" },
                    F.caption.semi, ink, Modifier.clearAndSetSemantics {}, least = 0.65f)
            }
        }
    }
}

@Composable
private fun CalendarPeriods(dates: TransactionFilter, today: LocalDate, onChoose: (TransactionFilter) -> Unit) = Row(Modifier.fillMaxSize(), verticalAlignment = Alignment.CenterVertically) {
    val book = LocalBook.current
    val latest = remember(book, today) { maxOf(book.confirmed.firstOrNull()?.let { Ledger.day(it.occurredAt) } ?: today, today) }
    var menu by remember { mutableStateOf(false) }
    @Composable fun arrow(icon: Int, label: String, to: TransactionFilter?) = IconButton({ if (to != null) onChoose(to) }, enabled = to != null) {
        Icon(painterResource(icon), label, tint = if (to != null) c.text else c.muted.copy(alpha = 0.4f))
    }
    arrow(R.drawable.ic_chevron_left, "Earlier", dates.moved(-1, latest, today))
    Box(Modifier.weight(1f).fillMaxHeight()) {
        val title = dates.spanTitle(today)
        Row(Modifier.fillMaxSize().clickable(onClickLabel = "Change", role = Role.DropdownList) { menu = true }, Arrangement.Center, Alignment.CenterVertically) {
            Fit(title, F.subhead.semi, c.apricot, Modifier.weight(1f, false).semantics { liveRegion = LiveRegionMode.Polite })
            Icon(painterResource(R.drawable.ic_keyboard_arrow_down), null, Modifier.size(20.dp), c.apricot)
        }
        Menu(menu, { menu = false }, (currentPeriods + null).map { period ->
            val choice = TransactionFilter(period = period)
            MenuItem(period?.title ?: "All time", if (dates.hasDates(choice)) R.drawable.ic_check else R.drawable.ic_calendar_today) { onChoose(choice) }
        })
    }
    arrow(R.drawable.ic_chevron_right, "Later", dates.moved(1, latest, today))
}

@Composable
private fun OwnPeriod(days: Pair<LocalDate, LocalDate>, onChoose: (LocalDate, LocalDate) -> Unit) = Row(Modifier.fillMaxSize(), Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
    DateButton(days.first, to = days.second, label = "From", style = F.subhead.semi) { onChoose(it, days.second) }
    Text("–", Modifier.clearAndSetSemantics {}, style = F.subhead, color = c.muted)
    DateButton(days.second, from = days.first, label = "To", style = F.subhead.semi) { onChoose(days.first, it) }
}

// MARK: Everything else

/** What is on, each with its own way off. */
@Composable
fun FilterChips(filter: TransactionFilter, parts: List<Pair<FilterPart, String>>, modifier: Modifier = Modifier, onChange: (TransactionFilter) -> Unit) = Row(modifier, verticalAlignment = Alignment.CenterVertically) {
    val scroll = rememberScrollState()
    Row(Modifier.weight(1f).graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
        drawContent()
        val fade = minOf(14.dp.toPx(), size.width / 2)
        if (fade > 0 && scroll.canScrollBackward) drawRect(
            Brush.horizontalGradient(listOf(Color.Transparent, Color.Black), endX = fade),
            size = Size(fade, size.height), blendMode = BlendMode.DstIn
        )
        if (fade > 0 && scroll.canScrollForward) drawRect(
            Brush.horizontalGradient(listOf(Color.Black, Color.Transparent), startX = size.width - fade, endX = size.width),
            topLeft = Offset(size.width - fade, 0f), size = Size(fade, size.height), blendMode = BlendMode.DstIn
        )
    }.horizontalScroll(scroll), Arrangement.spacedBy(8.dp)) {
        for ((part, label) in parts) key(part) {
            Row(Modifier.clip(CircleShape).background(c.card).clickable(onClickLabel = "Remove filter", role = Role.Button) { onChange(filter.removing(part)) }.heightIn(min = 40.dp).padding(start = 14.dp, end = 10.dp),
                Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                Text(label, style = F.subhead, color = c.amber, maxLines = 1)
                Icon(painterResource(R.drawable.ic_close), null, Modifier.size(14.dp), c.muted)
            }
        }
    }
    IconButton({ onChange(TransactionFilter().withDates(filter)) }) { Icon(painterResource(R.drawable.ic_cancel_fill), "Clear filters", Modifier.size(20.dp), c.muted) }
}

/** Columns of the same width, also on a last line that isn't full. */
@Composable
private fun <T> Columns(items: List<T>, columns: Int, gap: Dp, modifier: Modifier = Modifier, cell: @Composable (T, Modifier) -> Unit) = Column(modifier, Arrangement.spacedBy(gap)) {
    for (line in items.chunked(columns)) Row(Modifier.height(IntrinsicSize.Max), Arrangement.spacedBy(gap)) {
        for (item in line) cell(item, Modifier.weight(1f).fillMaxHeight())
        repeat(columns - line.size) { Spacer(Modifier.weight(1f)) }
    }
}

/** One thing to choose, in [Columns]. The check has its room before it shows, so the name doesn't move. */
@Composable
private fun Cell(title: String, on: Boolean, role: Role, modifier: Modifier, icon: (@Composable () -> Unit)? = null, onTap: () -> Unit) =
    Row(modifier.heightIn(min = 44.dp).clip(RoundedCornerShape(12.dp)).background(if (on) c.amberWash else Color.Transparent).clickable(role = role, onClick = onTap).semantics { selected = on }.padding(8.dp, 6.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        icon?.invoke()
        Text(title, Modifier.weight(1f), style = F.subhead, color = c.text, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Box(Modifier.size(16.dp)) { if (on) Icon(painterResource(R.drawable.ic_check), null, tint = c.amber) }
    }

/** By then something that unfolds has as good as its full height. */
private const val foldMs = 380L

/** One kind of filter: its name and what is chosen. A tap shows the choices under it and closes the kind that was open. [below]: what they stay clear of at the bottom. */
@Composable
private fun Fold(title: String, choice: String, on: Boolean, unfolded: MutableState<String?>, below: Dp, content: @Composable () -> Unit) {
    val open = unfolded.value == title
    val turn by animateFloatAsState(if (open) 180f else 0f, snappy(), label = "arrow")
    val view = remember { BringIntoViewRequester() }
    // Only once it has its full height: before that there is nothing to scroll to.
    var size by remember { mutableStateOf(Size.Zero) }
    LaunchedEffect(open) { if (open) { delay(foldMs); view.bringIntoView(size.toRect()) } }
    // Saved filters can go away while it is open.
    DisposableEffect(Unit) { onDispose { if (unfolded.value == title) unfolded.value = null } }
    val under = with(LocalDensity.current) { below.toPx() }
    Column(Modifier.bringIntoViewRequester(view).onSizeChanged { size = Size(it.width.toFloat(), it.height + under) }) {
        Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { unfolded.value = title.takeIf { !open } }.semantics { stateDescription = if (open) "Expanded" else "Collapsed" }
            .heightIn(min = 50.dp).padding(16.dp, 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            val ink = if (on) c.amber else c.muted
            if (LocalDensity.current.fontScale >= 1.5f) Column(Modifier.weight(1f)) {
                Text(title, style = F.body, color = c.text)
                Text(choice, style = F.body, color = ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            } else {
                Text(title, style = F.body, color = c.text)
                Text(choice, Modifier.weight(1f), style = F.body, color = ink, textAlign = TextAlign.End, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Icon(painterResource(R.drawable.ic_keyboard_arrow_down), null, Modifier.size(20.dp).graphicsLayer { rotationZ = turn }, c.muted)
        }
        Unfold(open, content)
    }
}

/** Every filter but the dates, and the ones saved with a name. Every choice shows on the page behind at once. */
@Composable
private fun FilterOptions(filter: TransactionFilter, count: Int, isClosed: Boolean, sorts: Boolean, onChange: (TransactionFilter) -> Unit, scroll: ScrollState, unfolded: MutableState<String?>, inset: Dp, close: () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var name by remember { mutableStateOf("") }
    var least by remember { mutableStateOf("") }
    var most by remember { mutableStateOf("") }
    /** "12." on the way to "12.50" is 12. */
    fun sen(text: String) = Money.parse(text.removeSuffix("."))
    // Changed somewhere else.
    LaunchedEffect(filter.minSen, filter.maxSen) {
        if (sen(least) != filter.minSen) least = filter.minSen?.let(Money::plain).orEmpty()
        if (sen(most) != filter.maxSen) most = filter.maxSen?.let(Money::plain).orEmpty()
    }
    fun <T> Set<T>.toggled(item: T) = if (item in this) this - item else this + item
    val saved = remember(book) { book.items(FilterType).sortedBy { it.name.lowercase() } }
    val narrowed = filter.removing(FilterPart.Dates).isOn || filter.sort != TransactionSort.NEWEST
    Column(Modifier.verticalScroll(scroll).padding(start = 16.dp, end = 16.dp, bottom = 24.dp + inset), Arrangement.spacedBy(22.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            // A new one when the panel opens, or it would roll there from the count before.
            Box(Modifier.weight(1f)) { key(isClosed) { RollingText(TransactionFilter.count(count), F.subhead, c.muted, Modifier.semantics { liveRegion = LiveRegionMode.Polite }) } }
            TextButton({ onChange(TransactionFilter().withDates(filter)) }, enabled = narrowed) { Text("Clear", style = F.subhead, color = if (narrowed) c.amber else c.muted) }
        }
        val large = LocalDensity.current.fontScale >= 1.5f
        Columns(TransactionFilter.types, if (large) 2 else 4, 8.dp) { type, place ->
            val on = type in filter.types
            Box(place.heightIn(min = 42.dp).choiceBackground(on, CircleShape, c.raised).clickable(role = Role.Checkbox) { onChange(filter.copy(types = filter.types.toggled(type))) }
                .semantics { selected = on }.padding(8.dp, 6.dp), Alignment.Center) { Fit(type.label, F.subhead.semi, if (on) c.onSelected else c.text) }
        }
        Rows(Modifier.fillMaxWidth().card(fill = c.background), endInset = 16.dp) {
            // One column before a long word such as Entertainment would be cut in two.
            val columns = if (LocalDensity.current.fontScale > 1.1f) 1 else 2
            // Its icons and checks stand under the names and arrows of the rows.
            val inside = Modifier.padding(start = 6.dp, end = 6.dp, bottom = 8.dp)
            fun chosen(names: List<String>) = names.singleOrNull() ?: if (names.isEmpty()) "All" else "${names.size} chosen"
            if (book.accounts.isNotEmpty()) {
                val names = book.accounts.filter { it.id in filter.accountIds }.map { it.name }
                Fold("Accounts", chosen(names), names.isNotEmpty(), unfolded, inset + 12.dp) {
                    Columns(book.accounts, columns, 4.dp, inside) { account, place ->
                        Cell(account.name, account.id in filter.accountIds, Role.Checkbox, place, { CardLogo(account.style, 22.dp, c.badge, c.accentIcon) }) { onChange(filter.copy(accountIds = filter.accountIds.toggled(account.id))) }
                    }
                }
            }
            fun details(category: Category) = if (filter.subcategoryIds.isEmpty()) emptyList() else category.subcategories.filter { it.id in filter.subcategoryIds }
            /** As a whole or in part. */
            fun isChosen(category: Category) = category.id in filter.categoryIds || details(category).isNotEmpty()
            val names = book.categories.flatMap { if (it.id in filter.categoryIds) listOf(it.name) else details(it).map { one -> one.name } } + listOfNotNull("No category".takeIf { filter.noCategory })
            Fold("Categories", chosen(names), names.isNotEmpty(), unfolded, inset + 12.dp) {
                Column {
                    Columns(book.categories + null, columns, 4.dp, inside) { category, place ->
                        Cell(category?.name ?: "No category", if (category == null) filter.noCategory else isChosen(category), Role.Checkbox, place,
                            { Icon(painterResource(if (category == null) R.drawable.ic_help else symbolIcon(category.symbol)), null, Modifier.size(22.dp), c.muted) }) {
                            onChange(if (category == null) filter.copy(noCategory = !filter.noCategory)
                                else filter.copy(categoryIds = if (isChosen(category)) filter.categoryIds - category.id else filter.categoryIds + category.id, subcategoryIds = filter.subcategoryIds - details(category).map { it.id }.toSet()))
                        }
                    }
                    // Narrowing what was chosen: the whole category until one of its subcategories is tapped.
                    for (category in book.categories.filter { isChosen(it) && it.choices.isNotEmpty() }) key(category.id) {
                        Text(category.name, Modifier.padding(start = 16.dp, top = 6.dp, bottom = 4.dp).semantics { heading() }, style = F.caption.semi, color = c.muted)
                        Columns(category.choices, columns, 4.dp, inside) { one, place ->
                            Cell(one.name, one.id in filter.subcategoryIds, Role.Checkbox, place, { Icon(painterResource(symbolIcon(one.symbol(category))), null, Modifier.size(22.dp), c.muted) }) {
                                val chosen = filter.subcategoryIds.toggled(one.id)
                                onChange(filter.copy(subcategoryIds = chosen, categoryIds = if (category.subcategories.any { it.id in chosen }) filter.categoryIds - category.id else filter.categoryIds + category.id))
                            }
                        }
                    }
                }
            }
            val amount = filter.parts(book).find { it.first == FilterPart.Amount }?.second
            Fold("Amount", amount ?: "Any", amount != null, unfolded, inset + 12.dp) {
                Rows {
                    MoneyRow(least, "Lowest", "Lowest") { least = it; onChange(filter.copy(minSen = sen(it))) }
                    MoneyRow(most, "Highest", "Highest") { most = it; onChange(filter.copy(maxSen = sen(it))) }
                }
            }
            if (sorts) Fold("Sort", filter.sort.title, filter.sort != TransactionSort.NEWEST, unfolded, inset + 12.dp) {
                Columns(TransactionSort.entries, columns, 4.dp, inside) { sort, place -> Cell(sort.title, sort == filter.sort, Role.RadioButton, place) { onChange(filter.copy(sort = sort)) } }
            }
            if (saved.isNotEmpty() || narrowed) Fold("Saved filters", if (saved.isEmpty()) "None" else "${saved.size}", false, unfolded, inset + 12.dp) {
                val summary = filter.summary(book)
                Column {
                    Rows {
                        for (item in saved) key(item.id) {
                            val usable = item.known(book).let { if (sorts) it else it.copy(sort = TransactionSort.NEWEST) }
                            SwipeDelete(item.name, { ui.write("Couldn't delete") { deleteItem(item.id) } }, 0.dp) {
                                Column(Modifier.fillMaxWidth().background(c.background).clickable(role = Role.Button) { onChange(usable); close() }.padding(16.dp, 10.dp), Arrangement.spacedBy(3.dp)) {
                                    Text(item.name, style = F.body, color = c.text)
                                    Note(usable.summary(book))
                                }
                            }
                        }
                        if (narrowed) {
                            InputRow(name, "Name (optional)") { name = it }
                            ActionRow("Save Filter") {
                                val title = name.trim().ifEmpty { summary }
                                val item = filter.copy(id = saved.firstOrNull { it.name.equals(title, ignoreCase = true) }?.id ?: newId(), name = title)
                                ui.write("Couldn't save", { _: Unit -> name = "" }) { saveItem(FilterType, item) }
                            }
                        }
                    }
                    if (narrowed) Note("Keeps $summary. Using a name again replaces that filter.", Modifier.padding(start = 16.dp, end = 16.dp, bottom = 14.dp))
                }
            }
        }
    }
}
