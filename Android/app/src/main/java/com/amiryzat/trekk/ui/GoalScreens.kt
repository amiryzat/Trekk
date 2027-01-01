package com.amiryzat.trekk.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.draw.drawBehind
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.AnimationVector4D
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.VisibilityThreshold
import androidx.compose.animation.core.tween
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layoutId
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.togetherWith
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.YearMonth

@Composable
fun GoalsTab() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    var adding by remember { mutableStateOf<SavingsGoal?>(null) }
    val title = { b: Budget -> book.category(b.categoryId)?.name ?: "Overall budget" }
    val budgets = remember(book, today) { book.orderedBudgets().map { Triple(it, title(it), BudgetPlan.status(it, today, book.confirmed)) } }
    // The card follows once the form that changed something is out of the way, so that its movement is seen.
    val inSight by remember { derivedStateOf { ui.stack.none { it.shown.value > 0.05f } } }
    val seen = remember { arrayOf(budgets) }
    if (inSight) seen[0] = budgets
    val shown = seen[0]
    TabList(gap = 10.dp, beyond = 600.dp) {
        item {
            TabTitle("Goals") {
                MenuButton(R.drawable.ic_add, "Add", listOf(MenuItem("Add Budget", R.drawable.ic_speed) { ui.push(form = true) { BudgetForm(null) } },
                    MenuItem("Add Savings Goal", R.drawable.ic_target) { ui.push(form = true) { GoalForm(null) } }))
            }
        }
        item { Heading("Subscriptions") }
        item { SubscriptionCard() }
        item {
            val debts = remember(book) { book.debts().size }
            Heading("Loans & BNPL") { if (book.purchases.isNotEmpty() || debts > 0) MoreLink(if (debts > plansShown) "Show all $debts" else "Bills & Debt") { ui.push { BillsPage(true) } } }
        }
        item("plans") { PlansCard(today) }
        if (shown.isNotEmpty()) item("budgets") { BudgetsCard(shown) }
        if (book.goals.isNotEmpty()) item { Heading("Savings Goals") }
        items(book.goals, { it.id }) { goal ->
            SwipeDelete(goal.name, { ui.write("Couldn't delete") { remove(Kinds.goals, goal.id) } }) {
                ProgressCard(R.drawable.ic_target, goal.name, goal.savedSen, goal.targetSen, "Saved", "Goal", c.income, c.income, { AddPill("Add to ${goal.name}") { adding = goal } }, goalNotes(goal, today)) { ui.push(form = true) { GoalForm(goal) } }
            }
        }
    }
    adding?.let { goal ->
        var amount by remember { mutableStateOf("") }
        AlertDialog({ adding = null }, {
            TextButton({
                val sen = Money.parse(amount)
                adding = null
                if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount) else ui.write { addToGoal(goal.id, sen) }
            }) { Text("Add", style = F.subhead.semi, color = c.amber) }
        }, dismissButton = { TextButton({ adding = null }) { Text("Cancel", color = c.muted) } }, title = { Text("Add to ${goal.name}", style = F.title3) }, containerColor = c.card, text = {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text("This is added to what you've already saved.", style = F.subhead, color = c.muted)
                MoneyInput(amount, Modifier.fillMaxWidth().card(12.dp, c.raised).padding(14.dp, 8.dp).heightIn(min = 36.dp)) { amount = it }
            }
        })
    }
}

private const val plansShown = 3

/** The plans with the nearest payments, and a way to add one. All of them are in Bills & Debt. */
@Composable
private fun PlansCard(today: LocalDate) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val debts = remember(book) { book.debts() }
    val shown = debts.take(plansShown)
    Column(Modifier.movingCard(18.dp).padding(16.dp), Arrangement.spacedBy(4.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            RollingText("${Money.format(book.ledger.outstandingSen)} owed", F.headline, c.text, Modifier.weight(1f))
            AddPill("Add plan") { ui.push(form = true) { LoanForm() } }
        }
        // What is due next. What is left stands on the plan's page.
        if (shown.isNotEmpty()) MovingRows(shown, { it.key }, inset = 58.dp) { debt ->
            DueRow({ ProviderBadge(debt.provider, debt.logo, 46.dp) }, debt.title,
                listOfNotNull(debt.next?.due?.dueText(today) ?: debt.lender, debt.paid?.let { "${it.first} of ${it.second} paid" }).joinToString(" · "),
                debt.next?.status(today) == LineStatus.OVERDUE, debt.next?.let { Money.format(it.remainingSen) }, Modifier.clickable { debt.open(ui) }, oneLine = true)
        }
    }
}

private typealias BudgetRow = Triple<Budget, String, BudgetStatus>

/** One card as wide as the page with the budgets in it. */
@Composable
private fun BudgetsCard(budgets: List<BudgetRow>) {
    val ui = LocalUi.current
    var expanded by rememberSaveable { mutableStateOf(false) }
    val folds = budgets.size > BudgetPlan.shownFirst
    if (!folds) expanded = false
    val visible = if (expanded) budgets else budgets.take(BudgetPlan.shownFirst)
    Column(Modifier.movingCard(22.dp).padding(16.dp), Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(if (budgets.all { it.third.period == RepeatCycle.MONTHLY }) "Monthly Budgets" else "Budgets", Modifier.weight(1f).semantics { heading() }, style = F.headline, color = c.text)
            AddPill("Add Budget") { ui.push(form = true) { BudgetForm(null) } }
        }
        BudgetGrid(visible, folds, move = { id, target -> ui.write { moveBudget(id, target) } }) {
            Row(Modifier.clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) { expanded = !expanded }.heightIn(min = 44.dp),
                Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                val turn by animateFloatAsState(if (expanded) 180f else 0f, snappy(), label = "more")
                Text(if (expanded) "Show less" else "Show more", style = F.subhead.semi, color = c.apricot)
                Icon(painterResource(R.drawable.ic_keyboard_arrow_down), null, Modifier.size(20.dp).graphicsLayer { rotationZ = turn }, c.apricot)
            }
        }
    }
}

/** What a budget's card looks like, by how many share its row. */
private enum class BudgetLook(val inset: Dp, val ring: Dp) { WIDE(16.dp, 60.dp), HALF(12.dp, 48.dp), SMALL(10.dp, 42.dp) }

/** Where a budget's card is, or is on its way to. */
private class BudgetSpot(var row: BudgetRow?, shown: Boolean) {
    val id get() = row?.first?.id
    var look = BudgetLook.WIDE
    var width = 0.dp
    var target = Rect.Zero
    var at: Animatable<Rect, AnimationVector4D>? = null
    val alpha = Animatable(if (shown) 1f else 0f)
    var isNew = false
    var leaves = false
}

/** The held card. [grip]: where on it the finger is, as a part of its size, so it stays there when the card resizes. */
private data class BudgetDrag(val id: String, val finger: Offset, val grip: Offset, val moved: Boolean = false) {
    fun place(size: Size) = Offset(finger.x - grip.x * size.width, finger.y - grip.y * size.height)
}

/** How the others make room for a held card, and how it goes to its place. Without a bounce, or neighbours would overlap. */
private fun <T> making(threshold: T? = null) = springy(0.32f, threshold = threshold)
private const val HELD = 1.03f

