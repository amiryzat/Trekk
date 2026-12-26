package com.amiryzat.trekk.ui

import androidx.compose.foundation.background
import androidx.compose.ui.platform.LocalDensity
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
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.Placeable
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.rememberScrollState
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
    // The overall one first.
    val budgets = remember(book, today) { book.budgets.sortedWith(compareBy({ it.categoryId != null }, { title(it).lowercase() })).map { Triple(it, title(it), BudgetPlan.status(it, today, book.confirmed)) } }
    TabList(gap = 10.dp) {
        item {
            TabTitle("Goals") {
                MenuButton(R.drawable.ic_add, "Add", listOf(MenuItem("Add Budget", R.drawable.ic_speed) { ui.push(form = true) { BudgetForm(null) } },
                    MenuItem("Add Savings Goal", R.drawable.ic_target) { ui.push(form = true) { GoalForm(null) } }))
            }
        }
        item { Heading("Subscriptions") }
        item { SubscriptionCard() }
        if (budgets.isEmpty() && book.goals.isEmpty()) emptyBelow("No budgets or goals", R.drawable.ic_target)
        if (budgets.isNotEmpty()) item("budgets") { BudgetsCard(budgets) }
        if (book.goals.isNotEmpty()) item { Heading("Savings Goals") }
        items(book.goals, { it.id }) { goal ->
            SwipeDelete(goal.name, { ui.write("Couldn't delete") { remove(Kinds.goals, goal.id) } }, "This goal will be removed. Your transactions stay.") {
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

private typealias BudgetRow = Triple<Budget, String, BudgetStatus>

/** One card as wide as the page with the budgets in it, the overall one first. They share its width: one fills it, two take half, three a third. The rest unfold below. */
@Composable
private fun BudgetsCard(budgets: List<BudgetRow>) {
    val ui = LocalUi.current
    var expanded by rememberSaveable { mutableStateOf(false) }
    if (budgets.size <= 3) expanded = false
    Column(Modifier.movingCard(22.dp).padding(16.dp), Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(if (budgets.all { it.third.period == RepeatCycle.MONTHLY }) "Monthly Budgets" else "Budgets", Modifier.weight(1f).semantics { heading() }, style = F.headline, color = c.text)
            AddPill("Add Budget") { ui.push(form = true) { BudgetForm(null) } }
        }
        BudgetGrid(if (expanded) budgets else budgets.take(3))
        if (budgets.size > 3) Row(Modifier.glides().fillMaxWidth().clip(RoundedCornerShape(12.dp)).clickable(role = Role.Button) { expanded = !expanded }.heightIn(min = 44.dp),
            Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
            val turn by animateFloatAsState(if (expanded) 180f else 0f, snappy(), label = "more")
            Text(if (expanded) "Show less" else "Show more", style = F.subhead.semi, color = c.apricot)
            Icon(painterResource(R.drawable.ic_keyboard_arrow_down), null, Modifier.size(20.dp).graphicsLayer { rotationZ = turn }, c.apricot)
        }
    }
}

/** Where a budget's card is, or is on its way to. */
private class BudgetSpot(var row: BudgetRow, shown: Boolean) {
    var target = Rect.Zero
    var at: Animatable<Rect, AnimationVector4D>? = null
    val alpha = Animatable(if (shown) 1f else 0f)
    var leaves = false
}

/** Rows of equally wide cards that fill the width; the last row can have fewer, and so wider ones. As in Moving.kt all are laid out in their new places at once, and what is drawn glides there. */
@Composable
private fun BudgetGrid(budgets: List<BudgetRow>) = BoxWithConstraints(Modifier.fillMaxWidth()) {
    val scale = LocalDensity.current.fontScale
    // Large text gets fewer beside each other.
    val columns = (maxWidth.value / scale).let { if (it >= 290) 3 else if (it >= 230) 2 else 1 }
    val scope = rememberCoroutineScope()
    val spots = remember { mutableListOf<BudgetSpot>() }
    var gone by remember { mutableIntStateOf(0) }
    remember(budgets, gone) {
        val first = spots.isEmpty()
        val old = spots.associateBy { it.row.first.id }
        val stay = budgets.map { row -> old[row.first.id]?.also { it.row = row; it.leaves = false } ?: BudgetSpot(row, first) }
        val rest = spots.filter { it !in stay }.onEach { it.leaves = true }
        spots.clear(); spots += rest + stay
    }
    LaunchedEffect(budgets) {
        for (spot in spots.toList()) if (spot.alpha.targetValue != if (spot.leaves) 0f else 1f) launch {
            spot.alpha.animateTo(if (spot.leaves) 0f else 1f, snappy())
            if (spot.leaves && spots.remove(spot)) gone++
        }
    }
    val fill = c.raised
    val gap = 8.dp
    Layout({
        val rows = budgets.chunked(columns)
        for (spot in spots) key(spot.row.first.id) {
            val beside = rows.find { row -> row.any { it.first.id == spot.row.first.id } } ?: listOf(spot.row)
            val wide = (maxWidth - gap * (beside.size - 1)) / beside.size / scale
            Box(Modifier.graphicsLayer { alpha = spot.alpha.value; compositingStrategy = CompositingStrategy.ModulateAlpha }.then(if (spot.leaves) Modifier.clearAndSetSemantics {} else Modifier).drawWithContent {
                val now = spot.at?.value?.size ?: size
                clipPath(Path().apply { addRoundRect(RoundRect(Rect(Offset.Zero, now), CornerRadius(16.dp.toPx()))) }) { drawRect(fill, size = now); this@drawWithContent.drawContent() }
            }) { BudgetCard(spot.row, wide, beside.map { it.third }) }
        }
    }, Modifier.fillMaxWidth()) { children, limits ->
        val space = gap.roundToPx()
        var y = 0
        val stay = spots.withIndex().filter { !it.value.leaves }
        val placed = arrayOfNulls<Placeable>(children.size)
        for (row in stay.chunked(columns)) {
            val each = (limits.maxWidth - space * (row.size - 1)) / row.size
            for ((i) in row) placed[i] = children[i].measure(Constraints.fixedWidth(each))
            val tall = row.maxOf { placed[it.index]!!.height }
            row.forEachIndexed { column, (_, spot) ->
                val target = Rect(Offset((column * (each + space)).toFloat(), y.toFloat()), Size(each.toFloat(), tall.toFloat()))
                val at = spot.at
                if (at == null) spot.at = Animatable(target, Rect.VectorConverter)
                else if (spot.target != target) scope.launch { at.animateTo(target, snappy(Rect.VisibilityThreshold)) }
                spot.target = target
            }
            y += tall + space
        }
        spots.forEachIndexed { i, spot -> if (spot.leaves) placed[i] = children[i].measure(Constraints.fixedWidth(spot.target.width.toInt())) }
        layout(limits.maxWidth, maxOf(0, y - space)) {
            spots.forEachIndexed { i, spot -> placed[i]!!.placeWithLayer(0, 0) { spot.at!!.value.let { translationX = it.left; translationY = it.top } } }
        }
    }
}

/** A budget: whose it is, what was spent, the limit, and what is left. [width]: at the normal text size. [beside]: all in its row, which are as tall as each other. */
@Composable
private fun BudgetCard(row: BudgetRow, width: Dp, beside: List<BudgetStatus>) {
    val (budget, name, status) = row
    val ui = LocalUi.current
    val category = LocalBook.current.category(budget.categoryId)
    val percent = maxOf(status.spentSen * 100 / status.limitSen, 0)
    var asking by remember { mutableStateOf(false) }
    // Another width has other sizes: the old look fades out while the new one fades in and the card is on its way.
    val kind = if (width >= 250.dp) 2 else if (width < 135.dp) 0 else 1
    val looks = remember { mutableListOf(kind to width) }
    if (looks.last().first != kind) { looks += kind to width; if (looks.size > 2) looks.removeAt(0) } else looks[looks.lastIndex] = kind to width
    val seen = remember(kind) { Animatable(if (looks.size == 1) 1f else 0f) }
    LaunchedEffect(kind) { seen.animateTo(1f, snappy()); if (looks.size > 1) looks.removeAt(0) }
    val fading by remember(seen) { derivedStateOf { seen.value < 1f } }
    HoldRow(MenuItem("Delete", R.drawable.ic_delete, color = c.error) { asking = true }, { ui.push(form = true) { BudgetForm(budget) } }) {
        Box(Modifier.clearAndSetSemantics {
            contentDescription = "$name, $percent%. Spent ${Money.format(status.spentSen)} of ${Money.format(status.limitSen)}. ${if (status.health == BudgetStatus.Health.NEAR) "Almost used up. " else ""}${status.note}"
        }) {
            for (look in if (fading) looks.toList() else listOf(looks.last())) key(look.first) { // the same views go on, only fading
                val isOld = look.first != kind
                val wide = look.second * LocalDensity.current.fontScale
                BudgetFigures(row, category, look.second, beside, Modifier.layout { child, limits ->
                    val placed = child.measure(if (isOld) Constraints.fixedWidth(wide.roundToPx()) else limits)
                    layout(if (isOld) 0 else placed.width, if (isOld) 0 else placed.height) { placed.place(0, 0) }
                }.graphicsLayer { alpha = if (isOld) 1 - seen.value else seen.value; compositingStrategy = CompositingStrategy.ModulateAlpha }) // inside, because text isn't drawn in a layer without a size
            }
        }
    }
    if (asking) Ask("Delete $name?", "This budget will be removed. Your transactions stay.", "Delete", close = { asking = false }) { ui.write("Couldn't delete") { remove(Kinds.budgets, budget.id) } }
}

/** What stands on a budget's card of this [width]. */
@Composable
private fun BudgetFigures(row: BudgetRow, category: Category?, width: Dp, beside: List<BudgetStatus>, modifier: Modifier) {
    val (_, name, status) = row
    val wide = width >= 250.dp
    val small = width < 135.dp
    val percent = maxOf(status.spentSen * 100 / status.limitSen, 0)
    val font = if (wide) F.footnote else if (small) F.caption2 else F.caption
    val (color, sign) = when (status.health) {
        BudgetStatus.Health.FINE -> c.income to null
        BudgetStatus.Health.NEAR -> c.caution to R.drawable.ic_warning
        BudgetStatus.Health.OVER -> c.error to R.drawable.ic_error_fill
    }
    val ring = @Composable { size: Dp -> BudgetRing(category?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_speed, category?.let { c.category(it.color) } ?: c.controlAccent, color, status.spentSen.toFloat() / status.limitSen, size) }
    val part = @Composable { Text("$percent%", style = font.semi, color = if (status.health == BudgetStatus.Health.FINE) c.muted else color, maxLines = 1) }
    val head = @Composable { modifier: Modifier ->
        Column(modifier, Arrangement.spacedBy(if (small) 4.dp else 2.dp)) {
            Column {
                (if (wide) F.headline else if (small) F.footnote.semi else F.subhead.semi).let { Fit(name, it, c.text, Modifier.tall(it)) }
                if (beside.any { it.period != RepeatCycle.MONTHLY }) Fit(if (status.period == RepeatCycle.MONTHLY) " " else status.`when`.replaceFirstChar(Char::uppercase), font, c.muted)
            }
            val amount = @Composable { Fit(Money.format(status.spentSen), (if (wide) F.title2 else if (small) F.callout else F.title3).bold, c.text, least = 0.65f) }
            if (small) Column { amount(); Text("spent", style = font, color = c.muted) }
            else Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) { Box(Modifier.weight(1f, fill = false).alignByBaseline()) { amount() }; Text("spent", Modifier.alignByBaseline(), style = font, color = c.muted) }
        }
    }
    // Never by colour alone. In a small card the words that say it is over stand on a line of their own.
    val left = @Composable {
        val words = @Composable { text: String -> Row(verticalAlignment = Alignment.CenterVertically) { if (sign != null) Icon(painterResource(sign), null, Modifier.padding(end = 3.dp).size(with(LocalDensity.current) { font.fontSize.toDp() + 1.dp }), color); Fit(text, font.semi, color, least = 0.65f) } }
        val amount = status.leftAmount
        if (!small) words(listOfNotNull(amount, status.leftWords).joinToString(" "))
        else {
            val over = status.health == BudgetStatus.Health.OVER
            if (over) Fit(amount.orEmpty(), font.semi, color, least = 0.65f)
            words(if (over) status.leftWords else listOfNotNull(amount, status.leftWords).joinToString(" "))
            if (!over && beside.any { it.health == BudgetStatus.Health.OVER }) Text(" ", style = font)
        }
    }
    val limit = @Composable { Fit("${Money.format(status.limitSen)} budget", font, c.muted, Modifier.tall(font), least = 0.65f) }
    Column(modifier.padding(if (wide) 16.dp else if (small) 10.dp else 12.dp)) {
        if (wide) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) { ring(64.dp); head(Modifier.weight(1f)); Box(Modifier.align(Alignment.Top)) { part() } }
            Row(Modifier.fillMaxWidth().padding(top = 14.dp), Arrangement.spacedBy(8.dp, Alignment.End), Alignment.CenterVertically) { Box(Modifier.weight(1f)) { limit() }; left() }
        } else {
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) { ring(if (small) 42.dp else 52.dp); part() }
            head(Modifier.padding(top = 10.dp))
            Column(Modifier.padding(top = 6.dp), Arrangement.spacedBy(if (small) 3.dp else 4.dp)) { limit(); left() }
        }
        if (!small && beside.any { it.pace != null }) Fit(status.pace ?: " ", if (wide) F.caption else F.caption2, c.muted, Modifier.padding(top = 4.dp))
    }
}

