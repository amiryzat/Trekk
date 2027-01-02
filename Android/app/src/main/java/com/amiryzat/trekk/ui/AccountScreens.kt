package com.amiryzat.trekk.ui

import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import java.time.YearMonth
import kotlin.coroutines.cancellation.CancellationException
import kotlin.math.abs
import kotlin.math.roundToInt

// MARK: The stack

/**
 * Where the cards are. Each springs to its own place, so any of them can be caught, sent back or sent elsewhere on its way.
 * Places are pixels relative to the entry layout’s origin.
 */
private class CardStack(private val scope: CoroutineScope, val scroll: ScrollState, initialAccount: String?) {
    var ids by mutableStateOf(emptyList<String>())
    /** The card being viewed. */
    var opened by mutableStateOf(initialAccount)
        private set
    /** The card being dragged to another place. */
    var held by mutableStateOf<String?>(null)
        private set
    /** How far the page has turned from the whole stack (0) to one card (1). */
    val open = Animatable(if (initialAccount == null) 0f else 1f)
    private val places = HashMap<String, Animatable<Float, AnimationVector1D>>()

    /** Where the stack starts in the page, how much of each card shows, and the room there is. */
    var top by mutableIntStateOf(0)
    var strip = 0f
    var room = 0f
    var pile = 0f
    /** Extra room below a held card, so more of it shows. */
    var lift = 0f

    // An expanded entry is positioned from the viewport before the overview header is measured.
    val startsExpanded = initialAccount != null
    val origin get() = if (startsExpanded) 0 else top
    private val stackStart get() = (top - origin).toFloat()
    private var fanned = startsExpanded

    fun place(id: String) = places.getOrPut(id) {
        val index = ids.indexOf(id)
        Animatable(when {
            !fanned -> 0f
            opened != null -> target(index)
            else -> rest((index - 1).coerceAtLeast(0))
        })
    }

    private fun rest(i: Int) = stackStart + i * strip + if (held?.let(ids::indexOf) in 0..<i) lift else 0f
    private val roof get() = (scroll.value - origin).toFloat()
    /** In the pile at the bottom of the screen the front four cards show their edge. */
    private fun piled(i: Int): Float {
        val behind = ids.lastIndex - i - if (i < ids.indexOf(front)) 1 else 0 // how many of the pile's cards are in front of this one
        return roof + room - pile + ((ids.size - 2).coerceAtMost(3) - behind).coerceAtLeast(0) * edge
    }
    var edge = 0f
    private fun target(i: Int) = when (opened) { null -> rest(i); ids[i] -> roof; else -> piled(i) }

    private var settling: Job? = null

    /** Sends every card to its place. [speed]: of the card the finger let go. */
    fun settle(speed: Float? = null, stagger: Long = 0) {
        settling?.cancel()
        settling = scope.launch {
            coroutineScope {
                ids.forEachIndexed { i, id ->
                    if (id == held) return@forEachIndexed
                    val place = place(id)
                    val to = target(i)
                    if (place.value == to && !place.isRunning) return@forEachIndexed
                    launch {
                        if (stagger > 0) delay((stagger * (ids.lastIndex - i) * (coroutineContext[androidx.compose.ui.MotionDurationScale]?.scaleFactor ?: 1f)).toLong())
                        place.animateTo(to, spring, if (id == front && speed != null) speed else place.velocity)
                    }
                }
                val openness = if (opened == null) 0f else 1f
                if (open.value != openness || open.isRunning) {
                    launch { open.animateTo(openness, spring(0.95f, 280f, 0.001f)) }
                }
            }
        }
    }
    private val spring = spring(dampingRatio = 0.86f, stiffness = 280f, visibilityThreshold = 0.5f)
    /** The card whose details remain visible while it closes. */
    var front by mutableStateOf(initialAccount)
        private set

    /** The cards slide out of one pile, one after another, done within half a second. */
    fun fan() {
        if (fanned) return settle()
        ids.forEach { place(it) }
        fanned = true
        settle(stagger = minOf(40L, 220L / ids.size.coerceAtLeast(1)))
    }

    fun show(id: String?) {
        if (id != null) front = id
        opened = id
        scope.launch { if (id != null) scroll.stopScroll(); settle() }
    }

    // Pulling the open card down.
    private var grabbed = emptyMap<String, Float>()
    private var turned = 0f
    private var pulled = 0f
    private val reach get() = room * 0.5f

    suspend fun grab() {
        settling?.cancel()
        open.stop(); for (place in places.values) place.stop()
        grabbed = ids.associateWith { place(it).value }; turned = open.value; pulled = 0f
    }

