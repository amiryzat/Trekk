package com.amiryzat.trekk.ui

import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.domain.Account
import com.amiryzat.trekk.Book
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import java.time.LocalDate

// The Statistics tab: a card for each figure, with its page behind it. The twin of StatisticsView.swift.

private const val HIDDEN = "RM ••••"

/** The figures of a filter. */
fun reportOf(filter: TransactionFilter, book: Book, today: LocalDate): Report {
    val found = filter.removing(FilterPart.Dates).apply(book, today)
    return Report(filter.reportPeriod(found, today), found, book.accounts, book.categories, today)
}

private fun Report.balance(accounts: List<Account>, book: Book) = BalanceHistory(accounts, book.transactions, bars.map { it.day }, period.end)

private class Statistics(val filter: TransactionFilter, val report: Report, /** What the balance is made of. */ val accounts: List<Account>, val balance: BalanceHistory, val activity: SpendingActivity?)

/** What the tab and the pages behind it have in common: the figures, and the panel at the bottom. They share one filter. */
@Composable
private fun Filtered(chosen: MutableState<TransactionFilter>, showsActivity: Boolean = false, content: @Composable (Statistics) -> Unit) {
    val book = LocalBook.current
    val today = Ledger.today()
    val filter = remember(chosen.value, book) { chosen.value.known(book) }
    val nonDate = filter.removing(FilterPart.Dates)
    val found = remember(nonDate, book, today) { nonDate.apply(book, today) }
    val figures = remember(filter, found, showsActivity, book, today) {
        val report = Report(filter.reportPeriod(found, today), found, book.accounts, book.categories, today)
        val accounts = BalanceHistory.accounts(book.accounts, filter.accountIds)
        val activity = if (showsActivity) SpendingActivity(report, book.transactions, today) else null
        Statistics(filter, report, accounts, report.balance(accounts, book), activity)
    }
    FilterPanel(filter, figures.report.rows.size, onChange = { chosen.value = it }) { content(figures) }
}

private fun LazyListScope.chips(figures: Statistics, chosen: MutableState<TransactionFilter>) {
    if (figures.filter.removing(FilterPart.Dates).isOn) item("chips") {
        FilterChips(figures.filter, figures.filter.parts(LocalBook.current).filter { it.first != FilterPart.Dates && it.first != FilterPart.Sort }) { chosen.value = it }
    }
}

@Composable
fun StatisticsTab() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val chosen = rememberSaveable(stateSaver = filterSaver) { mutableStateOf(TransactionFilter(period = DatePeriod.THIS_MONTH)) }
    Filtered(chosen, showsActivity = true) { figures ->
        val report = figures.report
        val filter = figures.filter
        val span = filter.span(Ledger.today())
        val applied = filter.removing(FilterPart.Sort).copy(id = "", name = "", query = filter.search.ifEmpty { null },
            period = null, from = span?.start, to = span?.lastDay)
        val activityWave = remember(applied) { mutableFloatStateOf(0f) }
        TabList(gap = 10.dp, room = panelHeight) {
            item("title") { TabTitle("Statistics") { ShareReport(report) } }
            chips(figures, chosen)
            item("balance") {
                val hidden = ui.balancesHidden
                FigureCard("Balance", if (hidden) HIDDEN else figures.balance.sen?.let(Money::format) ?: "—", { card -> ui.push(from = card) { BalancePage(chosen) } }) {
                    if (!hidden && figures.balance.points.size > 1) SmallLine(figures.balance.points.map { it.amountSen })
                }
            }
            item("spending") {
                FigureCard("Spending", Money.format(report.totals.spendingSen), { card -> ui.push(from = card) { SpendingPage(chosen) } }, report, { it.spendingSen }, moreIsGood = false) {
                    Ring(remember(report) { Ledger.categorySpending(report.rows, book.categories).first }, Modifier.size(42.dp).align(Alignment.CenterEnd))
                }
            }
            item("income") {
                FigureCard("Income", Money.format(report.totals.incomeSen), { card -> ui.push(from = card) { IncomePage(chosen) } }, report, { it.incomeSen }, moreIsGood = true) { SmallBars(report.incomeBars.map { it.amountSen }) }
            }
            item("flow") {
                val left = report.cashInSen - report.cashOutSen
                FigureCard("Cash Flow", (if (left > 0) "+" else "") + Money.format(left), { card -> ui.push(from = card) { CashFlowPage(chosen) } }, color = if (left > 0) c.income else if (left < 0) c.warning else c.text) {
                    val top = maxOf(report.cashInSen, report.cashOutSen, 1)
                    Column(Modifier.align(Alignment.Center), Arrangement.spacedBy(6.dp)) {
                        Track(report.cashInSen.toFloat() / top, c.income)
                        Track(report.cashOutSen.toFloat() / top, c.chart[0])
                    }
                }
            }
            if (report.bars.size > 1 && report.bars.any { it.amountSen != 0L }) item("bars") { BarsCard(report) }
            figures.activity?.let { activity -> item("spending-activity") { SpendingActivityCard(activity, activityWave) { day ->
                ui.push { TransactionsPage(figures.filter.withDates(TransactionFilter(from = day, to = day))) }
            } } }
        }
    }
}

