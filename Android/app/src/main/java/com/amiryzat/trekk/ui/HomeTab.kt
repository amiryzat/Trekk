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
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.DrawScope
import android.graphics.BlurMaskFilter
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.PointerInputChange
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.amiryzat.trekk.R
import com.amiryzat.trekk.Sync
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.CoroutineScope
import java.time.LocalDate
import java.time.YearMonth
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.roundToInt

val tabBarHeight = 66.dp

private enum class Tab(val label: String, val icon: Int) {
    HOME("Home", R.drawable.ic_home_fill), STATISTICS("Statistics", R.drawable.ic_bar_chart), ADD("Add", R.drawable.ic_add), GOALS("Goals", R.drawable.ic_target), MORE("More", R.drawable.ic_more_horiz)
}

@Composable
fun Root(dark: Boolean, canShowUpdate: Boolean, setDark: (Boolean) -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    var tab by rememberSaveable { mutableStateOf(Tab.HOME) }
    val kept = rememberSaveableStateHolder()
    ReleaseNotesPrompt(canShowUpdate && tab == Tab.HOME && ui.stack.isEmpty() && !ui.busy &&
        ui.problem == null && ui.loggedPayment == null)
    val barLift = animateDpAsState(if (tab == Tab.STATISTICS) panelHeight else 0.dp, spring(0.86f, 280f), label = "bar")
    val sync = Sync.get(LocalContext.current)
    val cloud by sync.state.collectAsState()
    // Back from another tab goes Home first, as Android apps do.
    androidx.activity.compose.BackHandler(tab != Tab.HOME) { tab = Tab.HOME }
    Stack(ui) {
        Column(Modifier.fillMaxSize().background(c.canvas)) {
            Box(Modifier.weight(1f)) {
                // Statistics lies above the others and fades by itself, so its panel can slide away over the next tab.
                AnimatedContent(tab, Modifier.fillMaxSize(), { ContentTransform(EnterTransition.None, ExitTransition.None, if (targetState == Tab.STATISTICS) 1f else 0f) }, label = "tab") { shown ->
                    kept.SaveableStateProvider(shown.name) {
                        if (shown == Tab.STATISTICS) CompositionLocalProvider(LocalTabChange provides this@AnimatedContent) { StatisticsTab() }
                        else Box(Modifier.fillMaxSize().tabFade(this@AnimatedContent).background(c.canvas)) {
                            when (shown) {
                                Tab.HOME -> HomeTab { tab = Tab.MORE }
                                Tab.GOALS -> GoalsTab()
                                Tab.MORE -> MoreTab(dark, setDark)
                                else -> {}
                            }
                        }
                    }
                }
                LoggedBar(Modifier.align(Alignment.BottomCenter).offset { IntOffset(0, -barLift.value.roundToPx()) })
            }
            Row(Modifier.fillMaxWidth().background(c.card).topLine(c.hairline).navigationBarsPadding().height(tabBarHeight).padding(horizontal = 8.dp).semantics { selectableGroup() },
                verticalAlignment = Alignment.CenterVertically) {
                for (item in Tab.entries) Box(Modifier.weight(1f).fillMaxHeight().clip(CircleShape).clickable(role = if (item == Tab.ADD) Role.Button else Role.Tab, onClickLabel = item.label) {
                    if (item != Tab.ADD) tab = item
                    else if (book.accounts.isEmpty()) tab = Tab.HOME // Home says to add an account first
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

/** The change of tabs, for what moves on its own during it. */
val LocalTabChange = compositionLocalOf<AnimatedVisibilityScope?> { null }

fun Modifier.tabFade(change: AnimatedVisibilityScope?) = if (change == null) this else with(change) { this@tabFade.animateEnterExit(fadeIn(tween(120)), fadeOut(tween(90))) }

fun Modifier.topLine(color: Color) = drawBehind { drawLine(color, Offset.Zero, Offset(size.width, 0f), 1f) }

/** The scrolling list of a main tab. */
@Composable
fun TabList(state: LazyListState = rememberLazyListState(), gap: Dp = 20.dp, room: Dp = 0.dp, /** See [moving]. */ moves: Boolean = true,
    /** How far the list goes on below the screen. A list drops an item at once that ends up outside it, so without this it can't be seen gliding out or in. */ beyond: Dp = 0.dp, content: LazyListScope.() -> Unit) {
    val bar = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    LazyColumn(Modifier.fillMaxSize().clipToBounds().softTop(state, bar).layout { child, limits ->
        val placed = child.measure(limits.copy(minHeight = limits.maxHeight + beyond.roundToPx(), maxHeight = limits.maxHeight + beyond.roundToPx()))
        layout(placed.width, limits.maxHeight) { placed.place(0, 0) }
    }, state, PaddingValues(start = 20.dp, end = 20.dp, top = bar + 8.dp, bottom = 28.dp + room + beyond), verticalArrangement = Arrangement.spacedBy(gap)) { if (moves) moving(content) else content() }
}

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

@Composable
private fun HomeTab(onProfile: () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val month = YearMonth.from(today)
    TabList(moves = false) { // nothing around the account cards may slow them down
        item("header") {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Text(when (kl(System.currentTimeMillis()).hour) { in 5..11 -> "GOOD MORNING"; in 12..17 -> "GOOD AFTERNOON"; else -> "GOOD EVENING" }, style = F.caption.spaced, color = c.muted)
                    val cloud by Sync.get(LocalContext.current).state.collectAsState()
                    Text(DisplayName.of(book.profile?.username, cloud.name, cloud.email) ?: "Home", Modifier.semantics { heading() }, style = F.title2.semi, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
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
                CardDeck(remember(book, month) { accountCards(book, month) }, book.availableSen)
            }
        }
        book.budgets.find { it.categoryId == null }?.let { BudgetPlan.status(it, today, book.confirmed) }?.takeIf { !it.isRestDay }?.let {
            item("budget") {
                Metric(if (it.period == RepeatCycle.MONTHLY) "Budget Remaining" else "Budget Left " + it.`when`.split(" ").joinToString(" ") { w -> w.replaceFirstChar(Char::uppercase) },
                    it.remainingSen, R.drawable.ic_speed, c.income, c.income.copy(alpha = 0.14f), Modifier.fillMaxWidth())
            }
        }
        item("bills") {
            val bills = remember(book, today) { book.bills(month, today) }
            val next = book.ledger.nextBill
            val late = next?.status(today) == BillStatus.OVERDUE
            LinkCard(R.drawable.ic_event_available, "Bills & Debt", if (bills.leftSen > 0) "${Money.format(bills.leftSen)} left to pay this month" else if (bills.paid.isEmpty()) "No bills this month" else "All paid this month",
                next?.let { "${Money.format(book.ledger.outstandingSen)} owed · ${Money.format(it.remainingSen)} ${if (late) "overdue" else "due ${it.due.dayText}"}" }, late) { ui.push { BillsPage() } }
        }
        item("paybacks") {
            val ledger = book.paybacks
            val open = ledger.open
            LinkCard(symbolIcon("person.2"), "Paybacks", listOf(ledger.collectSen to "to collect", ledger.oweSen to "to pay").filter { it.first > 0 }.joinToString(" · ") { "${Money.format(it.first)} ${it.second}" }.ifEmpty { "All settled" },
                open.take(2).joinToString { it.name }.ifEmpty { null }?.let { if (open.size > 2) "$it and ${open.size - 2} more" else it }, false) { ui.push { PaybacksPage() } }
        }
        item("trend") { Trend() }
        if (book.confirmed.isEmpty()) item("empty") {
            val none = book.accounts.isEmpty()
            Column(Modifier.animateItem(snappy(), null, snappy()), horizontalAlignment = Alignment.CenterHorizontally) {
                Empty(if (none) "Add an account first" else "No transactions yet", if (none) R.drawable.ic_account_balance else R.drawable.ic_inbox)
                if (none) BigButton("Add account", icon = R.drawable.ic_add) { ui.push(form = true) { AccountForm() } }
            }
        } else item("recent") { Moves {
            Column(Modifier.animateItem(snappy(), null, snappy()).movingCard(24.dp).padding(20.dp), Arrangement.spacedBy(10.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Recent Activity", Modifier.weight(1f).semantics { heading() }, style = F.title3, color = c.text)
                    Row(Modifier.clip(CircleShape).clickable(role = Role.Button, onClickLabel = "View history") { ui.push { TransactionsPage() } }.padding(8.dp, 6.dp), Arrangement.spacedBy(2.dp), Alignment.CenterVertically) {
                        Text("View", style = F.subhead.semi, color = c.apricot)
                        Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(18.dp), c.apricot)
                    }
                }
                Column { MovingRows(remember(book) { book.confirmed.take(5) }, { it.id }, inset = null) { TransactionRow(it, showDate = true, inside = 20.dp) } }
            }
        } }
    }
}

@Composable
private fun LinkCard(icon: Int, title: String, text: String, more: String?, warn: Boolean, onClick: () -> Unit) =
    Row(Modifier.card(18.dp).fillMaxWidth().clickable(onClick = onClick).animateContentSize(snappy()).padding(14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        IconBadge(icon, true)
        Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
            Text(title, style = F.headline, color = c.text)
            Note(text)
            if (more != null) Note(more, color = if (warn) c.warning else c.muted)
        }
        Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(18.dp), c.apricot)
    }

@Composable
private fun Metric(title: String, sen: Long, icon: Int, color: Color, fill: Color, modifier: Modifier) = Column(modifier.card(18.dp).padding(16.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp)) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title.uppercase(), Modifier.weight(1f), style = F.caption2.spaced.capped(1.3f), color = c.muted)
        Box(Modifier.size(32.dp).clip(CircleShape).background(fill), Alignment.Center) { Icon(painterResource(icon), null, Modifier.size(17.dp), color) }
    }
    RollingText(Money.format(sen), F.title3, c.text, least = 0.6f)
}

// MARK: Cards

/** The page after the last account: what can be spent, and the way to the accounts screen. */
@Composable
private fun ManageCard(available: Long) = CardFace(CardDesign.all[0], Modifier.fillMaxWidth().height(cardHeight)) { ink, soft ->
    Column(Modifier.fillMaxSize().padding(horizontal = 20.dp, vertical = 16.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Available funds", style = F.subhead, color = soft)
            Box(Modifier.size(20.dp), Alignment.Center) { Eye(soft) }
        }
        BigMoney(available, ink, style = F.title.semi)
        Column(Modifier.weight(1f).fillMaxWidth(), Arrangement.spacedBy(2.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
            Box(Modifier.size(44.dp).clip(CircleShape).background(ink.copy(alpha = 0.12f)).border(1.dp, ink.copy(alpha = 0.25f), CircleShape), Alignment.Center) { Icon(painterResource(R.drawable.ic_add), null, Modifier.size(24.dp), ink) }
            Text("Manage cards", Modifier.padding(top = 4.dp), style = F.headline, color = ink)
            Fit("Add, reorder & customise your accounts", F.footnote, soft)
        }
    }
}

/** How the deck answers a finger, in cards. The same sums as `DeckSettle` in HomeView.swift. */
internal object DeckMath {
    /** How far the stack gives when it is pulled where there is no card, and the pull that belongs to such a give. */
    fun give(pulled: Float) = 0.35f * pulled / (1 + abs(pulled))
    fun pull(give: Float) = give.coerceIn(-0.3f, 0.3f).let { it / (0.35f - abs(it)) }

    /** Whether a pull with no card on that side moves the whole stack. Not when the finger caught a card that was still on
     *  its way from there. */
    fun pullsEdge(pulled: Float, grab: Float, already: Boolean) = already || pulled * grab <= 0 || abs(grab) < 0.1f

    /** One card either way, or as far as the cards still were when the finger caught them. */
    fun held(pulled: Float, grab: Float) = pulled.coerceIn(minOf(-1f, grab), maxOf(1f, grab))

    /** How many cards a swipe moves: -1, 0 or 1. The finger's own movement gives the direction, because the cards may still be
     *  settling from the last swipe. Where it is heading decides, so flicking back after a long pull stays on the card.
     *  A flick too short to have moved goes by its speed. */
    fun step(start: Float, end: Float, projected: Float): Int {
        val direction = if (end > start || (end == start && projected > start)) 1 else -1
        return if (projected * direction > 0.26f) direction else 0
    }

    /** How much of a card shows at a [distance] from the front: nothing once it has left on the left, or further back than the
     *  [depth] that peek out. The one behind those fades in while the deck moves. */
    fun shows(distance: Float, depth: Int) = if (distance <= -1) 0f else (depth + 1 - distance).coerceIn(0f, 1f)
}

/** A stack that peeks out on the right, with the Manage page as its last. The front card follows the finger and the next one grows into its place. */
@Composable
private fun CardDeck(cards: List<CardData>, available: Long) {
    val ui = LocalUi.current
    val height = cardHeight
    val count = cards.size + 1
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    val density = LocalDensity.current
    var page by rememberSaveable(count) { mutableIntStateOf(0) }
    if (page !in 0..<count) page = 0 // a page saved before accounts were deleted comes back as it was
    val drag = remember(count) { Animatable(0f) }
    var edge by remember(count) { mutableStateOf(false) } // pulling where there is no card
    val depth = minOf(count - 1, 2)
    val peek = with(density) { 14.dp.toPx() }
    val exposed = minOf(count - 1 - page, depth) // cards that peek out now
    fun canSwipe(direction: Int) = page + direction in 0..<count
    /** Goes through all the cards in between. Without a [velocity], cards that still move keep their speed. */
    fun move(to: Int, velocity: Float? = null) {
        if (to in 0..<count) scope.launch {
            if (to != page) edge = false
            val speed = velocity ?: drag.velocity
            drag.snapTo(drag.value - (to - page)) // same picture, counted from the new page
            page = to
            // Without the last value the spring ends at 1% of the way, and the card jumps those last 10 pixels.
            drag.animateTo(0f, spring(dampingRatio = 0.86f, stiffness = 280f, visibilityThreshold = 0.0005f), speed)
            edge = false
        }
    }
    // Every card is built before it is needed, one in each frame after Home opens: building one takes longer than a frame may
    // while the deck moves.
    var built by remember(count) { mutableIntStateOf(0) }
    LaunchedEffect(count) { while (built < count) { withFrameNanos {}; built++ } }
    LaunchedEffect(page) { if (page != 0) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick) }
    val sides = remember { CardSides() }
    // A card that shows its QR turns back once it has left.
    LaunchedEffect(page) { if (sides.turned != null) { kotlinx.coroutines.delay(500); if (sides.turned != cards.getOrNull(page)?.id) sides.turned = null } }

    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        BoxWithConstraints(Modifier.bleed(20.dp).fillMaxWidth().height(height).clipToBounds()) {
            val inset = with(density) { 20.dp.toPx() }
            val travel = constraints.maxWidth - inset
            val width = with(density) { (travel - inset - depth * peek).toDp() }
            // draggable measures the speed from the first touch, so a short flick counts too.
            var pulled by remember { mutableFloatStateOf(0f) }
            var grabbed by remember { mutableFloatStateOf(0f) }
            val pull = rememberDraggableState { x ->
                pulled -= x / travel
                edge = !canSwipe(if (pulled > 0) 1 else -1) && DeckMath.pullsEdge(pulled, grabbed, edge)
                val shown = if (edge) DeckMath.give(pulled) else DeckMath.held(pulled, grabbed)
                scope.launch { drag.snapTo(shown) }
            }
            Box(Modifier.fillMaxSize().draggable(pull, Orientation.Horizontal, onDragStarted = {
                // Before stopping, which waits: the finger's first movement may come in between.
                pulled = if (edge) DeckMath.pull(drag.value) else drag.value
                grabbed = pulled
                drag.stop()
            }, onDragStopped = { velocity ->
                val speed = -velocity / travel
                val step = DeckMath.step(grabbed, pulled, pulled + speed * 0.2f)
                move(if (canSwipe(step)) page + step else page, speed.coerceIn(-4f, 4f))
            })) {
                for (slot in 0..<count) if (slot < built || slot - page in -1..depth + 1) {
                    val card = cards.getOrNull(slot)
                    key(slot, card?.id) {
                        // Reads the position while drawing only, so a moving deck rebuilds nothing.
                        Box(Modifier.zIndex(-slot.toFloat()).size(width, height).graphicsLayer {
                            val pull = drag.value
                            val distance = slot - page - if (edge) 0f else pull
                            val layer = distance.coerceIn(0f, depth + 1f)
                            translationX = inset + (if (distance < 0) distance * travel else layer * peek) + if (edge && slot >= page) -pull * travel else 0f
                            scaleY = 1 - layer * peek / size.height
                            rotationZ = if (distance < 0) distance.coerceAtLeast(-1f) * 2.5f else 0f
                            alpha = DeckMath.shows(distance, depth)
                        }.then(if (slot == page) Modifier else Modifier.clearAndSetSemantics {})) {
                            Box(Modifier.clip(RoundedCornerShape(24.dp)).clickable(slot == page, if (card == null) "Manage cards" else "Open card") { if (!sides.turnsBack(card?.id)) ui.push { AccountsPage(initialAccount = card?.id) } }) {
                                // Without anything that changes with the page, so these are left alone when it does.
                                if (card == null) ManageCard(available) else CompositionLocalProvider(LocalCardSides provides sides) { AccountCard(card, logoSize = 32.dp) }
                            }
                        }
                    }
                }
            }
            if (exposed > 0) Box(Modifier.align(Alignment.CenterEnd).padding(end = 20.dp + 14.dp * (depth - exposed)).size(14.dp * exposed, height - 14.dp).clickable(remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null,
                onClickLabel = "Next account card", role = Role.Button) { move(page + 1) }.semantics { contentDescription = "Next account card" })
        }
        Pager(count, page) { to -> move(to) }
    }
}