    /** [by]: how far the finger has moved since it took hold. */
    fun pull(by: Float) {
        pulled = by
        val card = front ?: return
        scope.launch {
            ids.forEachIndexed { i, id ->
                val from = grabbed[id] ?: return@forEachIndexed
                if (id == card) { val y = from + by; place(id).snapTo(if (y < roof) roof + (y - roof) * 0.25f else y) }
                else { val a = rest(i); val b = piled(i); place(id).snapTo((from + (a - b) * by / reach).coerceIn(minOf(a, b, from), maxOf(a, b, from))) }
            }
            open.snapTo((turned - by / reach).coerceIn(0f, 1f))
        }
    }

    /** A flick decides by its direction, a slow pull by how far it went. */
    fun release(speed: Float, flick: Float) {
        val stay = if (abs(speed) > flick) speed < 0 else pulled < 0 || open.value > 0.8f
        opened = front.takeIf { stay }
        scope.launch { settle(speed) }
    }

    // Holding a card to move it.
    private var at = 0f

    fun hold(id: String) { if (opened != null) return; at = place(id).value; held = id; settle() }

    /** Returns whether the card took another one's place. */
    fun drag(by: Float): Boolean {
        val id = held ?: return false
        at = (at + by).coerceIn(stackStart - strip / 2, stackStart + (ids.size - 0.5f) * strip)
        scope.launch { place(id).snapTo(at) }
        return move(id, ((at - stackStart) / strip).roundToInt()).also { if (it) settle() }
    }

    fun move(id: String, to: Int): Boolean {
        val from = ids.indexOf(id)
        if (from < 0 || to == from || to !in ids.indices) return false
        ids = ids.toMutableList().apply { add(to, removeAt(from)) }
        return true
    }

    fun drop() { held = null; settle() }

    /** How far the page should scroll while a card is held near its top or bottom. */
    fun nudge(margin: Float): Float {
        val y = at - roof
        return if (held == null) 0f else if (y < margin) y - margin else (y + strip * 2 - (room - margin)).coerceAtLeast(0f)
    }
}

