package com.amiryzat.trekk.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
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
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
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
 */
@Composable
fun FilterPanel(filter: TransactionFilter, count: Int, sorts: Boolean = false, onChange: (TransactionFilter) -> Unit, content: @Composable () -> Unit) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val today = Ledger.today()
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val haptic = LocalHapticFeedback.current
    var page by remember { mutableStateOf(filter.page(today)) }
    var open by remember { mutableStateOf(false) }
    val motion = remember { PanelMotion(page) }
    val scroll = rememberScrollState()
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
        scope.launch { motion.open.animateTo(if (to) 1f else 0f, settle, speed); if (!to) scroll.scrollTo(0) }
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
        Box(if (open) Modifier.clearAndSetSemantics {} else Modifier) { content() }
        Spacer(Modifier.fillMaxSize().drawBehind { drawRect(Color.Black, alpha = 0.5f * motion.open.value.coerceIn(0f, 1f)) }.then(if (open) Modifier.pointerInput(Unit) { detectTapGestures { set(false) } } else Modifier))
        Column(Modifier.layout { child, limits ->
            val head = (panelHeight + inset).roundToPx()
            // Open, it stands on the keyboard. Closed, the keyboard of the page's search covers it.
            val keyboard = maxOf(ime.getBottom(this) - below.roundToPx(), 0)
            val room = minOf((limits.maxHeight * 0.6f).roundToInt(), limits.maxHeight - keyboard - head - status.getTop(this) - 8.dp.roundToPx()).coerceAtLeast(0)
            motion.lift = maxOf(room + keyboard, 1).toFloat()
            val placed = child.measure(Constraints.fixed(limits.maxWidth, head + room))
            layout(limits.maxWidth, limits.maxHeight) { placed.placeWithLayer(0, limits.maxHeight - head) { translationY = -motion.open.value * (room + keyboard) } }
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
                    Box(Modifier.fillMaxWidth().height(21.dp).clickable(null, null) { set(!open) }.clearAndSetSemantics {}, Alignment.Center) {
                        Spacer(Modifier.size(36.dp, 5.dp).clip(CircleShape).background(c.muted.copy(alpha = 0.45f)))
                    }
                    Row(Modifier.height(44.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(10.dp)) {
                        val gap = with(LocalDensity.current) { 10.dp.toPx() }
                        Box(Modifier.weight(1f).fillMaxHeight().onSizeChanged { motion.step = it.width + gap }.clip(CircleShape)) {
                            for (kind in PeriodPage.entries) Box(Modifier.fillMaxSize().graphicsLayer { translationX = (kind.ordinal - motion.page.value) * (size.width + gap) }
                                .clip(CircleShape).background(c.raised).then(if (kind == page) Modifier else Modifier.clearAndSetSemantics {})) {
                                when (kind) {
                                    PeriodPage.ROLLING -> LimitedText(1.15f) { RollingPeriods(kept.getValue(kind).period) { choose(TransactionFilter(period = it)) } }
                                    PeriodPage.CALENDAR -> CalendarPeriods(kept.getValue(kind), today, ::choose)
                                    PeriodPage.CUSTOM -> OwnPeriod(kept.getValue(kind).days(today) ?: (today to today)) { a, b -> choose(TransactionFilter(from = a, to = b)) }
                                }
                            }
                        }
                        val narrowed = filter.removing(FilterPart.Dates).isOn
                        Box(Modifier.size(44.dp).clip(CircleShape).background(c.raised).clickable(role = Role.Button, onClickLabel = if (open) "Close" else "Open") { set(!open) }.semantics { if (narrowed) stateDescription = "On" }, Alignment.Center) {
                            Icon(painterResource(R.drawable.ic_tune), "Filters", Modifier.size(22.dp), if (narrowed) c.amber else c.text)
                        }
                    }
                    Row(Modifier.fillMaxWidth().height(27.dp).clearAndSetSemantics {
                        contentDescription = "Kind of period"
                        stateDescription = when (page) { PeriodPage.ROLLING -> "Last days"; PeriodPage.CALENDAR -> "Calendar"; PeriodPage.CUSTOM -> "Own dates" }
                        progressBarRangeInfo = ProgressBarRangeInfo(page.ordinal.toFloat(), 0f..2f, 1)
                        setProgress { turn(PeriodPage.entries[it.roundToInt().coerceIn(0, 2)]); true }
                    }, Arrangement.spacedBy(7.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                        for (kind in PeriodPage.entries) {
                            val width by animateDpAsState(if (kind == page) 18.dp else 6.dp, label = "dot")
                            Box(Modifier.size(width, 6.dp).clip(CircleShape).background(if (kind == page) c.text else c.muted.copy(alpha = 0.35f)))
                        }
                    }
                }
            }
            Box(Modifier.fillMaxWidth().weight(1f).graphicsLayer { alpha = (motion.open.value * 4).coerceIn(0f, 1f) }.then(if (open) Modifier else Modifier.clearAndSetSemantics {})) {
                if (built) FilterOptions(filter, count, sorts, onChange, scroll, inset) { set(false) }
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
    val at = animateFloatAsState(DatePeriod.rolling.indexOf(chosen).coerceAtLeast(0).toFloat(), spring(0.86f, 400f), label = "period")
    val fill = c.actionFill
    Row(Modifier.fillMaxSize().padding(4.dp).drawBehind {
        val width = size.width / DatePeriod.rolling.size
        drawRoundRect(fill, Offset(at.value * width, 0f), Size(width, size.height), CornerRadius(size.height / 2))
    }.semantics { selectableGroup() }) {
        for (period in DatePeriod.rolling) {
            val on = period == chosen
            val ink by animateColorAsState(if (on) c.onRange else c.text, label = "period text")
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
    DateButton(days.first, to = days.second, label = "From") { onChoose(it, days.second) }
    Text("–", Modifier.clearAndSetSemantics {}, style = F.subhead, color = c.muted)
    DateButton(days.second, from = days.first, label = "To") { onChoose(days.first, it) }
}

// MARK: Everything else

/** What is on, each with its own way off. */
@Composable
fun FilterChips(filter: TransactionFilter, parts: List<Pair<FilterPart, String>>, modifier: Modifier = Modifier, onChange: (TransactionFilter) -> Unit) = Row(modifier, verticalAlignment = Alignment.CenterVertically) {
    Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) {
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

@Composable
private fun Part(title: String, boxed: Boolean = false, content: @Composable () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
    Text(title, Modifier.semantics { heading() }, style = F.subhead.semi, color = c.muted)
    if (boxed) Rows(Modifier.fillMaxWidth().card(fill = c.background), content = content) else content()
}

/** Every filter but the dates, and the ones saved with a name. Every choice shows on the page behind at once. */
@Composable
private fun FilterOptions(filter: TransactionFilter, count: Int, sorts: Boolean, onChange: (TransactionFilter) -> Unit, scroll: ScrollState, inset: Dp, close: () -> Unit) {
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
            Text(TransactionFilter.count(count), Modifier.weight(1f).semantics { liveRegion = LiveRegionMode.Polite }, style = F.subhead, color = c.muted)
            TextButton({ onChange(TransactionFilter().withDates(filter)) }, enabled = narrowed) { Text("Clear", style = F.subhead, color = if (narrowed) c.amber else c.muted) }
        }
        if (saved.isNotEmpty()) Part("Saved filters", true) {
            for (item in saved) key(item.id) {
                val usable = item.known(book).let { if (sorts) it else it.copy(sort = TransactionSort.NEWEST) }
                SwipeDelete(item.name, { ui.write("Couldn't delete") { deleteItem(item.id) } }) {
                    Column(Modifier.fillMaxWidth().background(c.background).clickable(role = Role.Button) { onChange(usable); close() }.padding(16.dp, 10.dp), Arrangement.spacedBy(3.dp)) {
                        Text(item.name, style = F.body, color = c.text)
                        Note(usable.summary(book))
                    }
                }
            }
        }
        Part("Type") { ToggleChips(TransactionFilter.types, { it in filter.types }, { it.label }, Modifier) { onChange(filter.copy(types = filter.types.toggled(it))) } }
        if (book.accounts.isNotEmpty()) Part("Accounts") { ToggleChips(book.accounts, { it.id in filter.accountIds }, { it.name }, Modifier) { onChange(filter.copy(accountIds = filter.accountIds.toggled(it.id))) } }
        Part("Categories") {
            ToggleChips(book.categories + null, { if (it == null) filter.noCategory else it.id in filter.categoryIds }, { it?.name ?: "No category" }, Modifier, { if (it == null) R.drawable.ic_help else symbolIcon(it.symbol) }) {
                onChange(if (it == null) filter.copy(noCategory = !filter.noCategory) else filter.copy(categoryIds = filter.categoryIds.toggled(it.id)))
            }
        }
        Part("Amount", true) {
            MoneyRow(least, "Lowest", "Lowest") { least = it; onChange(filter.copy(minSen = sen(it))) }
            MoneyRow(most, "Highest", "Highest") { most = it; onChange(filter.copy(maxSen = sen(it))) }
        }
        if (sorts) Part("Sort") { ToggleChips(TransactionSort.entries, { it == filter.sort }, { it.title }, Modifier) { onChange(filter.copy(sort = it)) } }
        if (narrowed) Column {
            val summary = filter.summary(book)
            Part("Save for later", true) {
                InputRow(name, "Name (optional)") { name = it }
                ActionRow("Save Filter") {
                    val title = name.trim().ifEmpty { summary }
                    val item = filter.copy(id = saved.firstOrNull { it.name.equals(title, ignoreCase = true) }?.id ?: newId(), name = title)
                    ui.write("Couldn't save", { _: Unit -> name = "" }) { saveItem(FilterType, item) }
                }
            }
            Note("Keeps $summary. Using a name again replaces that filter.", Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp))
        }
    }
}
