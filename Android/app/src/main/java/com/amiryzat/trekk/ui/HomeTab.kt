package com.amiryzat.trekk.ui

import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.YearMonth
import kotlin.math.abs
import kotlin.math.roundToInt

private enum class Tab(val label: String, val icon: Int) {
    HOME("Home", R.drawable.ic_home_fill), TRANSACTIONS("Transactions", R.drawable.ic_list_alt), ADD("Add", R.drawable.ic_add), GOALS("Goals", R.drawable.ic_target), MORE("More", R.drawable.ic_more_horiz)
}

@Composable
fun Root(dark: Boolean, setDark: (Boolean) -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var tab by rememberSaveable { mutableStateOf(Tab.HOME) }
    var slide by remember { mutableStateOf(false) }
    val kept = rememberSaveableStateHolder()
    val go = { to: Tab, sliding: Boolean -> slide = sliding; tab = to }
    // Back from another tab goes Home first, as Android apps do.
    androidx.activity.compose.BackHandler(tab != Tab.HOME) { go(Tab.HOME, false) }
    Stack(ui) {
        Column(Modifier.fillMaxSize().background(c.canvas)) {
            AnimatedContent(tab, Modifier.weight(1f), {
                if (slide) (slideInHorizontally(tween(270)) { it } togetherWith slideOutHorizontally(tween(270)) { -it / 5 }) else (fadeIn(tween(120)) togetherWith fadeOut(tween(90)))
            }, label = "tab") { shown ->
                kept.SaveableStateProvider(shown.name) {
                    Box(Modifier.fillMaxSize().background(c.canvas).glow()) {
                        when (shown) {
                            Tab.HOME -> HomeTab({ go(Tab.TRANSACTIONS, true) }, { go(Tab.MORE, false) })
                            Tab.TRANSACTIONS -> TransactionsTab()
                            Tab.GOALS -> GoalsTab()
                            Tab.MORE -> MoreTab(dark, setDark)
                            Tab.ADD -> {}
                        }
                    }
                }
            }
            Row(Modifier.fillMaxWidth().background(if (c.dark) Color(0xFF0E0E0E) else c.card).topLine(c.hairline).navigationBarsPadding().height(66.dp).padding(horizontal = 8.dp).semantics { selectableGroup() },
                verticalAlignment = Alignment.CenterVertically) {
                for (item in Tab.entries) Box(Modifier.weight(1f).fillMaxHeight().clip(CircleShape).clickable(role = if (item == Tab.ADD) Role.Button else Role.Tab, onClickLabel = item.label) {
                    if (item != Tab.ADD) go(item, false)
                    else if (book.accounts.isEmpty()) go(Tab.HOME, false) // Home says to add an account first
                    else ui.push(form = true) { TransactionForm() }
                }.semantics { if (item != Tab.ADD) selected = item == tab; contentDescription = item.label }, Alignment.Center) {
                    val on = item == tab
                    Box(Modifier.size(if (item == Tab.ADD) 52.dp else 60.dp, if (item == Tab.ADD) 44.dp else 34.dp).clip(CircleShape)
                        .background(if (item == Tab.ADD) c.actionFill else if (on) c.amberWash else Color.Transparent), Alignment.Center) {
                        Icon(painterResource(item.icon), null, Modifier.size(26.dp), if (item == Tab.ADD) c.onAction else if (on) c.controlAccent else c.muted)
                    }
                }
            }
        }
    }
}

/** The soft orange light in the top right corner, in Dark only. */
@Composable
fun Modifier.glow(): Modifier = if (!c.dark) this else drawBehind {
    drawRect(Brush.radialGradient(0f to Color(0xFFE8742E).copy(alpha = 0.55f), 0.5f to Color(0xFF8A2A0C).copy(alpha = 0.28f), 1f to Color.Transparent,
        center = Offset(size.width, 0f), radius = 340.dp.toPx()))
}

fun Modifier.topLine(color: Color) = drawBehind { drawLine(color, Offset.Zero, Offset(size.width, 0f), 1f) }

/** The scrolling list of a main tab. */
@Composable
fun TabList(state: LazyListState = rememberLazyListState(), gap: Dp = 20.dp, content: LazyListScope.() -> Unit) = LazyColumn(Modifier.fillMaxSize().statusBarsPadding(), state,
    PaddingValues(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 28.dp), verticalArrangement = Arrangement.spacedBy(gap), content = content)