/** All accounts, as a stack of cards or a list. */
@Composable
fun AccountsPage(initialAccount: String? = null) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val screen = LocalScreen.current
    val haptic = LocalHapticFeedback.current
    val scroll = rememberScrollState()
    val month = YearMonth.from(Ledger.today())
    val cards = remember(book, month) { accountCards(book, month) }
    val order = cards.map { it.id }
    var entryAccount by remember { mutableStateOf(initialAccount?.takeIf { it in order }) }
    var list by remember { mutableStateOf(entryAccount == null && ui.prefs.getBoolean("trekk.accountsAsList", false)) }
    var deleting by remember { mutableStateOf<Account?>(null) }
    /** The order before it was sorted, for "My order". */
    var mine by remember { mutableStateOf<List<String>?>(null) }
    val scope = key(list) { rememberCoroutineScope() }
    val stack = remember(scope) { CardStack(scope, scroll, entryAccount) }
    var headerHeight by remember { mutableIntStateOf(0) }
    stack.top = headerHeight
    remember(stack, order) { order.also { stack.ids = it } } // the user's drag shows until it is saved
    fun save(ids: List<String>) { if (ids != book.accounts.map { it.id }) ui.write("Couldn't save") { arrangeAccounts(ids) } }
    fun sort(by: Comparator<CardData>) { if (mine == null) mine = order; save(cards.sortedWith(by).map { it.id }) }
    /** For screen readers, which can't drag. */
    fun step(id: String, by: Int) = stack.move(id, stack.ids.indexOf(id) + by).also { if (it) { mine = null; stack.settle(); save(stack.ids) } }
    fun actions(id: String) = listOf(CustomAccessibilityAction("Move up") { step(id, -1) }, CustomAccessibilityAction("Move down") { step(id, 1) },
        CustomAccessibilityAction("Delete") { deleting = book.account(id); true })

    PredictiveBackHandler(stack.opened != null && ui.top === screen) { progress ->
        try {
            stack.grab()
            progress.collect { stack.pull(it.progress * stack.room * 0.15f) }
            stack.show(null)
        } catch (e: CancellationException) { stack.settle(); throw e }
    }

    Column(Modifier.fillMaxSize().background(c.canvas).displaySides()) {
        Bar("Accounts", false, null, close = { if (stack.opened != null) stack.show(null) else ui.back() }) {}
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
            val height = cardHeight
            val gap = 16.dp
            val bars = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
            val edges = 8.dp * (order.size - 2).coerceIn(0, 3)
            val pile = if (order.size < 2) 0.dp else 24.dp + edges + bars
            val room = maxHeight
            with(LocalDensity.current) { stack.strip = cardStrip.toPx(); stack.room = room.toPx(); stack.pile = pile.toPx(); stack.edge = 8.dp.toPx(); stack.lift = 24.dp.toPx() }
            val margin = with(LocalDensity.current) { 40.dp.toPx() }
            val flick = with(LocalDensity.current) { 500.dp.toPx() }

            LaunchedEffect(stack, order, cardStrip, room, headerHeight) {
                if (list) return@LaunchedEffect
                if (stack.opened != null && stack.opened !in order) stack.show(null)
                if (order.isEmpty()) return@LaunchedEffect
                if (stack.startsExpanded) {
                    stack.settle()
                } else if (headerHeight != 0) {
                    snapshotFlow { screen?.shown?.value ?: 1f }.first { it > 0.6f } // the page itself is still sliding in
                    stack.fan()
                }
            }
            // Near the top or bottom a held card scrolls the page along.
            LaunchedEffect(stack.held) {
                while (stack.held != null) {
                    withFrameNanos {}
                    val by = scroll.scrollBy((stack.nudge(margin) * 0.12f).coerceIn(-margin / 3, margin / 3))
                    if (by != 0f && stack.drag(by)) haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                }
            }

            val showsCard by remember(stack) { derivedStateOf { stack.opened != null || stack.open.value > 0.01f } }
            Box(Modifier.fillMaxSize().verticalScroll(scroll, enabled = stack.opened == null)) {
                val behind = Modifier.fillMaxWidth().then(if (stack.opened != null) Modifier.clearAndSetSemantics {} else Modifier).graphicsLayer { alpha = (1 - 2 * stack.open.value).coerceIn(0f, 1f) }
                // Without an account, what the page says stands in its middle.
                Column(Modifier.padding(horizontal = 20.dp).heightIn(min = room), if (order.isEmpty()) Arrangement.Center else Arrangement.Top) {
                    Column(behind.onSizeChanged { headerHeight = it.height }) {
                        if (order.isNotEmpty()) {
                            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                                Segments(listOf(false, true), list, { if (it) "List" else "Cards" }, Modifier.width(168.dp)) {
                                    entryAccount = null
                                    list = it
                                    ui.prefs.edit().putBoolean("trekk.accountsAsList", it).apply()
                                }
                                Text(if (!list && order.size > 1) "Drag to reorder" else "", Modifier.weight(1f), style = F.caption, color = c.muted, textAlign = TextAlign.End, maxLines = 2)
                                SortButton(cards, mine != null, { mine?.let(::save); mine = null }, ::sort)
                            }
                            if (list) Note("In and out: ${month.show("MMMM yyyy")}", Modifier.padding(start = 4.dp, top = 6.dp))
                            Row(Modifier.fillMaxWidth().padding(start = 4.dp, top = 6.dp, bottom = 6.dp).heightIn(min = 32.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                                Text("ACCOUNTS", Modifier.weight(1f).semantics { heading(); contentDescription = "Accounts" }, style = F.caption.spaced, color = c.muted, maxLines = 1)
                                HideableMoney(Money.format(book.availableSen), F.subhead.semi, c.muted, align = Alignment.CenterEnd, label = "Available funds")
                                Box(Modifier.size(24.dp), Alignment.Center) { Eye(c.muted) }
                            }
                        }
                    }
                    if (order.isEmpty()) Empty("No accounts", R.drawable.ic_account_balance)
                    else if (list) AccountList(cards, ::actions) { deleting = book.account(it) }
                    else Spacer(Modifier.height(height + cardStrip * (order.size - 1)))
                    Column(behind.padding(top = 24.dp, bottom = 24.dp + bars), Arrangement.spacedBy(12.dp)) {
                        val edge = Modifier.border(0.5.dp, c.hairline, RoundedCornerShape(16.dp))
                        BigButton("Add account", edge, R.drawable.ic_add, fill = c.card, color = c.text) { ui.push(form = true) { AccountForm() } }
                        if (order.size > 1) BigButton("New transfer", edge, R.drawable.ic_swap_horiz, fill = c.card, color = c.text) { ui.push(form = true) { TransactionForm(start = Template("", "", TransactionType.TRANSFER)) } }
                    }
                }
                if (!list) {
                    val shown = stack.front
                    if (showsCard && shown != null) CardDetails(shown, Modifier.offset { IntOffset(0, scroll.value + (height + gap).roundToPx()) }.fillMaxWidth().height((room - height - gap - pile).coerceAtLeast(0.dp))
                        .graphicsLayer { alpha = ((stack.open.value - 0.5f) * 2).coerceIn(0f, 1f); translationY = (1 - stack.open.value) * 60.dp.toPx() }) { deleting = book.account(shown) }
                    val sides = remember { CardSides(stack = true) }
                    LaunchedEffect(stack.opened) { sides.open = stack.opened; if (sides.turned != stack.opened) sides.turned = null }
                    CompositionLocalProvider(LocalCardSides provides sides) { Box(Modifier.matchParentSize().padding(horizontal = 20.dp)) {
                        for (card in stack.ids.mapNotNull { id -> cards.find { it.id == id } }) key(card.id) {
                            val id = card.id
                            val whole = if (stack.opened == null) id == stack.ids.last() else id == stack.opened
                            StackCard(stack, card, whole, haptic = { haptic.performHapticFeedback(it) }, flick = flick, actions = actions(id), onDrop = { mine = null; save(stack.ids) })
                        }
                    } }
                }
            }
        }
    }
    deleting?.let { DeleteAccount(it) { deleting = null } }
}