/** Rows of equally wide cards that fill the width. As in Moving.kt all are laid out in their new places at once, and what is drawn glides there. */
@Composable
private fun BudgetGrid(saved: List<BudgetRow>, folds: Boolean, move: (String, String) -> Unit, more: @Composable () -> Unit) = BoxWithConstraints(Modifier.fillMaxWidth()) {
    val ids = saved.map { it.first.id }
    // The order while a card is held, and until the saved one arrives.
    var order by remember(ids) { mutableStateOf(ids) }
    val visible = remember(saved, order) { order.mapNotNull { id -> saved.find { it.first.id == id } } }
    val budgets = remember(visible, folds) { if (folds) visible + null else visible }
    val room = maxWidth
    val gap = 8.dp
    // Large text gets fewer beside each other.
    val rows = BudgetPlan.rows(visible.size, (room.value / LocalDensity.current.fontScale).let { if (it >= 290 && !folds) 3 else if (it >= 230) 2 else 1 })
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    val spots = remember { mutableListOf<BudgetSpot>() }
    var drag by remember(ids) { mutableStateOf<BudgetDrag?>(null) }
    /** The held card, and the one on its way to its place. It stays above the others. */
    var lifted by remember { mutableStateOf<String?>(null) }
    val lift = animateFloatAsState(if (drag?.moved == true && ids.size > 1) HELD else 1f, making(), label = "lift")
    // Where the cards belong, in order. The finger is compared with these and never with a card that still moves, or two cards would swap back and forth under it.
    val places = remember { mutableListOf<Rect>() }
    val drop by rememberUpdatedState(move)
    fun release(held: BudgetDrag) {
        val spot = spots.find { it.id == held.id }
        val at = spot?.at
        if (at != null) scope.launch(start = CoroutineStart.UNDISPATCHED) {
            at.snapTo(Rect(held.place(at.value.size), at.value.size))
            drag = null
            at.animateTo(spot.target, making(Rect.VisibilityThreshold))
            if (drag == null && lifted == held.id) lifted = null
        } else { drag = null; lifted = null }
    }
    var gone by remember { mutableIntStateOf(0) }
    remember(budgets, rows, room, gone) {
        val first = spots.isEmpty()
        val old = spots.associateBy { it.id }
        val stay = budgets.map { row -> old[row?.first?.id]?.also { it.row = row; it.leaves = false; it.isNew = false } ?: BudgetSpot(row, first).also { it.isNew = true } }
        var next = 0
        for (count in rows) repeat(count) { stay[next++].run { look = BudgetLook.entries[count - 1]; width = (room - gap * (count - 1)) / count } }
        val rest = spots.filter { it !in stay }.onEach { it.leaves = true }
        spots.clear(); spots.addAll(rest + stay)
    }
    LaunchedEffect(budgets) {
        for (spot in spots.toList()) if (spot.leaves || spot.alpha.value < 1f) launch {
            spot.alpha.animateTo(if (spot.leaves) 0f else 1f, if (spot.leaves) tween(150) else tween(220, 80))
            if (spot.leaves && spots.remove(spot)) gone++
        }
    }
    Layout({
        for (spot in spots) key(spot.id) {
            val row = spot.row
            val status = row?.third
            val fill = if (c.dark || status == null) c.raised else
                c.compactBudgetInk(status).copy(alpha = if (status.spentSen <= 0) 0.035f else 0.075f).compositeOver(c.card)
            val id = spot.id
            val opener = remember { Opener() }
            var menu by remember { mutableStateOf(false) }
            var delete by remember { mutableStateOf(false) }
            Box(Modifier.graphicsLayer {
                alpha = spot.alpha.value; compositingStrategy = CompositingStrategy.ModulateAlpha
                if (!spot.leaves && row != null) { scaleX = 0.92f + 0.08f * alpha; scaleY = scaleX }
            }.then(if (spot.leaves) Modifier.clearAndSetSemantics {} else Modifier).then(if (row == null) Modifier else Modifier.opener(opener).drawWithContent {
                val at = spot.at?.value ?: return@drawWithContent
                // What unfolds comes out from behind Show more.
                val edge = if (id == lifted) at.bottom else spots.last().takeIf { it.row == null }?.at?.value?.top ?: at.bottom
                val now = Size(at.width, minOf(at.height, edge - at.top).coerceAtLeast(0f))
                val radius = CornerRadius(16.dp.toPx())
                clipPath(Path().apply { addRoundRect(RoundRect(Rect(Offset.Zero, now), radius)) }) {
                    drawRect(fill, size = now)
                    this@drawWithContent.drawContent()
                }
            }), propagateMinConstraints = true) {
                if (row == null || id == null) more() else {
                    val ui = LocalUi.current
                    val index = ids.indexOf(id)
                    val open = { ui.push(from = opener) { BudgetPage(row.first) } }
                    val actions = buildList {
                        if (index < 0) return@buildList
                        ids.getOrNull(index - 1)?.let { earlier -> add(CustomAccessibilityAction("Move earlier") { move(id, earlier); true }) }
                        ids.getOrNull(index + 1)?.let { later -> add(CustomAccessibilityAction("Move later") { move(id, later); true }) }
                        add(CustomAccessibilityAction("Delete") { delete = true; true })
                    }
                    val modifier = Modifier.clickable(enabled = !spot.leaves, onClick = open).pointerInput(ids) {
                        // shortcut: drops use visible cards, use edge scrolling if moving across several screens in one drag becomes necessary.
                        detectDragGesturesAfterLongPress(onDragStart = { point ->
                            val at = spot.at?.value
                            if (index >= 0 && at != null && drag == null) {
                                drag = BudgetDrag(id, at.topLeft + point, Offset(point.x / at.width, point.y / at.height))
                                lifted = id
                                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            }
                        }, onDragEnd = {
                            drag?.takeIf { it.id == id }?.let { held ->
                                if (!held.moved) menu = true
                                val to = order.indexOf(id)
                                release(held)
                                if (to != index) drop(id, ids[to]) // `order` stays until the saved one arrives
                            }
                        }, onDragCancel = { drag?.takeIf { it.id == id }?.let { order = ids; release(it) } }) { change, by ->
                            change.consume()
                            val held = drag?.takeIf { it.id == id } ?: return@detectDragGesturesAfterLongPress
                            val finger = held.finger + by * HELD
                            drag = held.copy(finger = finger, moved = true)
                            val to = places.indexOfFirst { it.contains(finger) }
                            if (to in ids.indices && to != order.indexOf(id)) order = (order - id).toMutableList().apply { add(to, id) }
                        }
                    }
                    BudgetCard(row, spot.look, spot.width, modifier, open, actions) { spot.at?.value?.width ?: 0f }
                    Menu(menu, { menu = false }, listOf(MenuItem("Delete", R.drawable.ic_delete, color = c.error) { delete = true }))
                    if (delete) Ask("Delete ${row.second}?", "This budget will be removed. Your transactions stay.", "Delete", close = { delete = false }) {
                        ui.write("Couldn't delete") { remove(Kinds.budgets, id) }
                    }
                }
            }
        }
    }, Modifier.fillMaxWidth()) { children, limits ->
        val space = gap.roundToPx()
        val placed = spots.mapIndexed { i, spot -> children[i].measure(Constraints.fixedWidth(if (spot.leaves) spot.target.width.toInt() else if (spot.row == null) limits.maxWidth else spot.width.roundToPx())) }
        fun put(i: Int, x: Int, y: Int, tall: Int) = spots[i].run {
            val goal = Rect(Offset(x.toFloat(), y.toFloat()), Size(placed[i].width.toFloat(), tall.toFloat()))
            val from = at
            if (from == null) at = Animatable(goal, Rect.VectorConverter)
            else if (target != goal) scope.launch { from.animateTo(goal, if (lifted != null) making(Rect.VisibilityThreshold) else snappy(Rect.VisibilityThreshold)) }
            target = goal
        }
        var y = 0
        var next = spots.count { it.leaves }
        val first = next
        for (count in rows) {
            val tall = (next until next + count).maxOf { placed[it].height }
            repeat(count) { put(next, it * (placed[next].width + space), y, tall); next++ }
            y += tall + space
        }
        y -= space
        places.clear(); for (i in first until next) places += spots[i].target
        if (next < spots.size) { put(next, 0, y + 6.dp.roundToPx(), placed[next].height); y += placed[next].height - 2.dp.roundToPx() }
        layout(limits.maxWidth, maxOf(0, y)) {
            // A new one lies under those that still make room for it.
            spots.forEachIndexed { i, spot ->
                placed[i].placeWithLayer(0, 0, if (spot.id != null && spot.id == lifted) 1f else if (spot.isNew) -1f else 0f) {
                    val frame = spot.at!!.value
                    val held = drag?.takeIf { it.id == spot.id && it.moved && ids.size > 1 }
                    val at = held?.place(frame.size) ?: frame.topLeft
                    translationX = at.x; translationY = at.y
                    if (spot.id == lifted) { scaleX = lift.value; scaleY = lift.value }
                }
            }
        }
    }
}