/** The dots, and a plus for the Manage page. Tap or slide along them to choose a card. The touch area is taller than the room
 *  they take: it reaches from the card into the gap above the next section. */
@Composable
private fun Pager(count: Int, current: Int, onSelect: (Int) -> Unit) {
    val select by rememberUpdatedState(onSelect)
    val now by rememberUpdatedState(current)
    Row(Modifier.height(22.dp).wrapContentHeight(Alignment.Top, unbounded = true).pointerInput(count) {
        awaitEachGesture {
            var last = -1
            fun touch(x: Float) {
                val to = pageAt(x.toDp().value - 12, now, count)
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
    }.height(40.dp).padding(horizontal = 12.dp), Arrangement.spacedBy(7.dp), Alignment.CenterVertically) {
        repeat(count) { i ->
            val on = i == current
            if (i == count - 1) return@repeat Box(Modifier.size(13.dp).border(1.dp, if (on) c.text else c.inactive, CircleShape), Alignment.Center) {
                Icon(painterResource(R.drawable.ic_add), null, Modifier.size(12.dp), animateColorAsState(if (on) c.text else c.muted, label = "plus").value)
            }
            val width by animateDpAsState(if (on) 18.dp else 6.dp, label = "dot")
            Box(Modifier.size(width, 6.dp).clip(CircleShape).background(if (on) c.text else c.inactive))
        }
    }
}
/** The page nearest to a touch [x] dp from the first dot. A page takes 13 (a dot and a gap), the [current] one 12 more. */
internal fun pageAt(x: Float, current: Int, count: Int): Int {
    fun page(at: Float) = floor((at + 3.5f) / 13).toInt()
    return minOf(page(x), maxOf(current, page(x - 12))).coerceIn(0, count - 1)
}

// MARK: Trend

/** What the chart shows for one range. */
private class Span(val range: TrendRange, val points: List<DailySpend>, val start: LocalDate, val end: LocalDate) {
    val year = range == TrendRange.YEAR
    /** Every day of the week, every 7th of the month, every 2nd month of the year. */
    val ticks = generateSequence(start) { if (year) it.plusMonths(1) else it.plusDays(1) }.takeWhile { it < end }.toList()
        .let { all -> val every = when (range) { TrendRange.WEEK -> 1; TrendRange.MONTH -> 7; TrendRange.YEAR -> 2 }; all.filterIndexed { i, _ -> i % every == 0 } }
    /** The middle of a bucket: marks, gridlines, labels and the scrub line all use it, so a point sits exactly on its label. */
    fun middle(day: LocalDate) = (day.epochSecond + (if (year) day.plusMonths(1) else day.plusDays(1)).epochSecond) / 2.0
}

/** A straight scale from values to pixels. */
private class Scale(val zero: Double, val unit: Double) {
    fun at(value: Double) = (zero + value * unit).toFloat()
}
private fun scale(from: Double, to: Double, start: Float, end: Float) = ((end - start) / (to - from)).let { Scale(start - from * it, it) }

@Composable
private fun Trend() {
    val book = LocalBook.current
    val today = Ledger.today()
    var range by rememberSaveable { mutableStateOf(TrendRange.WEEK) }
    val spans = remember(book, today) { TrendRange.entries.map { r -> Ledger.period(r, today).let { (start, end) -> Span(r, Ledger.spendingTrend(book.confirmed, r, today), start, end) } } }
    val noun = when (range) { TrendRange.WEEK -> "week"; TrendRange.MONTH -> "month"; TrendRange.YEAR -> "year" }
    // Against the same days of the period before, as in Statistics.
    val (now, before) = remember(book, today, range) {
        val kind = when (range) { TrendRange.WEEK -> ReportPeriod.Kind.WEEK; TrendRange.MONTH -> ReportPeriod.Kind.MONTH; TrendRange.YEAR -> ReportPeriod.Kind.YEAR }
        ReportPeriod.of(kind, today).comparison(today).toList().map { period -> book.confirmed.filter { it.occurredAt in period }.sumOf(Ledger::spendingSen) }
    }
    // The chart draws itself and the amount rolls up once, when the card is first seen. Kept when the list scrolls it away.
    var drawn by rememberSaveable { mutableStateOf(false) }
    val clock = remember { Animatable(if (drawn) 1f else 0f) }
    LaunchedEffect(drawn) { if (drawn) clock.animateTo(1f, tween(ChartDrawing.time, easing = LinearEasing)) }
    Column(Modifier.card(24.dp).padding(vertical = 20.dp), Arrangement.spacedBy(14.dp)) {
        Column(Modifier.padding(horizontal = 20.dp), Arrangement.spacedBy(4.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text("Spent this $noun", Modifier.weight(1f).semantics { heading() }, style = F.subhead, color = c.muted)
                Row(Modifier.clip(CircleShape).border(1.dp, c.hairline, CircleShape).padding(3.dp).semantics { selectableGroup() }) {
                    for (r in TrendRange.entries) {
                        val fill by animateColorAsState(if (r == range) c.selected else c.selected.copy(alpha = 0f), label = "range")
                        val letter by animateColorAsState(if (r == range) c.onSelected else c.muted, label = "range letter")
                        Box(Modifier.size(36.dp, 32.dp).clip(CircleShape).background(fill).clickable(role = Role.RadioButton) { range = r }
                            .semantics { selected = r == range; contentDescription = r.name.lowercase().replaceFirstChar(Char::uppercase) }, Alignment.Center) { Text(r.label, style = F.caption.bold, color = letter) }
                    }
                }
            }
            RollingText(Money.format(if (drawn) spans[range.ordinal].points.sumOf { it.amountSen } else 0), F.largeTitle, c.text, least = 0.5f)
            val percent = Report.percent(now, before)
            // Keeps its room when there is nothing to compare with.
            Box(Modifier.graphicsLayer { alpha = if (percent == null) 0f else clock.value }.then(if (percent == null) Modifier.clearAndSetSemantics {} else Modifier)) {
                Tag("${percent ?: "0%"} vs last $noun", if (percent == "0%") c.muted else if (now < before) c.income else c.warning)
            }
        }
        Box(Modifier.onGloballyPositioned { if (!drawn && it.boundsInWindow().height > it.size.height * 0.4f) drawn = true }) { Chart(spans, range) { clock.value } }
    }
}

/** The line under the finger. It follows the finger itself; only the amount beside it steps from day to day. */
private class Scrub(private val scope: CoroutineScope) {
    /** The curve as last drawn, and where each of its days is. */
    var curve = emptyList<Pt>()
    var days = emptyList<Float>()
    var box = IntSize.Zero
    var x by mutableFloatStateOf(0f)
    var day by mutableIntStateOf(0)
    val alpha = Animatable(0f)
    /** The readout's place, measured from the line, so it moves with the finger and springs only when it has to make room. */
    val place = Animatable(Offset.Zero, Offset.VectorConverter)

    /** True when the finger crossed into another day. */
    fun move(finger: Float, plot: Size, unit: Float, down: Boolean = false): Boolean {
        if (days.isEmpty()) return false
        x = finger.coerceIn(days.first(), days.last()) // days still to come have nothing to show
        val before = day
        day = days.indices.minBy { abs(days[it] - x) }
        val old = place.targetValue
        val next = TrendGeometry.follow(if (down) null else Pt(old.x, old.y), box.width.toFloat(), box.height.toFloat(), plot.width, plot.height,
            Pt(x, TrendGeometry.height(curve, x)), curve, 12 * unit, 8 * unit, 4 * unit).let { Offset(it.x, it.y) }
        if (down) scope.launch { place.snapTo(next) } else if (next != old) scope.launch { place.animateTo(next, spring(0.9f, 300f)) }
        if (down) scope.launch { alpha.animateTo(1f, tween(100)) }
        return !down && day != before
    }

    fun release() { scope.launch { alpha.animateTo(0f, tween(200)) } }
}

/** The line as last drawn, where its zero is, and how much of it can be seen beside its dot. */
private class TrendLine { var points = emptyList<Pt>(); var zero = 0f; var alpha = 1f }

/** On the way to another range: the line it started from, and how far it is. */
private class TrendChange(val from: List<Pt>, val zero: Float, val alpha: Float, val clock: Animatable<Float, AnimationVector1D>)

/** Changing the range moves every point of the line from its old height to the new one, from left to right. The two scales are never mixed:
 *  in a week without spending that made the month's line a hundred times too tall. */
@Composable
private fun Chart(spans: List<Span>, range: TrendRange, drawn: () -> Float) {
    val scope = rememberCoroutineScope()
    val scrub = remember(range, spans) { Scrub(scope) }
    val haptics = LocalHapticFeedback.current
    val measurer = rememberTextMeasurer(cacheSize = 32)
    val colors = c
    val labels = F.caption2.capped(1.3f).copy(color = c.muted)
    val shown = spans[range.ordinal]
    val titles = F.caption.copy(color = c.muted)
    val amounts = F.subhead.semi.copy(color = c.text)
    fun title(point: DailySpend) = measurer.measure(point.day.show(if (shown.year) "MMMM yyyy" else "EEE d MMM"), titles)
    fun amount(point: DailySpend) = measurer.measure(Money.format(point.amountSen), amounts)
    // One size for every day, so the readout doesn't shift when its text changes.
    scrub.box = remember(shown, titles, amounts, measurer) {
        val all = shown.points.flatMap { listOf(title(it).size, amount(it).size) }
        IntSize(all.maxOf { it.width }, all[0].height + all[1].height)
    }
    // A new range starts from the line on screen, also in the middle of a change. Made here, so no frame shows the new line in its place first.
    val screen = remember { TrendLine() }
    val change = remember(range) { TrendChange(screen.points, screen.zero, screen.alpha, Animatable(if (screen.points.isEmpty()) 1f else 0f)) }
    LaunchedEffect(change) { change.clock.animateTo(1f, tween(ChartDrawing.change, easing = LinearEasing)) }
    // The old labels leave before the new ones come, each in its own place.
    val names = spans.map { animateFloatAsState(if (it === shown) 1f else 0f, tween(320, easing = LinearEasing), label = "trend labels") }
    val spoken = shown.points.filter { it.amountSen != 0L }.joinToString { "${it.day.show(if (shown.year) "MMMM" else "d MMMM")} ${Money.format(it.amountSen)}" }
    // A payment that was added, changed or deleted moves the line from where it was. The scale goes along, so the highest day stays in the chart.
    val figures = gliding(remember(spans) {
        spans.flatMap { span ->
            val sens = span.points.map { it.amountSen.toFloat() }
            span.points.map { (span.range to it.day) as Any to it.amountSen.toFloat() } + (span.range to "top" to maxOf(sens.max(), 1f)) + (span.range to "bottom" to minOf(sens.min(), 0f))
        }.toMap()
    })
    // The chart is a picture of its own, so its blurred glow isn't worked out again for every step of the finger.
    Box(Modifier.fillMaxWidth().height(200.dp).clipToBounds().semantics { contentDescription = "Spending chart. $spoken" }.pointerInput(scrub) {
        val plot = Size(size.width.toFloat(), size.height - 20.dp.toPx())
        fun move(change: PointerInputChange) { change.consume(); if (scrub.move(change.position.x, plot, density)) haptics.performHapticFeedback(HapticFeedbackType.SegmentTick) }
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            scrub.move(down.position.x, plot, density, down = true) // a tap shows the day too; dragging sideways follows the finger
            try {
                val drag = awaitHorizontalTouchSlopOrCancellation(down.id) { change, _ -> move(change) }
                if (drag != null) horizontalDrag(drag.id, ::move)
            } finally { scrub.release() }
        }
    }) {
    Spacer(Modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithCache {
        // Everything here is worked out once and only again while the range changes. A moving finger only draws.
        val plotHeight = size.height - 20.dp.toPx()
        val inner = 14.dp.toPx() // room for the glow
        fun across(span: Span): Scale {
            val week = span.range == TrendRange.WEEK
            val pad = (if (week) 34.dp else 22.dp).toPx()
            val half = if (week) 43_200 else 0
            return scale(span.start.epochSecond.toDouble() + half, span.end.epochSecond.toDouble() - half, pad, size.width - pad)
        }
        val grid = mutableListOf<DrawScope.() -> Unit>()
        for ((i, span) in spans.withIndex()) {
            val alpha = (names[i].value * 2 - 1).coerceIn(0f, 1f)
            if (alpha == 0f) continue
            val x = across(span)
            val dash = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 3.dp.toPx()))
            for (day in span.ticks) {
                val at = x.at(span.middle(day))
                val text = measurer.measure(day.show(when (span.range) { TrendRange.WEEK -> "EEE"; TrendRange.MONTH -> "d"; TrendRange.YEAR -> "MMM" }), labels)
                val left = (at - text.size.width / 2).coerceIn(0f, size.width - text.size.width) // kept inside the card
                grid += {
                    drawLine(colors.gridline, Offset(at, 0f), Offset(at, plotHeight), 1.dp.toPx(), pathEffect = dash, alpha = alpha)
                    drawText(text, topLeft = Offset(left, plotHeight + 3.dp.toPx()), alpha = alpha)
                }
            }
        }
        val x = across(shown)
        val y = scale(figures[range to "top"].toDouble(), figures[range to "bottom"].toDouble(), inner, plotHeight - inner)
        val at = change.clock.value
        val points = TrendGeometry.between(change.from, TrendGeometry.curve(shown.points.map { Pt(x.at(shown.middle(it.day)), y.at(figures[range to it.day].toDouble())) }, 3.dp.toPx()), at, change.zero, y.at(0.0).toFloat())
        val zero = change.zero + (y.at(0.0) - change.zero) * ChartDrawing.point(0f, at)
        // Going back into a single dot, the line fades, or it would end as a post under the dot.
        val alpha = change.alpha + ((if (shown.points.size > 1) 1f else 0f) - change.alpha) * ChartDrawing.point(0f, at)
        screen.points = points; screen.zero = zero; screen.alpha = alpha
        scrub.curve = points; scrub.days = shown.points.map { x.at(shown.middle(it.day)) }
        val line = Path().apply { points.forEachIndexed { n, p -> if (n == 0) moveTo(p.x, p.y) else lineTo(p.x, p.y) } }
        val area = Path().apply { addPath(line); lineTo(points.last().x, zero); lineTo(points.first().x, zero); close() }
        val fill = Brush.verticalGradient(colors.trendFill, 0f, plotHeight)
        val stroke = Brush.horizontalGradient(colors.trendStroke)
        // The same soft glow as the iPhone's shadow.
        val glow = if (!colors.dark) null else Paint().apply {
            color = colors.amber.copy(alpha = 0.45f * alpha)
            style = PaintingStyle.Stroke
            strokeWidth = 4.dp.toPx()
            strokeCap = StrokeCap.Round
            strokeJoin = StrokeJoin.Round
            asFrameworkPaint().maskFilter = BlurMaskFilter(9.dp.toPx(), BlurMaskFilter.Blur.NORMAL)
        }
        fun DrawScope.trend() {
            drawPath(area, fill, alpha)
            glow?.let { paint -> drawIntoCanvas { it.drawPath(line, paint) } }
            drawPath(line, stroke, alpha, Stroke((if (colors.dark) 4 else 3).dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            val last = Offset(points.last().x, points.last().y)
            val dot = ChartDrawing.dot(drawn())
            drawCircle(colors.card, 7.5.dp.toPx() * dot, last)
            drawCircle(colors.trendStroke.last(), 5.dp.toPx() * dot, last)
        }

        onDrawBehind {
            grid.forEach { it() }
            // From left to right, up to the last point.
            val far = ChartDrawing.line(drawn())
            if (far < 1) clipRect(right = size.width * far) { trend() } else trend()
        }
    })
    Spacer(Modifier.fillMaxSize().drawBehind {
            val plotHeight = size.height - 20.dp.toPx()
            val alpha = scrub.alpha.value
            if (alpha == 0f) return@drawBehind
            val at = Offset(scrub.x, TrendGeometry.height(scrub.curve, scrub.x))
            drawLine(colors.chartGuide, Offset(at.x, 0f), Offset(at.x, plotHeight), 1.dp.toPx(), alpha = alpha)
            drawCircle(colors.text, 5.5.dp.toPx(), at, alpha)
            val point = shown.points[scrub.day]
            val gap = 12.dp.toPx()
            val place = scrub.place.value
            // Text starts at the line on its right and ends at the line on its left, sliding over when it changes sides.
            val end = ((gap - place.x) / (2 * gap + scrub.box.width)).coerceIn(0f, 1f)
            var top = place.y
            for (text in listOf(title(point), amount(point))) {
                drawText(text, topLeft = Offset(at.x + place.x + (scrub.box.width - text.size.width) * end, top), alpha = alpha)
                top += text.size.height
            }
    })
    }
}