/** One card of the stack: tap to view it, hold it to move it, pull it down to put it back. */
@Composable
private fun StackCard(stack: CardStack, card: CardData, whole: Boolean, haptic: (HapticFeedbackType) -> Unit, flick: Float, actions: List<CustomAccessibilityAction>, onDrop: () -> Unit) {
    val id = card.id
    val place = stack.place(id)
    var pulled by remember { mutableFloatStateOf(0f) }
    val held = stack.held == id
    val size by animateFloatAsState(if (held) 1.03f else 1f, spring(0.7f, 400f), label = "held")
    // Also while it is on its way back, so it can be caught.
    val lifted = stack.front == id
    val pulls = lifted && remember(stack) { derivedStateOf { stack.opened != null || stack.open.value > 0.02f } }.value
    val drop by rememberUpdatedState(onDrop)
    val open = stack.opened
    val sides = LocalCardSides.current
    val shape = RoundedCornerShape(24.dp)
    // Keep deck order during the fold so the next card covers the returning one as they meet.
    AccountCard(card, Modifier.zIndex(if (held) 1f else 0f).graphicsLayer { translationY = stack.origin + place.value; scaleX = size; scaleY = size }
        .semantics { customActions = if (open == null) actions else emptyList() }
        .draggable(rememberDraggableState { pulled += it; stack.pull(pulled) }, Orientation.Vertical, pulls, onDragStarted = { pulled = 0f; stack.grab() }, onDragStopped = { stack.release(it, flick) })
        .clip(shape).clickable(onClickLabel = if (open == null) "View card" else "Back to all cards", role = Role.Button) { if (sides?.turnsBack(id) != true) stack.show(if (open == null) id else null) }
        .pointerInput(stack) {
            detectDragGesturesAfterLongPress({ stack.hold(id); if (stack.held == id) haptic(HapticFeedbackType.LongPress) }, { if (stack.held == id) { stack.drop(); drop() } }, { if (stack.held == id) { stack.drop(); drop() } }) { change, by ->
                change.consume()
                if (stack.held == id && stack.drag(by.y)) haptic(HapticFeedbackType.SegmentTick)
            }
        }, eye = whole, shown = { if (lifted) 1f else ((1 - stack.open.value) * 2.5f).coerceIn(0f, 1f) })
}