private fun Palette.compactBudgetInk(status: BudgetStatus) = when {
    status.health == BudgetStatus.Health.OVER -> budgetOver
    !dark && status.health == BudgetStatus.Health.NEAR -> caution
    else -> budgetWithin
}

/** A budget: whose it is, what was spent, and what is left. The ring stays where it is at every size; the words of the new size fade in at their place while the old ones fade out.
 *  [width]: the one it ends up with, so that no line changes while the card resizes. [now]: the one it has at the moment. */
@Composable
private fun BudgetCard(row: BudgetRow, look: BudgetLook, width: Dp, modifier: Modifier, open: (() -> Unit)?,
    actions: List<CustomAccessibilityAction>, now: () -> Float) {
    val (budget, name, status) = row
    val category = LocalBook.current.category(budget.categoryId)
    val percent = maxOf(status.spentSen * 100 / status.limitSen, 0)
    val color = c.compactBudgetInk(status)
    val spokenStatus = when {
        !status.isRestDay && status.remainingSen == 0L -> status.line
        status.health == BudgetStatus.Health.NEAR -> "Almost used up. ${status.note}"
        else -> status.note
    }
    val inset = animateDpAsState(look.inset, snappy(), label = "inset")
    val ring = animateDpAsState(look.ring, snappy(), label = "ring")
    Box(modifier.clearAndSetSemantics {
        if (open != null) { role = Role.Button; onClick("Open budget") { open(); true } }
        contentDescription = "$name, $percent%. Spent ${Money.format(status.spentSen)} of ${Money.format(status.limitSen)}. $spokenStatus"
        customActions = actions
    }) {
        Layout({
            BudgetRing(category?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_speed, color, status.spentSen.toFloat() / status.limitSen, look.ring)
            Text("$percent%", style = (if (look == BudgetLook.SMALL) F.caption2 else F.caption).semi, color = if (c.dark && status.health == BudgetStatus.Health.FINE) c.muted else color, maxLines = 1)
            for (one in BudgetLook.entries) key(one) {
                AnimatedVisibility(one == look, Modifier.layoutId(one), fadeIn(tween(250, 120)), fadeOut(tween(120))) {
                    val kept = remember { arrayOf(width) }
                    if (one == look) kept[0] = width
                    BudgetWords(name, status, color, one, kept[0])
                }
            }
        }) { children, limits ->
            val placed = children.map { it.measure(Constraints()) }
            // Only the words of the size it ends up with count.
            val words = children.indices.drop(2).associateBy { children[it].layoutId as BudgetLook }
            val tall = words[look]?.let { placed[it].height } ?: 0
            val rest = look.ring.roundToPx()
            layout(limits.maxWidth, look.inset.roundToPx() * 2 + if (look == BudgetLook.WIDE) maxOf(rest, tall) else rest + 10.dp.roundToPx() + tall) {
                placed[0].placeWithLayer(0, 0) {
                    transformOrigin = TransformOrigin(0f, 0f)
                    translationX = inset.value.toPx(); translationY = translationX
                    scaleX = ring.value / look.ring; scaleY = scaleX
                }
                placed[1].placeWithLayer(0, 0) { translationX = now() - inset.value.toPx() - size.width; translationY = inset.value.toPx() }
                for ((one, i) in words) {
                    val edge = one.inset.roundToPx()
                    val size = one.ring.roundToPx()
                    if (one == BudgetLook.WIDE) placed[i].place(edge + size + 14.dp.roundToPx(), edge + maxOf(0, size - placed[i].height) / 2) else placed[i].place(edge, edge + size + 10.dp.roundToPx())
                }
            }
        }
    }
}

/** [width]: the card's. */
@Composable
private fun BudgetWords(name: String, status: BudgetStatus, color: Color, look: BudgetLook, width: Dp) {
    val wide = look == BudgetLook.WIDE
    val small = look == BudgetLook.SMALL
    val room = width - look.inset * 2 - if (wide) look.ring + 14.dp else 0.dp
    Column(Modifier.width(room), Arrangement.spacedBy(2.dp)) {
        (if (small) F.footnote else F.subhead).copy(fontWeight = FontWeight.Medium).let { Fit(name, it, c.muted, Modifier.padding(end = if (wide) 48.dp else 0.dp).tall(it), least = 0.65f) } // the percentage stands there
        (if (wide) F.title2 else if (small) F.callout else F.title3).bold.let { RollingText(Money.format(status.spentSen), it, c.text, Modifier.tall(it), least = 0.65f) }
        val font = (if (wide) F.footnote else if (small) F.caption2 else F.caption).semi
        Fit(status.line, font, color, Modifier.tall(font), least = 0.65f)
    }
}

/** As tall as its font, also when the text has to shrink, so that the lines of neighbours stay level. */
@Composable
private fun Modifier.tall(style: TextStyle) = heightIn(min = with(LocalDensity.current) { style.lineHeight.toDp() }).wrapContentHeight()

/** A category's icon with what is used up around it, in the colour of how the budget is doing. */
@Composable
private fun BudgetRing(icon: Int, ink: Color, progress: Float, size: Dp) {
    val shown by animateFloatAsState(progress.coerceIn(0f, 1f), tween(400), label = "budget")
    val fill = c.tint(ink)
    Box(Modifier.size(size).drawBehind {
        val line = Stroke(this.size.width / 14, cap = StrokeCap.Round)
        drawCircle(fill, this.size.width / 2 - line.width * 1.75f)
        drawCircle(ink.copy(alpha = 0.22f), this.size.width / 2 - line.width / 2, style = line)
        if (shown > 0) drawArc(ink, -90f, 360 * shown, false, Offset(line.width / 2, line.width / 2), Size(this.size.width - line.width, this.size.height - line.width), style = line)
    }, Alignment.Center) { Icon(painterResource(icon), null, Modifier.size(size * 0.39f), ink) }
}