// MARK: Cards

/** [of]: the figure that is compared with the period before. */
@Composable
private fun FigureCard(label: String, amount: String, open: (Opener) -> Unit, report: Report? = null, of: (MonthTotals) -> Long = { 0 }, moreIsGood: Boolean = true,
    color: androidx.compose.ui.graphics.Color = c.text, chart: @Composable BoxScope.() -> Unit) {
    val opener = remember { Opener() }
    Row(Modifier.opener(opener).movingCard(20.dp).clip(RoundedCornerShape(20.dp)).fillMaxWidth().clickable { open(opener) }.heightIn(min = 80.dp).padding(16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        val before = report?.before?.let(of)
        val percent = Report.percent(report?.soFar?.let(of) ?: 0, before)
        Column(Modifier.weight(1f).glides(), Arrangement.spacedBy(5.dp)) {
            Text(label.uppercase(), style = F.caption2.spaced, color = c.muted)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                RollingText(amount, F.title3, color, Modifier.weight(1f, false), least = 0.6f)
                if (report != null && before != null && percent != null) {
                    val more = of(report.soFar) > before
                    Tag(percent, if (percent == "0%") c.muted else if (more == moreIsGood) c.income else c.warning)
                }
            }
            if (report != null && percent != null) RollingText("vs ${report.compared.second.title}", F.caption2, c.muted)
        }
        Box(Modifier.glides().size(64.dp, 42.dp).clearAndSetSemantics {}, content = chart)
    }
}

private fun List<Long>.byPlace(): Map<Any, Float> = withIndex().associate { (i, value) -> i to value.toFloat() }