@Composable
private fun SortButton(cards: List<CardData>, sorted: Boolean, restore: () -> Unit, sort: (Comparator<CardData>) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val ways = listOf("Name" to compareBy<CardData> { it.name.lowercase() }, "Highest balance" to compareByDescending<CardData> { it.balance }, "Lowest balance" to compareBy<CardData> { it.balance })
    val now = if (sorted) ways.find { (_, by) -> cards.zipWithNext().all { (a, b) -> by.compare(a, b) <= 0 } }?.first else null
    Box {
        Row(Modifier.clip(CircleShape).clickable(role = Role.DropdownList) { open = true }.heightIn(min = 48.dp).padding(horizontal = 10.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
            Icon(painterResource(R.drawable.ic_swap_vert), null, Modifier.size(18.dp), c.apricot)
            Text("Sort", style = F.subhead.semi, color = c.apricot, maxLines = 1)
        }
        Menu(open, { open = false }, listOf(MenuItem("My order", if (now == null) R.drawable.ic_check else R.drawable.ic_swap_vert, action = restore)) +
            ways.map { (name, by) -> MenuItem(name, if (name == now) R.drawable.ic_check else if (name.startsWith("Lowest")) R.drawable.ic_arrow_upward else if (name == "Name") R.drawable.ic_list else R.drawable.ic_arrow_downward) { sort(by) } })
    }
}

/** Under the open card: what can be done with it, and its last payments. */
@Composable
private fun CardDetails(id: String, modifier: Modifier, onDelete: () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val latest = remember(book, id) { book.of(id).take(5) }
    var more by remember(id) { mutableStateOf(false) }
    Column(modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 16.dp), Arrangement.spacedBy(14.dp)) {
        Row(Modifier.height(IntrinsicSize.Min), Arrangement.spacedBy(8.dp)) {
            val tile = Modifier.weight(1f).fillMaxHeight()
            CardButton("Edit card", R.drawable.ic_edit_square, tile) { ui.push(form = true) { AccountForm(id) } }
            if (book.accounts.size > 1) {
                CardButton("Transfer", R.drawable.ic_swap_horiz, tile) { ui.push(form = true) { TransactionForm(start = Template("", "", TransactionType.TRANSFER, accountId = id)) } }
            }
            CardButton("Transactions", R.drawable.ic_list_alt, tile) { ui.push { AccountTransactionsPage(id) } }
            Box(tile) {
                CardButton("More", R.drawable.ic_more_horiz, Modifier.fillMaxSize()) { more = true }
                Menu(more, { more = false }, listOf(MenuItem("Delete account", R.drawable.ic_delete, color = c.error, action = onDelete)))
            }
        }
        Moves {
            Column(Modifier.movingCard(24.dp).fillMaxWidth().padding(horizontal = 18.dp, vertical = 6.dp)) {
                if (latest.isEmpty()) {
                    Box(Modifier.fillMaxWidth().heightIn(min = 60.dp), contentAlignment = Alignment.Center) {
                        Text("No transactions yet", style = F.subhead, color = c.muted)
                    }
                }
                MovingRows(latest, { it.id }, inset = null) { TransactionRow(it, showDate = true, hidden = ui.balancesHidden) }
            }
        }
    }
}

@Composable
private fun CardButton(title: String, icon: Int, modifier: Modifier, onClick: () -> Unit) =
    Column(modifier.heightIn(min = 60.dp).card(16.dp).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 4.dp, vertical = 8.dp),
        Arrangement.spacedBy(6.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        Box(Modifier.height(20.dp), contentAlignment = Alignment.Center) {
            Icon(painterResource(icon), null, Modifier.size(17.dp), c.accentIcon)
        }
        Fit(title, F.caption.copy(fontWeight = FontWeight.Medium), c.text, least = 0.6f)
    }

@Composable
private fun AccountList(cards: List<CardData>, actions: (String) -> List<CustomAccessibilityAction>, onDelete: (String) -> Unit) {
    val ui = LocalUi.current
    val hidden = ui.balancesHidden
    AnimatedVisibility(remember { MutableTransitionState(false).apply { targetState = true } }, enter = fadeIn() + slideInVertically { it / 12 }) {
        Rows(Modifier.card(24.dp), inset = 60.dp, endInset = 16.dp) {
            for (card in cards) key(card.id) {
                SwipeDelete(card.name, { onDelete(card.id) }, 0.dp) {
                    Row(Modifier.fillMaxWidth().background(c.card).clickable(onClickLabel = "Edit") { ui.push(form = true) { AccountForm(card.id) } }.semantics { customActions = actions(card.id) }.padding(16.dp, 8.dp).heightIn(min = 48.dp),
                        Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        CardLogo(card.style, size = 32.dp, tile = c.badge, ink = c.accentIcon)
                        Column(Modifier.weight(1f)) {
                            Text(card.name, style = F.subhead.semi, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(card.style.kind, style = F.caption, color = c.muted, maxLines = 1)
                        }
                        Column(Modifier.widthIn(max = 190.dp), horizontalAlignment = Alignment.End) {
                            HideableMoney(Money.format(card.balance), F.subhead.copy(fontWeight = FontWeight.Medium), if (card.balance < 0 && !hidden) c.error else c.text, align = Alignment.CenterEnd)
                            if (!hidden) FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.End)) {
                                if (card.income != 0L) Fit("+${Money.format(card.income)}", F.caption.semi, c.income, Modifier.semantics { contentDescription = "In ${Money.format(card.income)}" })
                                if (card.spending != 0L) Fit("-${Money.format(card.spending)}", F.caption.semi, c.error, Modifier.semantics { contentDescription = "Out ${Money.format(card.spending)}" })
                            }
                        }
                    }
                }
            }
        }
    }
}