@Composable
private fun ProgressCard(icon: Int, title: String, part: Long, whole: Long, partName: String, wholeName: String, color: Color, ink: Color, extra: @Composable () -> Unit = {},
    notes: List<String> = emptyList(), noteColor: Color = c.muted, onClick: () -> Unit) =
    Column(Modifier.card(18.dp).clickable(onClickLabel = "Edit", onClick = onClick).padding(16.dp), Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(painterResource(icon), null, Modifier.size(22.dp), c.text)
            Text(title, Modifier.weight(1f), style = F.headline, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("${maxOf(part * 100 / whole, 0)}%", style = F.caption.semi, color = ink)
            extra()
        }
        Track(part.toFloat() / whole, color)
        Row { Note("$partName ${Money.format(part)}", Modifier.weight(1f)); Note("$wholeName ${Money.format(whole)}") }
        for (note in notes) Note(note, color = noteColor)
    }

/** Only for a goal with a deadline or automatic saving. */
private fun goalNotes(goal: SavingsGoal, today: LocalDate): List<String> = goal.extra.run {
    if (this == GoalExtra()) return emptyList()
    if (goal.savedSen >= goal.targetSen) return listOf("Reached")
    listOfNotNull(deadline?.let { deadlineNote(goal.targetSen, goal.savedSen, it, today) },
        if (autoSen != null && autoCycle != null && autoNext != null) "Adds ${Money.format(autoSen)} ${autoCycle.label.lowercase()} · next ${autoNext.short}" else null)
}

private fun deadlineNote(target: Long, saved: Long, deadline: LocalDate, today: LocalDate) = when {
    deadline < today -> "The deadline was ${deadline.short}"
    GoalPlan.monthsLeft(deadline, today) == 1 -> "${Money.format(target - saved)} to go by ${deadline.short}"
    else -> "${Money.format(GoalPlan.monthlySen(target, saved, deadline, today))} a month to get there by ${deadline.short}"
}

/** A budget opened: how it stands, two buttons, and what was spent on it in its period. */
@Composable
internal fun BudgetPage(opened: Budget) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val today = Ledger.today()
    var category by rememberSaveable { mutableStateOf(opened.categoryId) } // there is one budget for each
    val last = remember { arrayOf(opened) } // still there while the page of a deleted one closes
    val budget = book.budgets.find { it.categoryId == category }?.also { last[0] = it } ?: last[0]
    val name = book.category(budget.categoryId)?.name ?: "Overall budget"
    val status = remember(book, budget, today) { BudgetPlan.status(budget, today, book.confirmed) }
    val rows = remember(book, status) { BudgetPlan.payments(budget, status, book.confirmed).sortedByDescending { it.occurredAt } }
    Page(name) {
        item("budget") {
            Column(Modifier.card(22.dp).fillMaxWidth().clickable(onClickLabel = "Edit budget") {
                ui.push(form = true) { BudgetForm(budget, deleted = { ui.close(screen) }) { category = it } }
            }.padding(16.dp), Arrangement.spacedBy(16.dp)) {
                val color = if (status.health == BudgetStatus.Health.OVER) c.budgetOver else c.budgetWithin
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
                    BudgetRing(book.category(budget.categoryId)?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_speed,
                        color, status.spentSen.toFloat() / status.limitSen, 60.dp)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(name, style = F.subhead, color = c.muted, maxLines = 1)
                        Fit(Money.format(status.spentSen), F.title2.bold, c.text)
                    }
                    Text("${maxOf(0, status.spentSen * 100 / status.limitSen)}%", style = F.caption.semi,
                        color = if (status.health == BudgetStatus.Health.FINE) c.muted else color, maxLines = 1)
                }
                HorizontalDivider(thickness = 0.5.dp, color = c.divider)
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text("Budget", style = F.caption, color = c.muted)
                        Fit(Money.format(status.limitSen), F.subhead.semi, c.text)
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(if (status.isRestDay) "Today" else if (status.remainingSen < 0) "Over" else "Remaining", style = F.caption, color = c.muted)
                        Fit(if (status.isRestDay) "No limit" else Money.format(kotlin.math.abs(status.remainingSen)), F.subhead.semi, color)
                    }
                }
            }
        }
        if (rows.isNotEmpty()) item("transactions-heading") { Text("Transactions", Modifier.padding(top = 12.dp), style = F.headline.semi, color = c.text) }
        if (rows.isEmpty()) emptyBelow("No spending ${status.`when`}", R.drawable.ic_inbox) else byDay(rows)
    }
}

@Composable
private fun BudgetForm(budget: Budget?, deleted: () -> Unit = {}, saved: (String?) -> Unit = {}) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val draft = rememberDraft("budget", budget?.id, budget)
    var category by draft.keep("category") { budget?.categoryId }
    var amount by draft.keep("amount") { budget?.limitSen?.let(Money::plain).orEmpty() }
    var period by draft.keep("period") { budget?.extra?.period ?: RepeatCycle.MONTHLY }
    var days by draft.keep("days") { budget?.extra?.days ?: (1..7).toList() }
    val context = androidx.compose.ui.platform.LocalContext.current
    var alerts by remember { mutableStateOf(BudgetAlerts.isOn(context)) }
    var deleting by remember { mutableStateOf(false) }
    if (deleting && budget != null) Ask("Delete this budget?", "Your transactions stay.", "Delete", close = { deleting = false }) {
        ui.write("Couldn't delete", { ui.close(screen); deleted() }) { remove(Kinds.budgets, budget.id) }
    }
    val asking = rememberAsking()
    FormPage(if (budget == null) "New budget" else "Edit budget", onSave = {
        val sen = Money.parse(amount)
        if (sen == null) asking.ask(Spot.AMOUNT, Money.problem(amount))
        else ui.write(then = { saved(category); ui.close(screen) }) { setBudget(category, sen, budgetExtra(period, days)); if (budget != null && budget.categoryId != category) remove(Kinds.budgets, budget.id) }
    }) {
        Section {
            MainCategoryPicker(category, "Applies to", "All spending") { category = it }
            val limit = if (period == RepeatCycle.FORTNIGHTLY) "2-week limit" else "${period.label} limit"
            Asked(asking, Spot.AMOUNT, amount) { LabelRow(limit) { MoneyInput(amount, label = limit, trailing = true) { amount = it } } }
        }
        Section(footer = if (period == RepeatCycle.DAILY) "Only spending on these days counts." else null) {
            Picker("Period", budgetPeriods, period, { it.label }) { period = it }
            if (period == RepeatCycle.DAILY) WeekdayRow(days) { days = it }
        }
        Section(footer = "At 80%, at the limit and when you go over.") {
            SwitchRow("Budget alerts", alerts) { alerts = it; BudgetAlerts.turn(context, it) }
        }
        if (budget != null) BigButton("Delete", fill = c.card, color = c.error) { deleting = true }
    }
}