/** As tall as its font, also when the text has to shrink, so that the lines of neighbours stay level. */
@Composable
private fun Modifier.tall(style: TextStyle) = heightIn(min = with(LocalDensity.current) { style.lineHeight.toDp() }).wrapContentHeight()

/** A category's icon with what is used up around it, in the colour of how the budget is doing. */
@Composable
private fun BudgetRing(icon: Int, color: Color, ink: Color, progress: Float, size: Dp) {
    val shown by animateFloatAsState(progress.coerceIn(0f, 1f), tween(400), label = "budget")
    Box(Modifier.size(size).drawBehind {
        val line = Stroke(this.size.width / 14, cap = StrokeCap.Round)
        drawCircle(color, this.size.width / 2 - line.width * 1.75f)
        drawCircle(ink.copy(alpha = 0.22f), this.size.width / 2 - line.width / 2, style = line)
        if (shown > 0) drawArc(ink, -90f, 360 * shown, false, Offset(line.width / 2, line.width / 2), Size(this.size.width - line.width, this.size.height - line.width), style = line)
    }, Alignment.Center) { Icon(painterResource(icon), null, Modifier.size(size * 0.39f), c.onAction) }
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

@Composable
private fun BudgetForm(budget: Budget?) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val draft = rememberDraft("budget", budget?.id, budget)
    var category by draft.keep("category") { budget?.categoryId }
    var amount by draft.keep("amount") { budget?.limitSen?.let(Money::plain).orEmpty() }
    var period by draft.keep("period") { budget?.extra?.period ?: RepeatCycle.MONTHLY }
    var days by draft.keep("days") { budget?.extra?.days ?: (1..7).toList() }
    val context = androidx.compose.ui.platform.LocalContext.current
    var alerts by remember { mutableStateOf(BudgetAlerts.isOn(context)) }
    var asking by remember { mutableStateOf(false) }
    if (asking && budget != null) Ask("Delete this budget?", "Your transactions stay.", "Delete", close = { asking = false }) { ui.save { remove(Kinds.budgets, budget.id) } }
    FormPage(if (budget == null) "New budget" else "Edit budget", onSave = {
        val sen = Money.parse(amount)
        if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount)
        else ui.save { setBudget(category, sen, budgetExtra(period, days)); if (budget != null && budget.categoryId != category) remove(Kinds.budgets, budget.id) }
    }) {
        Section {
            CategoryPicker(category, "Applies to", "All spending") { id, _ -> category = id }
            val limit = if (period == RepeatCycle.FORTNIGHTLY) "2-week limit" else "${period.label} limit"
            LabelRow(limit) { MoneyInput(amount, label = limit) { amount = it } }
        }
        Section(footer = if (period == RepeatCycle.DAILY) "Only spending on these days counts." else null) {
            Picker("Period", budgetPeriods, period, { it.label }) { period = it }
            if (period == RepeatCycle.DAILY) WeekdayRow(days) { days = it }
        }
        Section(footer = "At 80%, 95% and 100%, for all your budgets on this phone.") {
            SwitchRow("Budget alerts", alerts) { alerts = it; BudgetAlerts.turn(context, it) }
        }
        if (budget != null) TextButton({ asking = true }, Modifier.fillMaxWidth()) { Text("Delete Budget", style = F.headline, color = c.error) }
    }
}