@Composable
private fun SmallLine(values: List<Long>) {
    val ink = c.controlAccent
    val figures = gliding(remember(values) { values.byPlace() + mapOf("low" to values.min().toFloat(), "high" to maxOf(values.max(), values.min() + 1).toFloat()) })
    Canvas(Modifier.fillMaxSize().padding(vertical = 3.dp)) {
        val low = figures["low"]
        val high = figures["high"]
        val line = Path().apply {
            for (i in values.indices) {
                val x = size.width * i / (values.size - 1)
                val y = size.height * (high - figures[i]) / maxOf(high - low, 1f)
                if (i == 0) moveTo(x, y) else lineTo(x, y)
            }
        }
        drawPath(Path().apply { addPath(line); lineTo(size.width, size.height); lineTo(0f, size.height); close() }, Brush.verticalGradient(listOf(ink.copy(alpha = 0.28f), ink.copy(alpha = 0f))))
        drawPath(line, ink, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
    }
}

@Composable
private fun SmallBars(values: List<Long>) {
    val ink = c.income
    val none = c.muted.copy(alpha = 0.35f)
    val figures = gliding(remember(values) { values.byPlace() + ("top" to maxOf(values.max(), 1).toFloat()) })
    Canvas(Modifier.fillMaxSize()) {
        val top = figures["top"]
        val step = size.width / values.size
        val width = maxOf(1.dp.toPx(), step * 0.65f)
        for (i in values.indices) {
            val value = figures[i]
            val height = maxOf(2.dp.toPx(), size.height * maxOf(value, 0f) / top)
            drawRoundRect(if (value > 0) ink else none, Offset(step * (i + 0.5f) - width / 2, size.height - height), Size(width, height), CornerRadius(minOf(2.dp.toPx(), width / 2)))
        }
    }
}

// MARK: The pages behind the cards

@Composable
private fun DetailPage(title: String, chosen: MutableState<TransactionFilter>, content: LazyListScope.(Statistics) -> Unit) =
    Filtered(chosen) { figures -> Page(title, room = panelHeight) { chips(figures, chosen); content(figures) } }

/** The total of a page, with the period before. */
private fun LazyListScope.figure(label: String, report: Report, of: (MonthTotals) -> Long) = item("figure") {
    ReportCard { FigureRow(label, Money.format(of(report.totals)), report.before?.let { report.change(of(report.soFar), of(it)) }, large = true) }
}

private fun LazyListScope.nothing(title: String) = emptyBelow(title, R.drawable.ic_bar_chart)

@Composable
private fun SpendingPage(chosen: MutableState<TransactionFilter>) {
    // Picked in the ring, and shown in the bars too.
    val choice = remember { RingChoice() }
    DetailPage("Spending", chosen) { figures ->
        val report = figures.report
        figure("Spent", report) { it.spendingSen }
        if (report.categories.isEmpty()) return@DetailPage nothing("No spending in this period")
        if (report.bars.size > 1) item("bars") { BarsCard(report, choice = choice) }
        lines("By Category", report.categories, report, figures.filter, choice)
        lines("Accounts", report.accounts.filter { it.spendingSen != 0L }, report, figures.filter)
        if (report.shops.isNotEmpty()) item("whereYouSpend") {
            val ui = LocalUi.current
            val duplicates = remember(report.shops) { duplicateSpendingNames(report.shops) }
            ReportCard("Where you spend", gap = 4, trailing = { MoreLink("View all") { ui.push { SpendingRankingPage(chosen) } } }) {
                report.shops.take(3).forEach { line -> SpendingRankRow(line, report.totals.spendingSen, identity = spendingIdentity(line, duplicates)) { ui.push { ReportRowsPage(line, figures.filter) } } }
            }
        }
        if (report.biggest.isNotEmpty()) item("payments") { ReportCard("Biggest Payments", gap = 4) { MovingRows(report.biggest, { it.id }) { TransactionRow(it, true) } } }
    }
}

@Composable
private fun IncomePage(chosen: MutableState<TransactionFilter>) {
    // Picked in the ring, and shown in the bars too.
    val choice = remember { RingChoice() }
    DetailPage("Income", chosen) { figures ->
        val report = figures.report
        figure("Earned", report) { it.incomeSen }
        if (report.incomeCategories.isEmpty()) return@DetailPage nothing("No income in this period")
        if (report.bars.size > 1) item("bars") { BarsCard(report, income = true, choice = choice) }
        lines("By Category", report.incomeCategories, report, choice = choice)
        val rows = report.rows.filter { it.incomeSen != 0L }
        if (rows.isNotEmpty()) item("payments") { ReportCard("Payments", gap = 4) { MovingRows(rows, { it.id }) { TransactionRow(it, true) } } }
    }
}

@Composable
private fun CashFlowPage(chosen: MutableState<TransactionFilter>) = DetailPage("Cash Flow", chosen) { figures ->
    val report = figures.report
    item("figure") {
        ReportCard {
            val net = report.cashInSen - report.cashOutSen
            FigureRow("Net", Money.format(net), color = if (net < 0) c.warning else c.income, large = true)
            FigureRow("Money in", Money.format(report.cashInSen))
            FigureRow("Money out", Money.format(report.cashOutSen))
        }
    }
    if (report.cashInBars.all { it.amountSen == 0L } && report.cashOutBars.all { it.amountSen == 0L }) nothing("Nothing recorded in this period")
    else if (report.bars.size > 1) item("bars") { FlowCard(report) }
}

@Composable
private fun BalancePage(chosen: MutableState<TransactionFilter>) = DetailPage("Balance", chosen) { figures ->
    val report = figures.report
    val points = figures.balance.points
    item("figure") {
        val hidden = LocalUi.current.balancesHidden
        ReportCard {
            FigureRow("Balance", if (hidden) HIDDEN else figures.balance.sen?.let(Money::format) ?: "—", large = true)
            if (!hidden && points.size > 1) {
                val pattern = if (report.barsAreMonths) "MMM yyyy" else "d MMM"
                LineChart("Balance chart", points, points.first().day.show(pattern), points.last().day.show(pattern)) { it.day.show(pattern) }
            }
        }
    }
    if (figures.accounts.isNotEmpty()) item("accounts") {
        val ui = LocalUi.current
        val book = LocalBook.current
        ReportCard("Accounts", gap = 4) {
            MovingRows(figures.accounts, { it.id }) { account ->
                val sen = remember(figures, account) { report.balance(listOf(account), book).sen }
                CardRow(R.drawable.ic_account_balance, account.name, accountStyle = account.style, amount = if (ui.balancesHidden) HIDDEN else sen?.let(Money::format) ?: "—", small = true, rolls = true)
            }
        }
    }
}

private enum class SpendingOrder(val label: String) { SPENDING("Spending"), COUNT("Count"), NAME("Name") }

@Composable
private fun SpendingRankRow(line: ReportLine, total: Long, detailed: Boolean = false, identity: String? = null, open: () -> Unit) {
    val initials = line.name.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }.take(2).joinToString("") { it.take(1) }.uppercase().ifEmpty { "?" }
    val percent = if (total > 0) "${(line.spendingSen.toDouble() / total * 100).toLong()}%" else "—"
    val stacked = LocalDensity.current.fontScale >= 1.5f || Money.format(line.spendingSen).length > 14
    @Composable fun info() {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Box(Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(c.amberWash), Alignment.Center) {
                Text(initials, style = F.caption.semi, color = c.amber)
            }
            Column(Modifier.weight(1f), Arrangement.spacedBy(3.dp)) {
                Text(line.name, style = F.subhead.semi, color = c.text)
                if (identity != null) Text(identity, style = F.caption2, color = c.muted)
                Text(if (detailed) "$percent · ${plural(line.count, "entry", "entries")}" else percent, style = F.caption, color = c.muted)
            }
        }
    }
    @Composable fun amount() {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(Money.format(line.spendingSen), style = F.subhead.semi, color = c.text)
            Text("›", style = F.subhead, color = c.muted, modifier = Modifier.clearAndSetSemantics {})
        }
    }
    val modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).clickable(onClick = open).padding(vertical = 8.dp)
    if (stacked) Column(modifier, Arrangement.spacedBy(6.dp)) { info(); amount() }
    else Row(modifier, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Box(Modifier.weight(1f)) { info() }; amount() }
}