/** The days of the week as seven buttons, 1 = Monday to 7 = Sunday. The last one can't be switched off. */
@Composable
fun WeekdayRow(days: List<Int>, onChange: (List<Int>) -> Unit) = Row(Modifier.fillMaxWidth().padding(12.dp), Arrangement.spacedBy(6.dp)) {
    for (day in java.time.DayOfWeek.entries) {
        val on = day.value in days
        val name = day.getDisplayName(java.time.format.TextStyle.FULL, java.util.Locale.ENGLISH)
        Box(Modifier.weight(1f).heightIn(min = 42.dp).choiceBackground(on, CircleShape, c.raised)
            .clickable(role = Role.Checkbox) { if (!on) onChange((days + day.value).sorted()) else if (days.size > 1) onChange(days - day.value) }
            .semantics { contentDescription = name; selected = on }, Alignment.Center) {
            Text(name.take(1), Modifier.clearAndSetSemantics {}, style = F.subhead.semi, color = if (on) c.onSelected else c.text)
        }
    }
}

@Composable
private fun GoalForm(goal: SavingsGoal?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val draft = rememberDraft("goal", goal?.id, goal)
    var name by draft.keep("name") { goal?.name.orEmpty() }
    var target by draft.keep("target") { goal?.targetSen?.let(Money::plain).orEmpty() }
    var saved by draft.keep("saved") { goal?.savedSen?.let(Money::plain).orEmpty() }
    val today = Ledger.today()
    val old = goal?.extra ?: GoalExtra()
    var hasDeadline by draft.keep("hasDeadline") { old.deadline != null }
    var deadline by draft.keep("deadline") { old.deadline ?: today.plusYears(1) }
    var savesItself by draft.keep("savesItself") { old.autoSen != null }
    var auto by draft.keep("auto") { old.autoSen?.let(Money::plain).orEmpty() }
    var cycle by draft.keep("cycle") { old.autoCycle ?: RepeatCycle.MONTHLY }
    var next by draft.keep("next") { old.autoNext ?: today }
    val asking = rememberAsking()
    FormPage(if (goal == null) "New goal" else "Edit goal", onSave = {
        val to = Money.parse(target)
        val have = optionalSen(saved)
        val each = Money.parse(auto)
        // An unchanged date keeps the chosen day, which a short month may not show.
        val day = if (next != old.autoNext || cycle != old.autoCycle) next.dayOfMonth else old.autoDay
        val extra = GoalExtra(deadline.takeIf { hasDeadline }).let { if (savesItself) it.copy(autoSen = each, autoCycle = cycle, autoNext = next, autoDay = day) else it }
        val unnamed = NameRules.problem(name, book.goals.filter { it.id != goal?.id }.map { it.name })
        when {
            unnamed != null -> asking.ask(Spot.NAME, unnamed)
            to == null -> asking.ask(Spot.TARGET, "Enter a valid target.")
            have == null -> asking.ask(Spot.SAVED, "Enter a valid saved amount.")
            savesItself && each == null -> asking.ask(Spot.STEP, "Enter a valid amount to add.")
            else -> ui.save { saveGoal(goal?.id, name, to, have, extra) }
        }
    }) {
        Section {
            Asked(asking, Spot.NAME, name) { InputRow(name, "Goal name") { name = it } }
            Asked(asking, Spot.TARGET, target) { LabelRow("Target") { MoneyInput(target, label = "Target") { target = it } } }
            Asked(asking, Spot.SAVED, saved) { LabelRow("Already saved") { MoneyInput(saved, label = "Already saved") { saved = it } } }
        }
        val to = Money.parse(target)
        val have = optionalSen(saved) ?: 0
        Section(footer = if (hasDeadline && to != null && have < to) deadlineNote(to, have, deadline, today) else null) {
            SwitchRow("Deadline", hasDeadline) { hasDeadline = it }
            if (hasDeadline) DateRow("Reach it by", deadline) { deadline = it }
        }
        Section(footer = if (savesItself) "Raises the saved amount until the target is reached. It moves no money and adds no transaction." else null) {
            SwitchRow("Save automatically", savesItself) { savesItself = it }
            if (savesItself) {
                Asked(asking, Spot.STEP, auto) { LabelRow("Amount to add") { MoneyInput(auto, label = "Amount to add") { auto = it } } }
                Picker("How often", RepeatCycle.entries, cycle, { it.label }) { cycle = it }
                DateRow("Next date", next, from = minOf(next, today)) { next = it }
            }
        }
    }
}

// MARK: Subscriptions

/** [bills]: electricity, water, rent and so on, listed apart from subscriptions. */
@Composable
private fun SubscriptionCard(bills: Boolean = false) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val mine = book.subscriptions.filter { (it.extra.isBill == true) == bills }
    Column(Modifier.card(18.dp).padding(16.dp), Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Fit("${Money.format(Subscription.monthlyTotal(mine))}/mo", F.headline, c.text, Modifier.weight(1f))
            AddPill(if (bills) "Add Bill" else "Add Subscription") { ui.push(form = true) { SubscriptionForm(newSubscription(book, inBills = bills, isBill = bills), false) } }
        }
        if (mine.isEmpty()) Note(if (bills) "Add electricity, water, rent, internet and other bills." else "Add a subscription to track its monthly cost.")
        Rows(inset = 52.dp) {
            for (s in mine) key(s.id) {
                Row(Modifier.clickable { ui.push(form = true) { SubscriptionForm(s, true) } }.heightIn(min = 58.dp).padding(vertical = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Logo(s.logo, empty = symbolIcon(book.category(s.categoryId)?.symbol(s.extra) ?: "arrow.triangle.2.circlepath"))
                    Column(Modifier.weight(1f)) {
                        Text(s.name, style = F.subhead.semi, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Note("${s.cycle.title} · ${if (s.hasEnded()) "Ended" else s.nextDate.dayText}")
                    }
                    Text(s.amountText, style = F.subhead.semi, color = c.text, maxLines = 1)
                }
            }
        }
    }
}

private fun newSubscription(book: Book, inBills: Boolean = false, date: LocalDate = Ledger.today(), isBill: Boolean = false) = Subscription(newId(), scheduled = date, showsInBills = inBills,
    payment = if (isBill) BillPayment.ON_CHECK else BillPayment.REMINDER, categoryId = usualCategory(book, isBill), extra = SubscriptionExtra(isBill = true.takeIf { isBill }))
private fun usualCategory(book: Book, isBill: Boolean) = book.categories.find { CategoryRules.categoryKey(it.name) == CategoryRules.categoryKey(if (isBill) "Bills" else CategoryRules.subscriptions) }?.id