@Composable
fun TabTitle(title: String, actions: @Composable RowScope.() -> Unit = {}) = Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
    Text(title, Modifier.weight(1f).semantics { heading() }, style = F.largeTitle, color = c.text)
    actions()
}

/** Escapes the list's side padding. */
private fun Modifier.bleed(side: Dp) = layout { child, limits ->
    val extra = side.roundToPx() * 2
    val placed = child.measure(limits.copy(minWidth = limits.maxWidth + extra, maxWidth = limits.maxWidth + extra))
    layout(limits.maxWidth, placed.height) { placed.place(-extra / 2, 0) }
}

private class CardData(val title: String, val subtitle: String, val icon: Int, val balance: Long, val spending: Long, val income: Long)

@Composable
private fun HomeTab(onSeeAll: () -> Unit, onProfile: () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val month = YearMonth.from(today)
    val totals = remember(book, month) { Ledger.totals(book.confirmed, month) }
    TabList {
        item("header") {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(when (kl(System.currentTimeMillis()).hour) { in 5..11 -> "GOOD MORNING"; in 12..17 -> "GOOD AFTERNOON"; else -> "GOOD EVENING" }, style = F.caption.spaced, color = c.muted)
                    Text("Home", Modifier.semantics { heading() }, style = F.largeTitle.semi, color = c.text)
                }
                Box(Modifier.size(46.dp).clip(CircleShape).background(c.card).border(1.dp, c.hairline, CircleShape).clickable(role = Role.Button) { ui.push { ReviewPage() } }, Alignment.Center) {
                    val waiting = book.review.isNotEmpty()
                    Icon(painterResource(if (waiting) R.drawable.ic_notifications_unread_fill else R.drawable.ic_notifications), if (waiting) "Review inbox, ${book.review.size} waiting" else "Review inbox",
                        Modifier.size(24.dp), if (waiting) c.amber else c.text)
                }
                Box(Modifier.size(46.dp).clip(CircleShape).clickable(role = Role.Button, onClickLabel = "Open More", onClick = onProfile).semantics { contentDescription = "Profile" }) { Avatar(book.profile, 46.dp) }
            }
        }
        if (book.accounts.isNotEmpty()) item("cards") {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("My Cards", Modifier.weight(1f).semantics { heading() }, style = F.title2, color = c.text)
                    Text("See All", Modifier.clip(CircleShape).clickable(role = Role.Button) { ui.push { AccountsPage() } }.padding(10.dp, 8.dp), style = F.subhead.semi, color = c.apricot)
                }
                CardDeck(remember(book, month) { accountCards(book, month) })
            }
        }
        item("overview") {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(Modifier.height(IntrinsicSize.Min), Arrangement.spacedBy(12.dp)) {
                    Metric("Total Income", totals.incomeSen, R.drawable.ic_arrow_downward, c.accentIcon, c.incomeMetric, Modifier.weight(1f).fillMaxHeight())
                    Metric("Expenses", totals.spendingSen, R.drawable.ic_arrow_upward, c.expenseIcon, c.expenseMetric, Modifier.weight(1f).fillMaxHeight())
                }
                book.budgets.find { it.categoryId == null }?.let { BudgetPlan.status(it, today, book.confirmed) }?.takeIf { !it.isRestDay }?.let { Metric(if (it.period == RepeatCycle.MONTHLY) "Budget Remaining" else "Budget Left " + it.`when`.split(" ").joinToString(" ") { w -> w.replaceFirstChar(Char::uppercase) }, it.remainingSen, R.drawable.ic_speed, c.income, c.income.copy(alpha = 0.14f), Modifier.fillMaxWidth()) }
            }
        }
        item("bills") {
            val (total, left) = remember(book, month) {
                val bills = BillsMonth(month, book.subscriptions, book.transactions)
                val tracked = book.purchases.filter { it.tracksInBills }.map { it.id }.toSet()
                val lines = book.ledger.lines.filter { it.purchaseId in tracked && YearMonth.from(it.due) == month }
                (bills.totalSen + lines.sumOf { it.amountSen }) to (bills.remainingSen + lines.sumOf { it.remainingSen })
            }
            LinkCard(R.drawable.ic_event_available, "Bills", "${Money.format(left)} remaining of ${Money.format(total)} this month", true) { ui.push { BillsPage() } }
        }
        if (book.payLaterAccounts.isNotEmpty()) item("debt") {
            val next = book.ledger.nextBill
            val status = next?.status(today)
            val late = status == BillStatus.OVERDUE
            LinkCard(R.drawable.ic_calendar_clock, "Bills & Debt", next?.let { "${Money.format(book.ledger.outstandingSen)} PayLater debt · next ${Money.format(it.remainingSen)} ${if (late) "overdue" else "due ${it.due.dayText}"}" }
                ?: "No PayLater debt", late || status == BillStatus.DUE_TODAY, late) { ui.push { DebtPage() } }
        }
        item("trend") { Trend() }
        if (book.confirmed.isEmpty()) item("empty") {
            val none = book.accounts.isEmpty()
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Empty(if (none) "Add an account first" else "No transactions yet", if (none) R.drawable.ic_account_balance else R.drawable.ic_inbox,
                    if (none) "Add the account you pay from, then come back to log a transaction." else "Tap + to log your first one.")
                if (none) BigButton("Add account", icon = R.drawable.ic_add) { ui.push(form = true) { AccountForm() } }
            }
        } else item("recent") {
            Column(Modifier.card(24.dp).padding(20.dp), Arrangement.spacedBy(10.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Recent Activity", Modifier.weight(1f).semantics { heading() }, style = F.title3, color = c.text)
                    Row(Modifier.clip(CircleShape).clickable(role = Role.Button, onClickLabel = "View history", onClick = onSeeAll).padding(8.dp, 6.dp), Arrangement.spacedBy(2.dp), Alignment.CenterVertically) {
                        Text("View", style = F.subhead.semi, color = c.apricot)
                        Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(18.dp), c.apricot)
                    }
                }
                Column { for (t in book.confirmed.take(5)) key(t.id) { TransactionRow(t, showDate = true) } }
            }
        }
    }
}