/** Asks first. An account that is used can only go when its transactions move to another one. */
@Composable
private fun DeleteAccount(account: Account, close: () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    if (book.uses(account) == 0) return Ask("Delete ${account.name}?", "This account will be permanently removed.", "Delete", close = close) { ui.write("Couldn't delete") { deleteAccount(account.id) } }
    AlertDialog(close, { TextButton(close) { Text("Cancel", color = c.muted) } }, containerColor = c.card, title = { Text("${account.name} is used by ${plural(book.uses(account), "record")}", style = F.title3) }, text = {
        Column(Modifier.verticalScroll(rememberScrollState())) {
            val targets = book.accounts.filter { it.id != account.id }
            if (targets.isEmpty()) Text("Add another account first, then move the transactions to it.", style = F.subhead)
            for (to in targets) TextButton({ close(); ui.write("Couldn't delete") { deleteAccount(account.id, to.id) } }) { Text("Move them to ${to.name} and delete", style = F.subhead, color = c.error) }
        }
    })
}

// MARK: The editor

/** A new account, or the one with this [id]. The card on top shows every choice at once. */
@Composable
fun AccountForm(id: String? = null) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val account = lastKnown(book.account(id))
    if (id != null) {
        if (account == null) return
        LaunchedEffect(book.account(id) == null) { if (book.account(id) == null) ui.close(screen) }
    }
    val draft = rememberDraft("account", id, account)
    var name by draft.keep("name") { account?.name.orEmpty() }
    var provider by draft.keep("provider") { account?.provider ?: Provider.CASH }
    var typed by draft.keep("typed") { false } // the user chose the type
    var named by draft.keep("named") { "" } // the name that came with a logo
    var extra by draft.keep("extra") { account?.extra ?: AccountExtra() }
    var balance by draft.keep("balance") { "" }
    var split by draft.keep("split") { false }
    var source by draft.keep("source") { book.payable.firstOrNull()?.id }
    val style = CardStyle.of(provider, extra, id)
    val opening = if (balance.isBlank()) 0 else Money.parseBalance(balance)
    val splits = id == null && (opening ?: 0) > 0 && book.payable.isNotEmpty()
    val month = YearMonth.from(Ledger.today())
    val card = remember(book, month) { accountCards(book, month).find { it.id == id } } ?: CardData("", "", style, opening ?: 0)

    val asking = rememberAsking()
    FormPage(if (id == null) "New account" else "Edit account", onSave = {
        val from = source.takeIf { splits && split }
        val unnamed = NameRules.problem(name, book.accounts.filter { it.id != id }.map { it.name })
        if (unnamed != null) asking.ask(Spot.NAME, unnamed)
        else if (id != null) ui.save { // Only what this form shows: the rest, such as its place on Home, may have changed since.
            updateAccount(id, name, provider, this.book.account(id)?.extra?.copy(leftOutOfNetWorth = extra.leftOutOfNetWorth, note = extra.note, logo = extra.logo, design = extra.design, icon = extra.icon))
        }
        else if (opening == null) asking.ask(Spot.AMOUNT, "Invalid balance amount.")
        else ui.save { createAccount(name, provider, opening, extra, from) }
    }) {
        // A search may have scrolled the card away: picking brings it back, to show what changed.
        val view = remember { BringIntoViewRequester() }
        val looks = listOf(extra.logo, extra.design, extra.icon)
        val first = remember { looks }
        LaunchedEffect(looks) { if (looks != first) { delay(300); view.bringIntoView() } }
        AccountCard(card.copy(name = name, style = style), Modifier.bringIntoViewRequester(view))
        Section {
            Asked(asking, Spot.NAME, name) {
                FormRow {
                    Text("Name", style = F.body, color = c.text)
                    Input(name, accountNameHint, Modifier.weight(1f), style = F.body.copy(textAlign = TextAlign.End), label = "Name", caps = KeyboardCapitalization.Words) { name = it }
                }
            }
            Picker("Provider", Provider.entries, provider, { it.label }) { provider = it; typed = true }
        }
        Looks(provider, extra, style) { new ->
            // On an account that exists, the type also decides which bank alerts belong to it, so a logo never changes it.
            val logo = BankLogo.find(new.logo)
            if (id == null && logo != null && new.logo != extra.logo) {
                if (name.isBlank() || name == named) { name = logo.name; named = name }
                if (logo.provider != null || !typed) provider = logo.provider ?: Provider.OTHER
            }
            extra = new
        }
        if (account != null && account.provider != Provider.PAYLATER) Section { ValueRow("Bank QR", if (account.extra.qr == null) "None" else "Added") { ui.push { AccountQrPage(account.id) } } }
        if (id == null) Section("Opening balance", if (splits && split) "Move money from an existing account into this one. Your total balance stays the same." else "What is in it now. It can be negative, for example for a credit card.") {
            Asked(asking, Spot.AMOUNT, balance) { MoneyRow(balance, "Opening balance", negative = true) { balance = it } }
            Unfold(splits) {
                Column {
                    SegmentRow(listOf(false, true), split, { if (it) "Split from another account" else "New money" }) { split = it }
                    Unfold(split) { AccountPicker("Take from", book.payable, source) { source = it } }
                }
            }
        } else Section("Balance", "Changing the opening balance makes it the current balance right now; earlier history is kept but no longer counted. A recorded adjustment adds a dated entry to transaction history.") {
            ValueRow("Opening balance", if (ui.balancesHidden) "••••" else Money.format(account!!.startingSen))
            ActionRow("Change Opening Balance") { ui.push(form = true) { OpeningForm(account!!) } }
            ActionRow("Adjust Balance With Record") { ui.push(form = true) { AdjustForm(account!!, book.balances[id] ?: 0) } }
        }
        Section {
            SwitchRow("Count in Net Worth", extra.leftOutOfNetWorth != true) { extra = extra.copy(leftOutOfNetWorth = if (it) null else true) }
            InputRow(extra.note.orEmpty(), "Note (optional)", 4) { extra = extra.copy(note = it.ifEmpty { null }) }
        }
    }
}