@Composable
private fun SubscriptionForm(start: Subscription, editing: Boolean) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val draft = rememberDraft(if (start.extra.isBill == true) "bill" else "subscription", start.id.takeIf { editing }, start.takeIf { editing })
    var s by draft.keep("s") { start }
    var amount by draft.keep("amount") { if (editing) moneyText(start.amountSen) else "" }
    var date by draft.keep("date") { start.nextDate }
    var deleting by remember { mutableStateOf(false) }
    val chooser = rememberPictureChooser(CropUse.LOGO) { s = s.copy(logo = it) }
    val isBill = s.extra.isBill == true
    val varies = s.extra.varies == true
    val noun = if (isBill) "Bill" else "Subscription"
    val asking = rememberAsking()
    FormPage(if (editing) "Edit $noun" else "Add $noun", save = null) {
        if (!editing) Segments(listOf(false, true), isBill, { if (it) "Bill" else "Subscription" }) { bill ->
            // The category follows unless the user picked another one.
            val category = if (s.categoryId == usualCategory(book, isBill)) usualCategory(book, bill) else s.categoryId
            s = s.copy(categoryId = category, extra = (if (category == s.categoryId) s.extra else s.extra.with(null)).copy(isBill = true.takeIf { bill })).let { if (bill && !it.showsInBills) it.copy(showsInBills = true, payment = BillPayment.ON_CHECK) else it }
        }
        Section {
            Asked(asking, Spot.NAME, s.name) { NameRow(chooser, s.logo, { s = s.copy(logo = it) }, s.name, if (isBill) "e.g. Electricity, Water, Rent" else "e.g. Netflix, Spotify, Gym") { s = s.copy(name = it) } }
            Asked(asking, Spot.AMOUNT, amount) { MoneyRow(amount, hint = if (varies) "Usual amount (optional)" else "0.00") { amount = it } }
            SwitchRow("Amount changes every time", varies) { on ->
                s = s.copy(extra = s.extra.copy(varies = true.takeIf { on }), payment = if (on && s.payment == BillPayment.AUTOMATIC) BillPayment.ON_CHECK else s.payment)
            }
            CategoryPicker(CategoryPick.of(s.categoryId, s.extra)) { s = s.copy(categoryId = it.categoryId, extra = s.extra.with(it)) }
            if (s.showsInBills) {
                AccountPicker("Account", book.accounts, s.accountId, "None") { s = s.copy(accountId = it) }
                PaymentMethodPicker(s.method, "Paid with") { s = s.copy(method = it) }
            }
        }
        Section("Billing") {
            SegmentRow(BillingCycle.entries, s.cycle, { it.title }) { s = s.copy(cycle = it) }
            DateRow("Next billing date", date) { date = it }
            SwitchRow("Has an end date", s.extra.endsOn != null) { on -> s = s.copy(extra = s.extra.copy(endsOn = if (on) date.plusYears(1) else null)) }
            s.extra.endsOn?.let { last -> DateRow("Last day", last) { s = s.copy(extra = s.extra.copy(endsOn = it)) } }
        }
        Section("Payment") {
            if (!isBill) SwitchRow("Show in Bills", s.showsInBills) { s = s.copy(showsInBills = it) }
            if (s.showsInBills) {
                PaymentChoice(if (varies) BillPayment.entries - BillPayment.AUTOMATIC else BillPayment.entries, s.payment, s.accountId != null) { s = s.copy(payment = it) }
            }
        }
        val save = {
            val sen = if (varies && amount.isEmpty()) 0 else Money.parse(amount)
            val unnamed = NameRules.problem(s.name)
            if (unnamed != null) asking.ask(Spot.NAME, unnamed)
            else if (sen == null || sen == 0L && !varies) asking.ask(Spot.AMOUNT, Money.problem(amount))
            else ui.save { saveSubscription(s.copy(amountSen = sen), date, start.nextDate.takeIf { editing }) }
        }
        if (editing) {
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val labelWidth = rememberTextMeasurer().measure("Save changes", F.headline, maxLines = 1).size.width
                val buttonWidth = with(LocalDensity.current) { labelWidth.toDp() } + 32.dp
                val actions: @Composable (Modifier) -> Unit = { button ->
                    BigButton("Delete", button, fill = c.card, color = c.error) { deleting = true }
                    BigButton("Save changes", button, enabled = !ui.busy && !chooser.isLoading, fill = c.amberWash, color = c.apricot, onClick = save)
                }
                if (maxWidth < buttonWidth * 2 + 12.dp) {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { actions(Modifier) }
                } else {
                    Row(Modifier.height(IntrinsicSize.Max), Arrangement.spacedBy(12.dp)) {
                        actions(Modifier.weight(1f).fillMaxHeight())
                    }
                }
            }
        } else {
            BigButton("Add $noun", enabled = !ui.busy && !chooser.isLoading, onClick = save)
        }
    }
    if (deleting) Ask("Delete $noun?", "Previously recorded expenses stay in Transactions.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { remove(Kinds.subscriptions, start.id) } }
}

/** The logo beside the name, to tap. */
@Composable
fun NameRow(chooser: PictureChooser, logo: String?, onLogo: (String?) -> Unit, name: String, hint: String, onName: (String) -> Unit) =
    Row(Modifier.padding(start = 16.dp, end = 16.dp, top = 12.dp, bottom = 7.dp), Arrangement.spacedBy(9.dp), Alignment.CenterVertically) {
        LogoButton(chooser, logo, onLogo)
        Input(name, hint, Modifier.weight(1f), style = F.headline, onChange = onName)
    }

/** How a bill is paid, and one line about what that does. */
@Composable
fun PaymentChoice(options: List<BillPayment>, selected: BillPayment, hasAccount: Boolean, onSelect: (BillPayment) -> Unit) = Column(Modifier.padding(12.dp), Arrangement.spacedBy(10.dp)) {
    Segments(options, selected, { it.title }, inCard = true, onSelect = onSelect)
    Note(selected.note(hasAccount), Modifier.padding(horizontal = 4.dp))
}

// MARK: Bills

/** Everything owed on one page: what to pay this month, and the debt behind it. */
@Composable
fun BillsPage(showsDebt: Boolean = false) {
    var debt by rememberSaveable { mutableStateOf(showsDebt) }
    // Kept here, so a look at Debt doesn't lose the chosen month.
    val month = remember { mutableStateOf(YearMonth.from(Ledger.today())) }
    val at = chosenPlace(if (debt) 1 else 0)
    // The new half fades in over the old one, so what both show stays as it is.
    AnimatedContent(debt, transitionSpec = { fadeIn(tween(220)) togetherWith ExitTransition.KeepUntilTransitionsFinished }, label = "half") { half ->
        val switch = @Composable { Segments(listOf(false, true), debt, { if (it) "Debt" else "Bills" }, at = at) { debt = it } }
        if (half) DebtHalf(switch) else BillsHalf(month, switch)
    }
}

private data class BillsPart(val toPay: Boolean, val bills: List<BillItem>)