@Composable
private fun LinkCard(icon: Int, title: String, text: String, highlighted: Boolean, warn: Boolean = false, onClick: () -> Unit) =
    Row(Modifier.card(18.dp).fillMaxWidth().clickable(onClick = onClick).padding(14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        IconBadge(icon, highlighted)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) { Text(title, style = F.headline, color = c.text); Note(text, color = if (warn) c.warning else c.muted) }
        Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(18.dp), c.apricot)
    }

@Composable
private fun Metric(title: String, sen: Long, icon: Int, color: Color, fill: Color, modifier: Modifier) = Column(modifier.card(18.dp).padding(16.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp)) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title.uppercase(), Modifier.weight(1f), style = F.caption2.spaced, color = c.muted)
        Box(Modifier.size(32.dp).clip(CircleShape).background(fill), Alignment.Center) { Icon(painterResource(icon), null, Modifier.size(17.dp), color) }
    }
    Fit(Money.format(sen), F.title3, c.text, least = 0.6f)
}

// MARK: Cards

private fun accountCards(book: com.amiryzat.trekk.Book, month: YearMonth): List<CardData> {
    val name = month.show("MMMM yyyy")
    val byAccount = book.confirmed.groupBy { it.accountId }
    return book.accounts.map { a ->
        val totals = Ledger.totals(byAccount[a.id].orEmpty(), month)
        CardData(a.name, "${a.provider.label} · $name", a.provider.icon, book.balances[a.id] ?: 0, totals.spendingSen, totals.incomeSen)
    }
}