/** The days of the week as seven buttons, 1 = Monday to 7 = Sunday. The last one can't be switched off. */
@Composable
fun WeekdayRow(days: List<Int>, onChange: (List<Int>) -> Unit) = Row(Modifier.fillMaxWidth().padding(12.dp), Arrangement.spacedBy(6.dp)) {
    for (day in java.time.DayOfWeek.entries) {
        val on = day.value in days
        val name = day.getDisplayName(java.time.format.TextStyle.FULL, java.util.Locale.ENGLISH)
        Box(Modifier.weight(1f).heightIn(min = 42.dp).clip(CircleShape).background(if (on) c.actionFill else c.raised)
            .clickable(role = Role.Checkbox) { if (!on) onChange((days + day.value).sorted()) else if (days.size > 1) onChange(days - day.value) }
            .semantics { contentDescription = name; selected = on }, Alignment.Center) {
            Text(name.take(1), Modifier.clearAndSetSemantics {}, style = F.subhead.semi, color = if (on) c.onAction else c.text)
        }
    }
}

@Composable
private fun GoalForm(goal: SavingsGoal?) {
    val ui = LocalUi.current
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
    FormPage(if (goal == null) "New goal" else "Edit goal", onSave = {
        val to = Money.parse(target)
        val have = optionalSen(saved)
        val each = Money.parse(auto)
        // An unchanged date keeps the chosen day, which a short month may not show.
        val day = if (next != old.autoNext || cycle != old.autoCycle) next.dayOfMonth else old.autoDay
        val extra = GoalExtra(deadline.takeIf { hasDeadline }).let { if (savesItself) it.copy(autoSen = each, autoCycle = cycle, autoNext = next, autoDay = day) else it }
        when {
            to == null -> ui.problem = "Couldn't save" to "Enter a valid target."
            have == null -> ui.problem = "Couldn't save" to "Enter a valid saved amount."
            savesItself && each == null -> ui.problem = "Couldn't save" to "Enter a valid amount to add."
            else -> ui.save { saveGoal(goal?.id, name, to, have, extra) }
        }
    }) {
        Section {
            InputRow(name, "Goal name") { name = it }
            LabelRow("Target") { MoneyInput(target, label = "Target") { target = it } }
            LabelRow("Already saved") { MoneyInput(saved, label = "Already saved") { saved = it } }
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
                LabelRow("Amount to add") { MoneyInput(auto, label = "Amount to add") { auto = it } }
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
                    Logo(s.logo)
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
    val pick = rememberLogoPicker { s = s.copy(logo = it) }
    val isBill = s.extra.isBill == true
    val varies = s.extra.varies == true
    val noun = if (isBill) "Bill" else "Subscription"
    FormPage(if (editing) "Edit $noun" else "Add $noun", save = null) {
        if (!editing) Section {
            SegmentRow(listOf(false, true), isBill, { if (it) "Bill" else "Subscription" }) { bill ->
                // The category follows unless the user picked another one.
                val category = if (s.categoryId == usualCategory(book, isBill)) usualCategory(book, bill) else s.categoryId
                s = s.copy(categoryId = category, extra = s.extra.copy(isBill = true.takeIf { bill })).let { if (bill && !it.showsInBills) it.copy(showsInBills = true, payment = BillPayment.ON_CHECK) else it }
            }
        }
        Section(if (isBill) "Bill name" else "Service name") { InputRow(s.name, if (isBill) "e.g. Electricity, Water, Rent" else "e.g. Netflix, Spotify, Gym") { s = s.copy(name = it) } }
        Section(if (varies) "Usual amount (optional)" else "Amount") {
            SwitchRow("Amount changes every time", varies, "Trekk asks for it when you tick the bill.") { on ->
                s = s.copy(extra = s.extra.copy(varies = true.takeIf { on }), payment = if (on && s.payment == BillPayment.AUTOMATIC) BillPayment.ON_CHECK else s.payment)
            }
            Row(Modifier.padding(end = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.weight(1f)) { MoneyRow(amount) { amount = it } }
                Text("MYR", Modifier.clip(CircleShape).background(c.raised).padding(10.dp, 6.dp), style = F.caption.semi, color = c.text)
            }
        }
        Section("Cover logo (optional)") { LogoRows(s.logo, "logo", pick) { s = s.copy(logo = null) } }
        Section("Billing cycle") {
            SegmentRow(BillingCycle.entries, s.cycle, { it.title }) { s = s.copy(cycle = it) }
            DateRow("Next billing date", date) { date = it }
            SwitchRow("Has an end date", s.extra.endsOn != null) { on -> s = s.copy(extra = s.extra.copy(endsOn = if (on) date.plusYears(1) else null)) }
            s.extra.endsOn?.let { last -> DateRow("Last day", last) { s = s.copy(extra = s.extra.copy(endsOn = it)) } }
        }
        Section {
            if (!isBill) SwitchRow("Show in Bills", s.showsInBills, "Track it in the Bills checklist on Home.") { s = s.copy(showsInBills = it) }
            if (s.showsInBills) {
                Column(Modifier.padding(12.dp), Arrangement.spacedBy(10.dp)) {
                    Segments(if (varies) BillPayment.entries - BillPayment.AUTOMATIC else BillPayment.entries, s.payment, { it.title }, inCard = true) { s = s.copy(payment = it) }
                    Note(when (s.payment) {
                        BillPayment.AUTOMATIC -> "Records an expense on its billing date when Trekk is active."
                        BillPayment.ON_CHECK -> "Tick it in Bills when you pay to record the expense."
                        BillPayment.REMINDER -> "Tick it in Bills to track payment without recording an expense."
                    }, Modifier.padding(horizontal = 4.dp))
                }
                Column(Modifier.padding(vertical = 10.dp)) {
                    Note("Account", Modifier.padding(horizontal = 16.dp))
                    Chips(book.accounts.map { it.id } + null, s.accountId, { book.account(it)?.name ?: "Unassigned" }, Modifier.padding(horizontal = 12.dp, vertical = 8.dp)) { s = s.copy(accountId = it) }
                    if (s.accountId == null && s.payment != BillPayment.REMINDER) Note("Choose an account before this bill can record an expense.", Modifier.padding(horizontal = 16.dp))
                }
                Picker("Paid with", listOf(null) + PaymentMethod.entries, s.method, { it?.label ?: "None" }) { s = s.copy(method = it) }
            }
        }
        Section { CategoryPicker(s.categoryId) { id, _ -> s = s.copy(categoryId = id) } }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            BigButton(if (editing) "Save changes" else "Add $noun", enabled = !ui.busy) {
                val sen = if (varies && amount.isEmpty()) 0 else Money.parse(amount)
                if (sen == null) ui.problem = "Couldn't save" to Money.problem(amount) else ui.save { saveSubscription(s.copy(amountSen = sen), date, start.nextDate.takeIf { editing }) }
            }
            if (editing) BigButton("Delete $noun", fill = c.card, color = c.error) { deleting = true }
        }
    }
    if (deleting) Ask("Delete $noun?", "Previously recorded expenses stay in Transactions.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { remove(Kinds.subscriptions, start.id) } }
}

@Composable
fun LogoRows(logo: String?, noun: String, pick: () -> Unit, clear: () -> Unit) {
    FormRow(Modifier.clickable(role = Role.Button, onClick = pick)) {
        if (logo == null) IconBadge(R.drawable.ic_image, size = 48.dp) else Logo(logo, 48.dp)
        Text(if (logo == null) "Choose $noun" else "Change $noun", style = F.body, color = c.text)
    }
    if (logo != null) ActionRow("Remove $noun", c.error, onClick = clear)
}

// MARK: Bills

private fun ordinal(day: Int) = "$day" + if (day in 11..13) "th" else when (day % 10) { 1 -> "st"; 2 -> "nd"; 3 -> "rd"; else -> "th" }

/** Everything owed on one page: what to pay this month, and the debt behind it. */
@Composable
fun BillsPage() {
    var debt by rememberSaveable { mutableStateOf(false) }
    // Kept here, so a look at Debt doesn't lose the chosen month.
    val month = remember { mutableStateOf(YearMonth.from(Ledger.today())) }
    val switch = @Composable { Segments(listOf(false, true), debt, { if (it) "Debt" else "Bills" }) { debt = it } }
    if (debt) DebtHalf(switch) else BillsHalf(month, switch)
}

/** The monthly checklist. */
@Composable
private fun BillsHalf(chosen: MutableState<YearMonth>, switch: @Composable () -> Unit) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val current = YearMonth.from(today)
    var month by chosen
    var paying by remember { mutableStateOf<BillOccurrence?>(null) }
    val bills = remember(book, month) { BillsMonth(month, book.subscriptions, book.transactions) }
    val plans = remember(book, month) {
        val tracked = book.purchases.filter { it.tracksInBills }.associateBy { it.id }
        book.ledger.lines.filter { it.purchaseId in tracked && YearMonth.from(it.due) == month }.map { tracked.getValue(it.purchaseId) to it }.sortedWith(compareBy({ it.second.due }, { it.first.item }))
    }
    val total = bills.totalSen + plans.sumOf { it.second.amountSen }
    val paid = bills.paidSen + plans.sumOf { (_, line) -> if (line.remainingSen == 0L) line.amountSen else line.paidSen }
    val failed = "Couldn't update bill"
    val felt = feltWhenPaid()

    Page("Bills & Debt", actions = { IconButton({ ui.push(form = true) { SubscriptionForm(newSubscription(book, true, if (month == current) today else month.atDay(1)), false) } }) { Icon(painterResource(R.drawable.ic_add), "Add", tint = c.amber) } }) {
        item { switch() }
        item {
            Row(Modifier.card(), verticalAlignment = Alignment.CenterVertically) {
                IconButton({ month = month.minusMonths(1) }) { Icon(painterResource(R.drawable.ic_chevron_left), "Previous month", tint = c.apricot) }
                Text(month.show("MMMM yyyy"), Modifier.weight(1f).semantics { heading(); liveRegion = LiveRegionMode.Polite }, style = F.headline, color = c.apricot, textAlign = TextAlign.Center)
                IconButton({ month = month.plusMonths(1) }) { Icon(painterResource(R.drawable.ic_chevron_right), "Next month", tint = c.apricot) }
            }
        }
        item {
            val spare = bills.moneyInSen - total
            Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(14.dp)) {
                Column { Text(if (month == current) "Remaining this month" else "Remaining", style = F.subhead, color = c.muted); RollingText(Money.format(total - paid), F.largeTitle, c.text, least = 0.7f) }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    for ((name, sen, color) in listOf(Triple("Paid", paid, c.income), Triple("Total", total, c.text), Triple("Money in", bills.moneyInSen, c.income))) Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                        Text(name, style = F.subhead.semi, color = c.muted)
                        RollingText(Money.format(sen), F.subhead.semi, color, least = 0.7f)
                    }
                }
                Track(if (total > 0) paid.toFloat() / total else 0f, c.controlAccent, Modifier.semantics { contentDescription = "Bills paid" })
                RollingText(when { total == 0L -> "No bills scheduled."; spare < 0 -> "Bills are ${Money.format(-spare)} more than what came in this month."; spare > 0 -> "Bills are covered with ${Money.format(spare)} to spare."; else -> "Money in covers this month's bills exactly." },
                    F.caption, if (spare < 0 && total != 0L) c.warning else c.muted)
            }
        }
        if (bills.coverage.isNotEmpty()) {
            item { Heading("Bills by account") }
            item {
                Rows(Modifier.card(22.dp).padding(horizontal = 14.dp), inset = 50.dp) {
                    for (row in bills.coverage.sortedWith(compareBy({ it.accountId == null }, { book.account(it.accountId)?.name?.lowercase() }))) {
                        val name = book.account(row.accountId)?.name
                        val short = row.totalSen - row.moneyInSen
                        Row(Modifier.padding(vertical = 10.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                            IconBadge(if (name == null) R.drawable.ic_help else R.drawable.ic_credit_card)
                            Column(Modifier.weight(1f)) {
                                Text(name ?: "No account set", style = F.subhead.semi, color = c.text)
                                RollingText("${Money.format(row.totalSen)} in bills" + if (name == null) "" else " · ${Money.format(row.moneyInSen)} came in", F.caption, c.muted)
                            }
                            if (name != null) RollingText(if (short > 0) "${Money.format(short)} short" else "Covered", F.caption.semi, if (short > 0) c.warning else c.income)
                        }
                    }
                }
            }
            item { Note("Money in includes incoming transfers for each account.") }
        }
        if (bills.bills.isEmpty() && plans.isEmpty()) emptyBelow("No bills this month", R.drawable.ic_event_available)
        if (bills.bills.isNotEmpty()) item {
            Rows(Modifier.card(22.dp).padding(start = 4.dp, end = 14.dp), inset = 56.dp) {
                for (bill in bills.bills) key(bill.key) {
                    val s = bill.subscription
                    val payment = bill.transaction
                    val late = !bill.isPaid && bill.date < today
                    val needsAccount = !bill.isPaid && s.payment != BillPayment.REMINDER && bill.accountId == null
                    val edit = { ui.push(form = true) { SubscriptionForm(s, true) } }
                    TickRow(bill.isPaid, s.name, bill.isPaid || s.payment != BillPayment.AUTOMATIC || s.asksAmount || bill.date <= today, {
                        when {
                            payment != null -> ui.write(failed) { deleteTransaction(payment.id) }
                            bill.reminderDone -> ui.write(failed) { untickReminder(s.id, bill.date) }
                            needsAccount -> edit()
                            s.asksAmount -> paying = bill
                            else -> ui.write(failed, felt) { tickBill(s.id, bill.date) }
                        }
                    }, { Logo(s.logo, 36.dp) }, when {
                        payment?.subscription?.automatic == true -> "Paid automatically"
                        bill.isPaid -> "Paid"
                        else -> (if (late) "Overdue since " else "Due ") + ordinal(bill.date.dayOfMonth) + if (needsAccount) " · Choose account" else ""
                    }, late || needsAccount, if (payment != null) Money.format(bill.amountSen) else s.amountText, edit)
                }
            }
        }
        if (plans.isNotEmpty()) {
            item { Heading("PayLater & loans") }
            item {
                Rows(Modifier.card(22.dp).padding(start = 4.dp, end = 14.dp), inset = 56.dp) {
                    for ((plan, line) in plans) key(line.key) {
                        val done = line.remainingSen == 0L
                        val late = !done && line.due < today
                        val needsAccount = !done && plan.paymentMode != BillPayment.REMINDER && plan.paidFromAccountId == null
                        val profile = book[Kinds.payLaterAccounts][plan.accountId]
                        val running = profile?.isRunningBalance == true
                        val day = ordinal(line.due.dayOfMonth)
                        TickRow(done, if (running) book.account(plan.accountId)?.name ?: plan.item else plan.item, done || plan.paymentMode != BillPayment.AUTOMATIC || line.due <= today, {
                            ui.write(failed, { it: Unit -> if (!done) felt(it) }) { if (done) untickInstalment(plan.id, line.number) else tickInstalment(plan.id, line.number) }
                        }, { ProviderBadge(profile?.provider, plan.logo ?: profile?.logo, 36.dp) }, (if (running) plan.item else "${line.number} of ${line.count}") + " · " + when {
                            done -> if (line.paidOutside) "Paid" else "Paid · ${Money.format(line.amountSen)}"
                            late -> "Overdue since $day"
                            line.paidSen > 0 -> "${Money.format(line.paidSen)} paid · due $day"
                            else -> "Due $day"
                        } + if (needsAccount) " · Choose account" else "", late || needsAccount, if (done) line.amountSen else line.remainingSen) { ui.push { PlanPage(plan.id) } }
                    }
                }
            }
        }
    }
    paying?.let { PayDialog(it) { paying = null } }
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
        item { Heading("Income, expenses and transfers") }
        if (book.recurring.isEmpty()) emptyBelow("No recurring transactions", R.drawable.ic_calendar_clock)
        items(book.recurring, { it.id }) { item ->
            val income = item.type == TransactionType.INCOME
            val transfer = item.type == TransactionType.TRANSFER
            val from = book.account(item.accountId)?.name
            val to = book.account(item.extra.destinationId)?.name
            val name = item.merchant ?: if (transfer) "${from ?: "Unknown account"} → ${to ?: "Unknown account"}" else item.type.label
            val state = when { !item.isRunning -> "Paused"; transfer && to == null -> "Choose an account"; else -> "Next: ${item.nextDue.short}" }
            SwipeDelete(name, { ui.write("Couldn't delete") { remove(Kinds.recurring, item.id) } }, "Trekk stops adding it. Transactions already recorded stay.") {
                CardRow(if (income) R.drawable.ic_arrow_circle_down else if (transfer) R.drawable.ic_swap_horiz else R.drawable.ic_autorenew, name,
                    (if (item.isPlainMonthly) "" else "${(item.extra.cycle ?: RepeatCycle.MONTHLY).label} · ") + state, highlighted = income, amount = Money.format(item.amountSen),
                    caption = if (transfer) "Transfer" else from, shrink = transfer) { ui.push(form = true) { RecurringForm(item) } }
            }
        }
        if (book.recurring.isNotEmpty()) item { Note("Swipe left to delete.", Modifier.padding(start = 4.dp)) }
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
    var category by draft.keep("category") { start?.categoryId }
    var name by draft.keep("name") { start?.merchant.orEmpty() }
    var note by draft.keep("note") { start?.note.orEmpty() }
    var next by draft.keep("next") { start?.nextDue ?: today }
    var paused by draft.keep("paused") { start?.isRunning == false }
    val transfer = type == TransactionType.TRANSFER
    FormPage(if (start == null) "New recurring" else "Edit recurring", onSave = {
        val sen = Money.parse(amount)
        val from = account
        when { from == null -> ui.problem = "Couldn't save" to "Choose an account."; sen == null -> ui.problem = "Couldn't save" to Money.problem(amount)
            else -> {
                val item = RecurringItem(start?.id ?: newId(), type, sen, from, category, name, note, next.dayOfMonth, next, true, 0, 0, RecurringExtra(cycle, skipped.toList(), destination.takeIf { book.account(it) != null }))
                ui.save { saveRecurring(item, !paused); generateDueRecurring() }
            } }
    }) {
        Section {
            SegmentRow(listOf(TransactionType.EXPENSE, TransactionType.INCOME, TransactionType.TRANSFER), type, { it.label }) { type = it }
            MoneyRow(amount) { amount = it }
            Picker("Repeat", RepeatCycle.entries, cycle, { it.label }) { cycle = it }
            if (cycle == RepeatCycle.DAILY) Row(Modifier.fillMaxWidth().padding(12.dp, 8.dp), Arrangement.spacedBy(6.dp)) {
                for ((i, label) in listOf("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun").withIndex()) {
                    val on = i + 1 !in skipped
                    // At least one day has to stay.
                    Box(Modifier.weight(1f).heightIn(min = 44.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(10.dp)).background(if (on) c.actionFill else c.raised)
                        .clickable(role = Role.Checkbox) { if (!on) skipped -= i + 1 else if (skipped.size < 6) skipped += i + 1 }.semantics { selected = on }, Alignment.Center) {
                        Fit(label, F.caption.semi, if (on) c.onAction else c.muted)
                    }
                }
            }
            DateRow(if (start == null) "First date" else "Next date", next, from = today) { next = it }
            RecordPicker(if (transfer) "From" else "Account", book.accounts, account, { it.name }, null) { account = it }
            if (transfer) RecordPicker("To", book.accounts, destination, { it.name }, null) { destination = it }
            else CategoryPicker(category, income = type == TransactionType.INCOME) { id, _ -> category = id }
        }
        Section("Details") { InputRow(name, "Name") { name = it }; InputRow(note, "Note (optional)") { note = it } }
        if (start != null) Section(footer = "Nothing is recorded while it is paused, or for that time afterwards.") { SwitchRow("Paused", paused) { paused = it } }
    }
}