/** What is left to pay in a month, then what was paid. */
@Composable
private fun BillsHalf(chosen: MutableState<YearMonth>, switch: @Composable () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val current = YearMonth.from(today)
    var month by chosen
    val showsPaid = rememberSaveable { mutableStateOf<Boolean?>(null) }
    var paying by remember { mutableStateOf<BillOccurrence?>(null) }
    val bills = remember(book, month, today) { book.bills(month, today) }
    val none = bills.toPay.isEmpty() && bills.paid.isEmpty()
    val failed = "Couldn't update bill"
    val felt = feltWhenPaid()
    val rows = @Composable { items: List<BillItem>, modifier: Modifier ->
        MovingRows(items, { it.key }, modifier, inset = 96.dp) { item ->
            val warns = !item.isPaid && item.due < today
            when (item) {
                is BillItem.Bill -> {
                    val bill = item.bill
                    val s = bill.subscription
                    val payment = bill.transaction
                    val missing = !bill.isPaid && s.payment != BillPayment.REMINDER && bill.accountId == null
                    val automatic = s.payment == BillPayment.AUTOMATIC && !s.asksAmount && !missing
                    val edit = { ui.push(form = true) { SubscriptionForm(s, true) } }
                    TickRow(bill.isPaid, s.name, bill.isPaid || missing || !automatic || bill.date <= today, {
                        when {
                            payment != null -> ui.write(failed) { undoSubscriptionPayment(payment.id) }
                            bill.reminderDone -> ui.write(failed) { untickReminder(s.id, bill.date) }
                            missing -> edit()
                            s.asksAmount -> paying = bill
                            else -> ui.write(failed, felt) { tickBill(s.id, bill.date) }
                        }
                    }, { Logo(s.logo, 36.dp, symbolIcon(book.category(s.categoryId)?.symbol(s.extra) ?: "arrow.triangle.2.circlepath")) }, if (bill.isPaid) "Paid"
                        else listOfNotNull(bill.date.dueText(today), if (missing) "Choose account" else null).joinToString(" · "),
                        warns || missing, if (payment != null) Money.format(bill.amountSen) else s.amountText, edit)
                }
                is BillItem.Instalment -> {
                    val plan = item.plan
                    val line = item.line
                    val done = item.isPaid
                    val missing = !done && plan.paymentMode != BillPayment.REMINDER && plan.paidFromAccountId == null
                    val profile = book[Kinds.payLaterAccounts][plan.accountId]
                    val running = profile?.isRunningBalance == true
                    // A running balance's bill is shown under its line's name.
                    TickRow(done, if (running) book.account(plan.accountId)?.name ?: plan.title else plan.title, done || plan.paymentMode != BillPayment.AUTOMATIC || line.due <= today, {
                        ui.write(failed, { it: Unit -> if (!done) felt(it) }) { if (done) untickInstalment(plan.id, line.number) else tickInstalment(plan.id, line.number) }
                    }, { ProviderBadge(profile?.provider, plan.logo ?: profile?.logo, 36.dp) }, listOfNotNull(if (running) plan.item else "${line.number} of ${line.count}".takeIf { line.count > 1 },
                        "${Money.format(line.paidSen)} paid".takeIf { !done && line.paidSen > 0 }, if (done) "Paid" else line.due.dueText(today),
                        if (missing) "Choose account" else null).joinToString(" · "),
                        warns || missing, Money.format(if (done) line.amountSen else line.remainingSen)) { ui.push { if (running) ProviderPage(plan.accountId) else PlanPage(plan.id) } }
                }
            }
        }
    }

    Page("Bills & Debt", top = switch, actions = { IconButton({ ui.push(form = true) { SubscriptionForm(newSubscription(book, true, if (month == current) today else month.atDay(1)), false) } }) { Icon(painterResource(R.drawable.ic_add), "Add", tint = c.amber) } }) {
        item("overview") {
            Column(Modifier.movingCard(22.dp).fillMaxWidth().padding(start = 18.dp, end = 18.dp, top = 6.dp, bottom = 18.dp), Arrangement.spacedBy(14.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    IconButton({ month = month.minusMonths(1) }, Modifier.offset(x = (-12).dp)) { Icon(painterResource(R.drawable.ic_chevron_left), "Previous month", tint = c.muted) }
                    Text(month.show("MMMM yyyy"), Modifier.weight(1f).semantics { heading(); liveRegion = LiveRegionMode.Polite }, style = F.headline, color = c.text, textAlign = TextAlign.Center)
                    IconButton({ month = month.plusMonths(1) }, Modifier.offset(x = 12.dp)) { Icon(painterResource(R.drawable.ic_chevron_right), "Next month", tint = c.muted) }
                }
                Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
                    Text("Left to pay", style = F.subhead, color = c.muted)
                    RollingText(if (!none && bills.leftSen == 0L) "All paid" else Money.format(bills.leftSen), F.largeTitle, c.text, least = 0.6f)
                }
                if (!none) {
                    Track(if (bills.totalSen > 0) bills.paidSen.toFloat() / bills.totalSen else 1f, c.controlAccent)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        RollingText("${Money.format(bills.paidSen)} paid of ${Money.format(bills.totalSen)}", F.subhead, c.muted, Modifier.weight(1f))
                        MoreLink("Details") { ui.push { BillsMonthPage(month) } }
                    }
                }
            }
        }
        item("month") {
            val apart = with(LocalDensity.current) { 40.dp.roundToPx() } // the margins of both
            // The months lie side by side: a later one comes in from the right and pushes the old one out to the left.
            AnimatedContent(month, transitionSpec = {
                val way = if (targetState > initialState) 1 else -1
                val spring = springy<IntOffset>(0.45f, threshold = IntOffset.VisibilityThreshold)
                slideInHorizontally(spring) { way * (it + apart) } togetherWith slideOutHorizontally(spring) { -way * (it + apart) } using null
            }, contentAlignment = Alignment.TopCenter, label = "month") { one ->
                val shown = remember(book, one, today) { book.bills(one, today) }
                val parts = remember(shown) { listOfNotNull(BillsPart(true, shown.toPay).takeIf { shown.toPay.isNotEmpty() }, BillsPart(false, shown.paid).takeIf { shown.paid.isNotEmpty() }) }
                if (parts.isEmpty()) EmptyBelow("No bills this month", R.drawable.ic_event_available)
                else MovingRows(parts, { it.toPay }, inset = null) { part ->
                    if (part.toPay) Column(Modifier.padding(bottom = 10.dp), Arrangement.spacedBy(10.dp)) {
                        Heading("To pay")
                        rows(part.bills, Modifier.movingCard(22.dp).padding(start = 4.dp, end = 14.dp))
                    } else FoldCard("Paid", "${part.bills.size}", Modifier.padding(top = 10.dp), opensByItself = shown.toPay.isEmpty(), kept = showsPaid) { rows(part.bills, Modifier.offset(x = (-12).dp)) }
                }
            }
        }
    }
    paying?.let { PayDialog(it) { paying = null } }
}

/** A month's bills beside the money that came in, in total and for each account. */
@Composable
private fun BillsMonthPage(month: YearMonth) {
    val book = LocalBook.current
    val today = Ledger.today()
    val bills = remember(book, today) { book.bills(month, today) }
    val spare = bills.moneyInSen - bills.totalSen
    Page(month.show("MMM yyyy")) {
        item {
            Column(Modifier.card(22.dp).padding(18.dp), Arrangement.spacedBy(14.dp)) {
                FigureRow(if (spare < 0) "Short after bills" else "Left after bills", Money.format(kotlin.math.abs(spare)), color = if (spare < 0) c.warning else c.text, large = true)
                FigureRow("Money in", Money.format(bills.moneyInSen))
                FigureRow("Bills", Money.format(bills.totalSen))
            }
        }
        if (bills.coverage.isNotEmpty()) {
            item { Heading("By account") }
            item {
                Rows(Modifier.card(22.dp).padding(horizontal = 14.dp), inset = 50.dp) {
                    for (row in bills.coverage.sortedWith(compareBy({ it.accountId == null }, { book.account(it.accountId)?.name?.lowercase() }))) key(row.accountId) {
                        val account = book.account(row.accountId)
                        val short = row.totalSen - row.moneyInSen
                        CardRow(R.drawable.ic_help, account?.name ?: "No account set", account?.let { "${Money.format(row.moneyInSen)} came in" }, amount = Money.format(row.totalSen),
                            caption = if (account == null) null else if (short > 0) "${Money.format(short)} short" else "Covered", small = true, accountStyle = account?.style)
                    }
                }
            }
        }
    }
}