/** Charcoal in both appearances. */
@Composable
private fun AccountCard(card: CardData) {
    val warm = Color(0xFFFFAA70)
    val soft = Color(0xFFA1A1A1)
    Column(Modifier.fillMaxSize().clip(RoundedCornerShape(24.dp)).background(Color(0xFF191919)).border(0.5.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(24.dp)).padding(22.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(42.dp).clip(RoundedCornerShape(13.dp)).background(Color.White.copy(alpha = 0.08f)), Alignment.Center) { Icon(painterResource(card.icon), null, Modifier.size(22.dp), warm) }
            Column(Modifier.weight(1f)) {
                Text(card.title, style = F.headline, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(card.subtitle, style = F.caption, color = soft, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Icon(painterResource(R.drawable.ic_contactless), null, Modifier.size(24.dp), soft)
        }
        Spacer(Modifier.weight(1f))
        Text("CURRENT BALANCE", style = F.caption2.spaced, color = soft)
        Fit(Money.format(card.balance), F.largeTitle.semi, Color.White, least = 0.6f)
        Spacer(Modifier.height(8.dp))
        Fit("IN ${Money.format(card.income)}  ·  OUT ${Money.format(card.spending)}", F.caption.semi, warm)
    }
}

/** A stack that peeks out on the right. The front card follows the finger and the next one grows into its place. */
@Composable
private fun CardDeck(cards: List<CardData>) {
    val height = 204.dp
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    var page by rememberSaveable(cards.size) { mutableIntStateOf(0) }
    val drag = remember(cards.size) { Animatable(0f) }
    var edge by remember { mutableStateOf(false) } // pulling where there is no card
    val depth = minOf(cards.size - 1, 2)
    val peek = with(density) { 14.dp.toPx() }
    val current = page.mod(cards.size)
    fun canSwipe(direction: Int) = page.mod(cards.size) + direction in cards.indices
    fun move(to: Int, velocity: Float = 0f) {
        scope.launch {
            if (to != page) edge = false
            val speed = if (velocity == 0f) drag.velocity else velocity // a tap while the cards still move keeps their speed
            drag.snapTo(drag.value - (to - page)) // same picture, counted from the new page
            page = to
            drag.animateTo(0f, spring(dampingRatio = 0.86f, stiffness = 280f), speed)
            edge = false
        }
    }
    LaunchedEffect(current) { if (page != 0) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick) }

    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        BoxWithConstraints(Modifier.bleed(20.dp).fillMaxWidth().height(height).clipToBounds()) {
            val inset = with(density) { 20.dp.toPx() }
            val travel = constraints.maxWidth - inset
            val width = with(density) { (travel - inset - depth * peek).toDp() }
            // draggable measures the speed from the first touch, so a short flick counts too.
            var pulled by remember { mutableFloatStateOf(0f) }
            var grabbed by remember { mutableFloatStateOf(0f) }
            val pull = rememberDraggableState { x ->
                pulled -= x / travel
                edge = !canSwipe(if (pulled > 0) 1 else -1)
                val shown = if (!edge) pulled.coerceIn(-1f, 1f) else 0.35f * pulled / (1 + abs(pulled))
                scope.launch { drag.snapTo(shown) }
            }
            Box(Modifier.fillMaxSize().draggable(pull, Orientation.Horizontal, onDragStarted = { drag.stop(); pulled = drag.value; grabbed = pulled }, onDragStopped = { velocity ->
                val speed = -velocity / travel
                // The finger's own movement gives the direction, because the cards may still be settling from the last swipe.
                // Where it is heading decides, so flicking back after a long pull stays on the card.
                val direction = if (pulled > grabbed) 1 else -1
                val far = canSwipe(direction) && (pulled + speed * 0.2f) * direction > 0.26f
                move(if (far) page + direction else page, speed.coerceIn(-4f, 4f))
            })) {
                for (slot in page - 1..page + depth + 1) key(slot) {
                    Box(Modifier.zIndex(-slot.toFloat()).size(width, height).graphicsLayer {
                        val pull = drag.value
                        val distance = slot - page - if (edge) 0f else pull
                        val layer = distance.coerceIn(0f, depth + 1f)
                        translationX = inset + (if (distance < 0) distance * travel else layer * peek) + if (edge && slot >= page) -pull * travel else 0f
                        scaleY = 1 - layer * peek / size.height
                        rotationZ = if (distance < 0) distance.coerceAtLeast(-1f) * 2.5f else 0f
                        alpha = (depth + 1 - distance).coerceIn(0f, 1f)
                    }.then(if (slot == page) Modifier.semantics(mergeDescendants = true) {} else Modifier.clearAndSetSemantics {})) { AccountCard(cards[slot.mod(cards.size)]) }
                }
            }
            if (depth > 0) Box(Modifier.align(Alignment.CenterEnd).padding(end = 20.dp).size(14.dp * depth, height - 14.dp).clickable(remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null,
                onClickLabel = "Next account card", role = Role.Button) { move(page + 1) }.semantics { contentDescription = "Next account card" })
        }
        if (cards.size > 1) Pager(cards.size, current) { to ->
            val step = to - current
            if (abs(step) == 1) move(page + step) else { page += step; scope.launch { drag.snapTo(0f) } }
        }
    }
}