@Composable
private fun SpendingRankingPage(chosen: MutableState<TransactionFilter>) {
    var search by rememberSaveable { mutableStateOf("") }
    var order by rememberSaveable { mutableStateOf(SpendingOrder.SPENDING) }
    val ui = LocalUi.current
    Filtered(chosen) { figures ->
        val typed = SearchText(search)
        val duplicates = remember(figures.report.shops) { duplicateSpendingNames(figures.report.shops) }
        val matches = figures.report.shops.filter { search.isBlank() || typed.finds(it.name) }
        val sorted = when (order) {
            SpendingOrder.SPENDING -> matches.sortedWith(compareByDescending<ReportLine> { it.spendingSen }.thenBy { it.name })
            SpendingOrder.COUNT -> matches.sortedWith(compareByDescending<ReportLine> { it.count }.thenBy { it.name })
            SpendingOrder.NAME -> matches.sortedBy { it.name.lowercase() }
        }
        Page("Where you spend", room = panelHeight, gap = 0.dp, dragClosesKeyboard = true) {
            chips(figures, chosen)
            if (figures.filter.removing(FilterPart.Dates).isOn) item("chipSpace") { Spacer(Modifier.height(10.dp)) }
            item("search") { Box(Modifier.padding(bottom = 10.dp)) { SearchField(search) { search = it } } }
            item("sort") { Segments(SpendingOrder.entries, order, { it.label }, Modifier.padding(bottom = 10.dp)) { order = it } }
            if (sorted.isEmpty()) item("empty") { Text("No matching spending", Modifier.padding(16.dp), color = c.muted) }
            itemsIndexed(sorted, key = { _, line -> "shop:${(line.key as ReportKey.OfShop).key}" }) { index, line ->
                Box(Modifier.spendingGroupRow(index == 0, index == sorted.lastIndex).padding(horizontal = 18.dp)
                    .padding(top = if (index == 0) 8.dp else 0.dp, bottom = if (index == sorted.lastIndex) 8.dp else 0.dp)) {
                    SpendingRankRow(line, figures.report.totals.spendingSen, detailed = true, identity = spendingIdentity(line, duplicates)) { ui.push { ReportRowsPage(line, figures.filter) } }
                }
            }
        }
    }
}

/** One clipped slice of a single card; keeping each row lazy avoids composing the entire ranking. */
@Composable
private fun Modifier.spendingGroupRow(first: Boolean, last: Boolean): Modifier {
    val radius = 22.dp
    val shape = RoundedCornerShape(topStart = if (first) radius else 0.dp, topEnd = if (first) radius else 0.dp,
        bottomStart = if (last) radius else 0.dp, bottomEnd = if (last) radius else 0.dp)
    val fill = c.card
    val edge = c.hairline
    val divider = c.divider
    return clip(shape).background(fill).drawBehind {
        val r = radius.toPx()
        val above = if (first) 0f else r
        val below = if (last) 0f else r
        drawRoundRect(edge, Offset(0f, -above), Size(size.width, size.height + above + below), CornerRadius(r), style = Stroke(0.5.dp.toPx()))
        if (!first) drawLine(divider, Offset(68.dp.toPx(), 0f), Offset(size.width - 18.dp.toPx(), 0f), 0.5.dp.toPx())
    }
}

private fun duplicateSpendingNames(lines: List<ReportLine>): Set<String> =
    lines.groupingBy { it.name.lowercase() }.eachCount().filterValues { it > 1 }.keys

private fun spendingIdentity(line: ReportLine, duplicates: Set<String>): String? =
    (line.key as? ReportKey.OfShop)?.key?.takeIf { line.name.lowercase() in duplicates }