/** A bill was paid: the phone confirms it with a tap. */
@Composable
private fun feltWhenPaid(): (Unit) -> Unit {
    val haptic = androidx.compose.ui.platform.LocalHapticFeedback.current
    return { haptic.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.Confirm) }
}

/** What a bill whose amount changes was this time. */
@Composable
private fun PayDialog(bill: BillOccurrence, close: () -> Unit) {
    val ui = LocalUi.current
    val felt = feltWhenPaid()
    var amount by remember { mutableStateOf(moneyText(bill.amountSen)) }
    AlertDialog(close, {
        TextButton({
            val sen = Money.parse(amount)
            close()
            if (sen == null) ui.problem = "Couldn't update bill" to Money.problem(amount) else ui.write("Couldn't update bill", felt) { tickBill(bill.subscription.id, bill.date, sen) }
        }) { Text("Mark paid", style = F.subhead.semi, color = c.amber) }
    }, dismissButton = { TextButton(close) { Text("Cancel", color = c.muted) } }, title = { Text("Pay ${bill.subscription.name}", style = F.title3) }, containerColor = c.card, text = {
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Text("How much was it this time?", style = F.subhead, color = c.muted)
            MoneyInput(amount, Modifier.fillMaxWidth().card(12.dp, c.raised).padding(14.dp, 8.dp).heightIn(min = 36.dp)) { amount = it }
        }
    })
}

// MARK: Recurring

@Composable
fun RecurringPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    Page("Recurring", actions = { IconButton({ ui.push(form = true) { RecurringForm(null) } }, enabled = book.accounts.isNotEmpty()) { Icon(painterResource(R.drawable.ic_add), "Add recurring transaction", tint = if (book.accounts.isEmpty()) c.muted else c.amber) } }) {
        item { Heading("Subscriptions") }
        item { SubscriptionCard() }
        item { Heading("Bills") }
        item { SubscriptionCard(bills = true) }
        if (book.recurring.isNotEmpty()) item { Heading("Income, expenses and transfers") }
        items(book.recurring, { it.id }) { item ->
            val income = item.type == TransactionType.INCOME
            val transfer = item.type == TransactionType.TRANSFER
            val from = book.account(item.accountId)?.name
            val to = book.account(item.extra.destinationId)?.name
            val name = item.merchant ?: if (transfer) "${from ?: "Unknown account"} → ${to ?: "Unknown account"}" else item.type.label
            val state = when { !item.isRunning -> "Paused"; transfer && to == null -> "Choose an account"; else -> "Next: ${item.nextDue.short}" }
            SwipeDelete(name, { ui.write("Couldn't delete") { remove(Kinds.recurring, item.id) } }) {
                CardRow(if (income) R.drawable.ic_arrow_circle_down else if (transfer) R.drawable.ic_swap_horiz else R.drawable.ic_autorenew, name,
                    (if (item.isPlainMonthly) "" else "${(item.extra.cycle ?: RepeatCycle.MONTHLY).label} · ") + state, amount = Money.format(item.amountSen),
                    caption = if (transfer) "Transfer" else from, shrink = transfer) { ui.push(form = true) { RecurringForm(item) } }
            }
        }
    }
}

@Composable
private fun RecurringForm(start: RecurringItem?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val draft = rememberDraft("recurring", start?.id, start)
    var type by draft.keep("type") { start?.type ?: TransactionType.EXPENSE }
    var amount by draft.keep("amount") { moneyText(start?.amountSen) }
    var cycle by draft.keep("cycle") { start?.extra?.cycle ?: RepeatCycle.MONTHLY }
    /** 1 = Monday to 7 = Sunday. */
    var skipped by draft.keep("skipped") { start?.extra?.skipDays.orEmpty().toSet() }
    var account by draft.keep("account") { if (start == null) book.accounts.firstOrNull()?.id else start.accountId }
    var destination by draft.keep("destination") { start?.extra?.destinationId }
    var pick by draft.keep("pick") { CategoryPick.of(start?.categoryId, start?.extra) }
    var name by draft.keep("name") { start?.merchant.orEmpty() }
    var note by draft.keep("note") { start?.note.orEmpty() }
    var next by draft.keep("next") { start?.nextDue ?: today }
    var paused by draft.keep("paused") { start?.isRunning == false }
    val transfer = type == TransactionType.TRANSFER
    val asking = rememberAsking()
    FormPage(if (start == null) "New recurring" else "Edit recurring", onSave = {
        val sen = Money.parse(amount)
        val from = account
        when {
            sen == null -> asking.ask(Spot.AMOUNT, Money.problem(amount))
            from == null -> asking.ask(Spot.ACCOUNT, "Choose an account.")
            transfer && book.account(destination) == null -> asking.ask(Spot.DESTINATION, "Choose the account the money goes to.")
            else -> {
                val item = RecurringItem(start?.id ?: newId(), type, sen, from, pick.categoryId, name, note, next.dayOfMonth, next, true, 0, 0, RecurringExtra(cycle, skipped.toList(), destination.takeIf { book.account(it) != null }).with(pick))
                ui.save { saveRecurring(item, !paused); generateDueRecurring() }
            } }
    }) {
        Segments(listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER), type, { it.label }) { type = it }
        Section {
            Asked(asking, Spot.AMOUNT, amount) { MoneyRow(amount) { amount = it } }
            Picker("Repeat", RepeatCycle.entries, cycle, { it.label }) { cycle = it }
            if (cycle == RepeatCycle.DAILY) Row(Modifier.fillMaxWidth().padding(12.dp, 8.dp), Arrangement.spacedBy(6.dp)) {
                for ((i, label) in listOf("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun").withIndex()) {
                    val on = i + 1 !in skipped
                    // At least one day has to stay.
                    Box(Modifier.weight(1f).heightIn(min = 44.dp).choiceBackground(on, androidx.compose.foundation.shape.RoundedCornerShape(10.dp), c.raised)
                        .clickable(role = Role.Checkbox) { if (!on) skipped -= i + 1 else if (skipped.size < 6) skipped += i + 1 }.semantics { selected = on }, Alignment.Center) {
                        Fit(label, F.caption.semi, if (on) c.onSelected else c.muted)
                    }
                }
            }
            DateRow(if (start == null) "First date" else "Next date", next, from = today) { next = it }
            if (transfer) TransferAccounts(book.accounts, account, destination, asking = asking) { from, to -> account = from; destination = to }
            else Asked(asking, Spot.ACCOUNT, account) { AccountPicker(if (type == TransactionType.INCOME) "Received in" else "Paid from", book.accounts, account) { account = it } }
            if (!transfer) CategoryPicker(pick, income = type == TransactionType.INCOME) { pick = it }
        }
        Section("Details") { InputRow(name, "Name") { name = it }; InputRow(note, "Note (optional)") { note = it } }
        if (start != null) Section(footer = "Nothing is recorded while it is paused, or for that time afterwards.") { SwitchRow("Paused", paused) { paused = it } }
    }
}