/** The dots. Tap or slide along them to choose a card. */
@Composable
private fun Pager(count: Int, current: Int, onSelect: (Int) -> Unit) {
    val select by rememberUpdatedState(onSelect)
    val now by rememberUpdatedState(current)
    Row(Modifier.clip(CircleShape).background(c.card).border(0.5.dp, c.hairline, CircleShape).pointerInput(count) {
        awaitEachGesture {
            var last = -1
            fun touch(x: Float) {
                val pad = 12.dp.toPx()
                val to = pageAt(x - pad, size.width - 2 * pad, count)
                if (to != last) { last = to; if (to != now) select(to) }
            }
            val down = awaitFirstDown()
            down.consume(); touch(down.position.x)
            horizontalDrag(down.id) { it.consume(); touch(it.position.x) }
        }
    }.clearAndSetSemantics {
        contentDescription = "Card"
        stateDescription = "${current + 1} of $count"
        progressBarRangeInfo = ProgressBarRangeInfo(current.toFloat(), 0f..(count - 1).toFloat(), maxOf(count - 2, 0))
        setProgress { select(it.roundToInt().coerceIn(0, count - 1)); true }
    }.heightIn(min = 40.dp).padding(horizontal = 12.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
        repeat(count) { i ->
            val width by animateDpAsState(if (i == current) 20.dp else 6.dp, label = "dot")
            Box(Modifier.size(width, 6.dp).clip(CircleShape).background(if (i == current) c.controlAccent else c.muted.copy(alpha = 0.35f)))
        }
    }
}
/** Page under a touch at [x] on a track split evenly between [count] pages. */
internal fun pageAt(x: Float, width: Float, count: Int): Int = if (count <= 0 || width <= 0) 0 else ((x / width).coerceIn(0f, 0.999_999f) * count).toInt()

// MARK: Trend

@Composable
private fun Trend() {
    val book = LocalBook.current
    val today = Ledger.today()
    var range by rememberSaveable { mutableStateOf(TrendRange.WEEK) }
    val points = remember(book, range, today) { Ledger.spendingTrend(book.confirmed, range, today) }
    val (start, end) = Ledger.period(range, today)
    val noun = when (range) { TrendRange.WEEK -> "week"; TrendRange.MONTH -> "month"; TrendRange.YEAR -> "year" }
    Column(Modifier.card(24.dp).padding(20.dp), Arrangement.spacedBy(18.dp)) {
        Row(Modifier.fillMaxWidth()) {
            Column(Modifier.weight(1f)) {
                Text("Spending Trend", Modifier.semantics { heading() }, style = F.title3, color = c.text)
                Note(when (range) { TrendRange.WEEK -> "${start.dayText} – ${end.minusDays(1).short}"; TrendRange.MONTH -> start.show("MMMM yyyy"); TrendRange.YEAR -> "${start.year}" })
            }
            Row(Modifier.clip(CircleShape).border(1.dp, c.hairline, CircleShape).padding(3.dp).semantics { selectableGroup() }) {
                for (r in TrendRange.entries) Box(Modifier.size(36.dp, 32.dp).clip(CircleShape).background(if (r == range) c.actionFill else Color.Transparent).clickable(role = Role.RadioButton) { range = r }
                    .semantics { selected = r == range; contentDescription = r.name.lowercase().replaceFirstChar(Char::uppercase) }, Alignment.Center) { Text(r.label, style = F.caption.bold, color = if (r == range) c.onRange else c.muted) }
            }
        }
        if (points.all { it.amountSen == 0L }) Empty("No spending this $noun", R.drawable.ic_show_chart, "Your ${noun}ly trend will appear here.")
        else Chart(points, range, start, end)
    }
}

/** Marks, gridlines, labels and the scrub line all use the middle of a bucket, so a point sits exactly on its label. */
@Composable
private fun Chart(points: List<DailySpend>, range: TrendRange, start: LocalDate, end: LocalDate) {
    var touched by remember(range) { mutableStateOf<Float?>(null) }
    val measurer = rememberTextMeasurer()
    val colors = c
    val labels = F.caption2.copy(color = c.muted)
    val year = range == TrendRange.YEAR
    val buckets = remember(range, start) { generateSequence(start) { if (year) it.plusMonths(1) else it.plusDays(1) }.takeWhile { it < end }.toList() }
    val every = when (range) { TrendRange.WEEK -> 1; TrendRange.MONTH -> 7; TrendRange.YEAR -> 2 }
    val spoken = points.filter { it.amountSen != 0L }.joinToString { "${it.day.show(if (year) "MMMM" else "d MMMM")} ${Money.format(it.amountSen)}" }
    Canvas(Modifier.fillMaxWidth().height(190.dp).clipToBounds().semantics { contentDescription = "Spending chart. $spoken" }.pointerInput(range, points) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            touched = down.position.x // a tap shows the day too; dragging sideways follows the finger
            try {
                val drag = awaitHorizontalTouchSlopOrCancellation(down.id) { change, _ -> change.consume(); touched = change.position.x }
                if (drag != null) horizontalDrag(drag.id) { it.consume(); touched = it.position.x }
            } finally { touched = null }
        }
    }) {
        val plotHeight = size.height - 20.dp.toPx()
        val pad = (if (range == TrendRange.WEEK) 16.dp else 8.dp).toPx()
        val from = (if (range == TrendRange.WEEK) start.epochSecond + 43_200 else start.epochSecond).toFloat()
        val seconds = (if (range == TrendRange.WEEK) end.epochSecond - 43_200 else end.epochSecond) - from
        fun x(day: LocalDate): Float {
            val next = if (year) day.plusMonths(1) else day.plusDays(1)
            return pad + ((day.epochSecond - from.toLong() + (next.epochSecond - day.epochSecond) / 2f) / seconds) * (size.width - 2 * pad)
        }
        val inner = 8.dp.toPx()
        val top = maxOf(points.maxOf { it.amountSen }, 1).toFloat()
        val bottom = minOf(points.minOf { it.amountSen }, 0).toFloat()
        fun y(sen: Long) = inner + (top - sen) / (top - bottom) * (plotHeight - 2 * inner)

        for ((i, day) in buckets.withIndex()) if (i % every == 0) {
            drawLine(colors.gridline, Offset(x(day), 0f), Offset(x(day), plotHeight), 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 3.dp.toPx())))
            val text = measurer.measure(day.show(when (range) { TrendRange.WEEK -> "EEE"; TrendRange.MONTH -> "d"; TrendRange.YEAR -> "MMM" }), labels)
            drawText(text, topLeft = Offset((x(day) - text.size.width / 2).coerceIn(0f, size.width - text.size.width), plotHeight + 3.dp.toPx()))
        }
        val curve = TrendGeometry.curve(points.map { Pt(x(it.day), y(it.amountSen)) }, 3.dp.toPx())
        val line = Path().apply { curve.forEachIndexed { i, p -> if (i == 0) moveTo(p.x, p.y) else lineTo(p.x, p.y) } }
        val area = Path().apply { addPath(line); lineTo(x(points.last().day), y(0)); lineTo(x(points.first().day), y(0)); close() }
        drawPath(area, Brush.verticalGradient(colors.trendFill, 0f, plotHeight))
        if (colors.dark) drawPath(line, colors.amber.copy(alpha = 0.16f), style = Stroke(12.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)) // the soft glow
        drawPath(line, Brush.horizontalGradient(colors.trendStroke), style = Stroke((if (colors.dark) 4 else 3).dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        drawCircle(colors.trendStroke.last(), 5.dp.toPx(), Offset(x(points.last().day), y(points.last().amountSen)))

        // Days still to come have a gridline but nothing to select.
        val finger = touched ?: return@Canvas
        val picked = points.minBy { abs(x(it.day) - finger) }.takeIf { finger <= x(points.last().day) + (x(buckets[1]) - x(buckets[0])) / 2 } ?: return@Canvas
        val at = Offset(x(picked.day), y(picked.amountSen))
        drawLine(colors.chartGuide, Offset(at.x, 0f), Offset(at.x, plotHeight), 1.dp.toPx())
        drawCircle(colors.text, 5.5.dp.toPx(), at)
        val title = measurer.measure(picked.day.show(if (year) "MMMM yyyy" else "EEE d MMM"), F.caption.copy(color = colors.muted))
        val amount = measurer.measure(Money.format(picked.amountSen), F.subhead.semi.copy(color = colors.text))
        val width = maxOf(title.size.width, amount.size.width)
        val box = TrendGeometry.readout(width.toFloat(), (title.size.height + amount.size.height).toFloat(), size.width, plotHeight, Pt(at.x, at.y), curve, 12.dp.toPx(), 8.dp.toPx(), 4.dp.toPx())
        val left = box.x
        val right = left > at.x
        drawText(title, topLeft = Offset(if (right) left else left + width - title.size.width, box.y))
        drawText(amount, topLeft = Offset(if (right) left else left + width - amount.size.width, box.y + title.size.height))
    }
}