/** Logo, design and icon. Each row unfolds its choices, one row at a time so the card stays in sight. */
@Composable
private fun Looks(provider: Provider, extra: AccountExtra, style: CardStyle, onChange: (AccountExtra) -> Unit) {
    var unfolded by remember { mutableStateOf<String?>(null) }
    val context = LocalContext.current
    val automatic = style.payLaterAccountId?.let { LocalBook.current[Kinds.payLaterAccounts][it]?.provider }
        ?.takeIf { it.imageName?.let { name -> context.resources.getIdentifier(name, "drawable", context.packageName) != 0 } == true }
    val focus = LocalFocusManager.current
    val keyboard = WindowInsets.ime.getBottom(LocalDensity.current)
    @Composable fun row(title: String, value: String, choices: @Composable () -> Unit) {
        val on = unfolded == title
        val turn by animateFloatAsState(if (on) 180f else 0f, snappy(), label = "arrow")
        FormRow(Modifier.clickable(onClickLabel = if (on) "Hide choices" else "Show choices", role = Role.Button) { unfolded = title.takeIf { !on } }) {
            Text(title, Modifier.weight(1f), style = F.body, color = c.text)
            Text(value, Modifier.widthIn(max = 180.dp), style = F.body, color = c.apricot, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Icon(painterResource(R.drawable.ic_keyboard_arrow_down), null, Modifier.size(20.dp).graphicsLayer { rotationZ = turn }, c.apricot)
        }
        Unfold(on) {
            // What was unfolded, or found while typing, isn't left below the screen or behind the keyboard.
            val view = remember { BringIntoViewRequester() }
            LaunchedEffect(on, keyboard) { if (on) { delay(150); view.bringIntoView() } }
            Column(Modifier.bringIntoViewRequester(view).fillMaxWidth().padding(vertical = 10.dp)) { choices() }
        }
    }
    Section {
        row("Logo", style.logo?.name ?: automatic?.title ?: "None") {
            var search by remember { mutableStateOf("") }
            val found = remember(search) { SearchText(search).let { typed -> BankLogo.all.filter { typed.finds(it.name) } } }
            Row(Modifier.padding(horizontal = 16.dp).fillMaxWidth().clip(CircleShape).background(c.raised).heightIn(min = 44.dp).padding(start = 12.dp, end = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.ic_search), null, Modifier.size(20.dp), c.muted)
                Input(search, "Search", Modifier.weight(1f), caps = KeyboardCapitalization.None, style = F.subhead, label = "Search banks and e-wallets") { search = it }
            }
            LazyRow(Modifier.fillMaxWidth().padding(top = 8.dp), rememberLazyListState((found.indexOf(style.logo) + 1).coerceAtLeast(1) - 1), PaddingValues(horizontal = 12.dp)) {
                if (search.isBlank()) item { Choice("None", style.logo == null && automatic == null, { onChange(extra.copy(logo = CardStyle.NO_LOGO)) }) { CardLogo(style.copy(logo = null, payLaterAccountId = null), 52.dp, c.badge, c.accentIcon) } }
                items(found, { it.id }) { logo -> Choice(logo.name, style.logo == logo, { focus.clearFocus(); onChange(extra.copy(logo = logo.id)) }) { CardLogo(style.copy(logo = logo), 52.dp, c.badge, c.accentIcon) } }
            }
            if (found.isEmpty()) Note("Nothing called \"${search.trim()}\" here.", Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp))
        }
        row("Card design", CardDesign.find(extra.design)?.name ?: "Automatic") {
            DesignChoices(extra.design, CardStyle.of(provider, extra.copy(design = null)).design) { onChange(extra.copy(design = it)) }
        }
        row("Icon", style.icon.name) {
            LazyRow(Modifier.fillMaxWidth(), contentPadding = PaddingValues(horizontal = 12.dp)) {
                items(CardIcon.all) { icon -> Choice(icon.name, style.icon == icon, { onChange(extra.copy(icon = icon.id)) }) { CardLogo(style.copy(logo = null, icon = icon, payLaterAccountId = null), 52.dp, c.badge, c.accentIcon) } }
            }
            if (style.logo != null) Note("Shows while Logo is None.", Modifier.padding(start = 16.dp, end = 16.dp, top = 8.dp))
        }
    }
}

/** The card designs, each as a small card. Null is the [automatic] one. */
@Composable
fun DesignChoices(chosen: String?, automatic: CardDesign, /** Before the designs. */ leading: (@Composable () -> Unit)? = null,
    /** What is chosen is in [leading], so no design is: an id that names none would otherwise pass for Automatic. */ elsewhere: Boolean = false, onChange: (String?) -> Unit) =
    LazyRow(Modifier.fillMaxWidth(), rememberLazyListState(CardDesign.all.indexOfFirst { it.id == chosen }.coerceAtLeast(0)), PaddingValues(horizontal = 12.dp)) {
        if (leading != null) item { leading() }
        items(listOf(null) + CardDesign.all) { design ->
            Choice(design?.name ?: "Automatic", !elsewhere && CardDesign.find(chosen) == design, { onChange(design?.id) }, 104.dp) { CardFace(design ?: automatic, Modifier.size(88.dp, 56.dp), 12.dp) }
        }
    }

@Composable
fun Choice(name: String, chosen: Boolean, onClick: () -> Unit, width: Dp = 76.dp, picture: @Composable () -> Unit) {
    val ring by animateColorAsState(if (chosen) c.controlAccent else c.controlAccent.copy(alpha = 0f), label = "ring")
    Column(Modifier.width(width).clip(RoundedCornerShape(16.dp)).clickable(role = Role.RadioButton, onClick = onClick).semantics { selected = chosen }.padding(2.dp), Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
        Box(Modifier.border(2.dp, ring, RoundedCornerShape(16.dp)).padding(5.dp)) { picture() }
        Text(name, style = F.caption2, color = if (chosen) c.text else c.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

private const val badAmount = "Use digits with an optional decimal point, like 12.50."

@Composable
private fun OpeningForm(account: Account) {
    val ui = LocalUi.current
    var amount by remember { mutableStateOf(Money.plain(account.startingSen)) }
    val asking = rememberAsking()
    FormPage("Change opening balance", onSave = {
        val sen = Money.parseBalance(amount)
        if (sen == null) asking.ask(Spot.AMOUNT, badAmount) else ui.save { setOpeningBalance(account.id, sen) }
    }) { Section("Opening balance", "This changes the baseline for the account. It does not add a transaction.") { Asked(asking, Spot.AMOUNT, amount) { MoneyRow(amount, negative = true) { amount = it } } } }
}

@Composable
private fun AdjustForm(account: Account, balance: Long) {
    val ui = LocalUi.current
    var target by remember { mutableStateOf(Money.plain(balance)) }
    var reason by remember { mutableStateOf("") }
    val sen = Money.parseBalance(target)
    val asking = rememberAsking()
    FormPage("Adjust balance", onSave = {
        if (sen == null) asking.ask(Spot.AMOUNT, badAmount) else if (sen == balance) asking.ask(Spot.AMOUNT, "Enter a balance different from the current balance.") else ui.save { adjustBalance(account.id, sen, reason) }
    }) {
        Section("Balance change") {
            ValueRow("Current balance", Money.format(balance))
            Asked(asking, Spot.AMOUNT, target) { MoneyRow(target, "New balance", negative = true) { target = it } }
            if (sen != null) ValueRow("Recorded change", (if (sen > balance) "+" else "") + Money.format(sen - balance))
        }
        Section("Note", "The change and date appear in transaction history, with your note if you add one. Spending and income totals are unaffected.") { InputRow(reason, "Reason (optional)", 4) { reason = it } }
    }
}

