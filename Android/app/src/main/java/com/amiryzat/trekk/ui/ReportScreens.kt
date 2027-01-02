package com.amiryzat.trekk.ui

import androidx.compose.ui.Alignment
import kotlin.math.roundToInt
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.layout.layout
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.TextPaint
import android.text.TextUtils
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.runtime.saveable.rememberSaveable
import kotlinx.coroutines.flow.first
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.time.LocalDate

// What Statistics is made of, Monthly Report and Net Worth: the twins of ReportsView, MonthlyReportView and NetWorthView.

// MARK: Shared by these pages

/** Title between two arrows. A missing action is a dimmed arrow. */
@Composable
fun PeriodStepper(title: String, back: (() -> Unit)?, forward: (() -> Unit)?) = Row(Modifier.card(), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
    IconButton({ back?.invoke() }, enabled = back != null) { Icon(painterResource(R.drawable.ic_chevron_left), "Earlier", tint = if (back != null) c.apricot else c.muted.copy(alpha = 0.4f)) }
    Fit(title, F.headline.copy(textAlign = TextAlign.Center), c.apricot, Modifier.weight(1f).semantics { heading(); liveRegion = LiveRegionMode.Polite })
    IconButton({ forward?.invoke() }, enabled = forward != null) { Icon(painterResource(R.drawable.ic_chevron_right), "Later", tint = if (forward != null) c.apricot else c.muted.copy(alpha = 0.4f)) }
}

@Composable
fun ReportCard(title: String? = null, note: String? = null, gap: Int = 14, trailing: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.movingCard(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(gap.dp)) {
        if (title != null) Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(title, Modifier.semantics { heading() }, style = F.headline, color = c.text)
                if (note != null) Note(note)
            }
            trailing?.invoke()
        }
        content()
    }

/** A label and its amount, with an optional line under them. [large] is what a page is about: the label, the amount in big under it, then the line, all from the left. */
@Composable
fun FigureRow(label: String, value: String, note: String? = null, color: Color = c.text, large: Boolean = false) =
    Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(3.dp)) {
        if (large) {
            Text(label, style = F.subhead, color = c.muted)
            RollingText(value, F.title, color, least = 0.6f)
        } else Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(label, Modifier.weight(1f).alignByBaseline(), style = F.subhead, color = c.muted)
            RollingText(value, F.callout, color, Modifier.alignByBaseline(), maxLines = 1)
        }
        if (note != null) RollingText(note, F.caption, c.muted)
    }

/** The finger's place while it is down, else null. Dragging up or down still scrolls the page. */
private suspend fun PointerInputScope.follow(set: (Float?) -> Unit) = awaitEachGesture {
    val down = awaitFirstDown(requireUnconsumed = false)
    set(down.position.x)
    try {
        val drag = awaitHorizontalTouchSlopOrCancellation(down.id) { change, _ -> change.consume(); set(change.position.x) }
        if (drag != null) horizontalDrag(drag.id) { it.consume(); set(it.position.x) }
    } finally { set(null) }
}

// MARK: What Statistics is made of

/** The period as a CSV file or a PDF. Nothing to share is no button. */
@Composable
fun ShareReport(report: Report) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    if (report.rows.isEmpty()) return

    fun share(type: String, mime: String, content: () -> ByteArray) {
        scope.launch {
            val file = withContext(Dispatchers.IO) {
                try { writeReport(context, "${report.fileName}.$type", content()) } catch (_: IOException) { null } catch (_: Problem) { null }
            }
            if (file == null) ui.problem = "Couldn't export" to "Could not export the file. Please try again."
            else {
                val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
                context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM, uri)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).apply { clipData = ClipData.newRawUri(null, uri) }, null))
            }
        }
    }
    MenuButton(R.drawable.ic_ios_share, "Share", listOf(
        MenuItem("CSV File", R.drawable.ic_csv) { share("csv", "text/csv") { WalletCsv.export(report.rows, book.accounts, book.categories, ::csvFields).toByteArray() } },
        MenuItem("PDF Summary", R.drawable.ic_description) { share("pdf", "application/pdf") { reportPdf(report) } }))
}

/** With a [filter], tapping a line shows its entries. Without one the lines are income, whose entries are on the same page. With a [choice] a ring comes first. */
fun LazyListScope.lines(title: String, lines: List<ReportLine>, report: Report, filter: TransactionFilter? = null, choice: RingChoice? = null) {
    if (lines.isNotEmpty()) item(title) {
        val ui = LocalUi.current
        val book = LocalBook.current
        val whole = if (filter != null) report.totals.spendingSen else report.totals.incomeSen
        fun sen(line: ReportLine) = if (filter != null) line.spendingSen else line.incomeSen
        val most = lines.maxOf(::sen).coerceAtLeast(1)
        ReportCard(title, gap = 4) {
            if (choice != null) CategoryRing(remember(report) { lines.filter { sen(it) > 0 }.map { CategorySpend(it.name, sen(it)) } }, if (filter != null) "Spent" else "Earned", whole, choice,
                Modifier.align(androidx.compose.ui.Alignment.CenterHorizontally).padding(vertical = 14.dp), large = true)
            MovingRows(lines, { it.key }) { line ->
                val category = (line.key as? ReportKey.OfCategory)?.let { book.category(it.id) }
                val icon = when (line.key) { is ReportKey.OfCategory -> symbolIcon(category?.symbol ?: "tag"); is ReportKey.OfAccount -> R.drawable.ic_account_balance; is ReportKey.OfShop -> R.drawable.ic_shopping_bag }
                val sen = sen(line)
                val color = if (line.key is ReportKey.OfCategory) c.category(category?.color) else null
                val share = if (sen > 0 && whole > 0) "${sen * 100 / whole}% · " else ""
                CardRow(icon, line.name, share + plural(line.count, "entry", "entries"), iconColor = color ?: c.accentIcon, amount = Money.format(sen), small = true, rolls = true,
                    share = sen.toFloat() / most, shareColor = color ?: c.controlAccent,
                    accountStyle = (line.key as? ReportKey.OfAccount)?.let { book.account(it.id)?.style },
                    onClick = filter?.let { { ui.push { ReportRowsPage(line, it) } } })
            }
        }
    }
}

fun LazyListScope.byDay(rows: List<Transaction>) {
    for ((day, list) in rows.groupBy { Ledger.day(it.occurredAt) }) item(day.toString()) {
        ReportCard(day.show("EEEE d MMMM"), gap = 4) { MovingRows(list, { it.id }) { TransactionRow(it, false) } }
    }
}

/** The entries behind one line of a report, with the subcategories of a category. */
@Composable
fun ReportRowsPage(line: ReportLine, filter: TransactionFilter) {
    val book = LocalBook.current
    val (rows, period) = remember(book) { reportOf(filter, book, Ledger.today()).let { it.rows(line.key, book.accounts, book.categories) to it.period } }
    val totals = Report.totals(rows)
    Page(line.name) {
        item {
            ReportCard {
                FigureRow("Spent", Money.format(totals.spendingSen), period.title, large = true)
                if (totals.incomeSen > 0) FigureRow("Earned", Money.format(totals.incomeSen))
                book.category((line.key as? ReportKey.OfCategory)?.id)?.let { category -> for (part in Report.details(rows, category)) FigureRow(part.name, Money.format(part.amountSen)) }
            }
        }
        byDay(rows)
    }
}

/** Net spending, or income, per day or month, in the colours of its categories. Touching a bar shows its amount, and the category picked in a ring stands out from the rest. */
@Composable
fun BarsCard(report: Report, income: Boolean = false, choice: RingChoice? = null) {
    val book = LocalBook.current
    val lines = if (income) report.incomeCategories else report.categories
    val parts = if (income) report.incomeBarParts else report.barParts
    val whole = if (income) report.incomeBars else report.bars
    val chosen = lines.firstOrNull { it.name == choice?.name }?.name
    val bars = if (chosen == null) whole else whole.mapIndexed { i, bar -> bar.copy(amountSen = parts[i][chosen] ?: 0) }
    val months = report.barsAreMonths
    val noun = chosen ?: if (income) "Income" else "Spending"
    val spoken = bars.filter { it.amountSen != 0L }.joinToString { "${it.day.show(if (months) "MMMM yyyy" else "d MMMM")} ${Money.format(it.amountSen)}" }
    Bars("$noun by ${if (months) "Month" else "Day"}", "$noun chart. $spoken", whole, months, c.income, parts = parts, colors = lines.map { it.name to c.chart(it.name, book.categories) }, chosen = chosen) { Money.format(bars[it].amountSen) }
}

/** What came in above the line, and what went out below it. */
@Composable
fun FlowCard(report: Report) {
    val months = report.barsAreMonths
    val spoken = report.cashOutBars.zip(report.cashInBars).filter { (out, into) -> out.amountSen != 0L || into.amountSen != 0L }
        .joinToString { (out, into) -> "${out.day.show(if (months) "MMMM yyyy" else "d MMMM")} received ${Money.format(into.amountSen)}, paid ${Money.format(out.amountSen)}" }
    Bars(if (months) "By Month" else "By Day", "Cash flow chart. $spoken", report.cashInBars, months, c.income, report.cashOutBars) { "+${Money.format(report.cashInBars[it].amountSen)} · -${Money.format(report.cashOutBars[it].amountSen)}" }
}

/** From 0 to 1 while a chart draws itself in: once its page has opened, and again for other figures ([key]). */
@Composable
fun drawnIn(key: String): () -> Float {
    // Kept when the list scrolls the chart away, so it isn't drawn in again on the way back.
    var done by rememberSaveable(key) { mutableStateOf(false) }
    val at = remember(key) { Animatable(if (done) 1f else 0f) }
    val screen = LocalScreen.current
    LaunchedEffect(at) {
        if (done) return@LaunchedEffect
        if (screen != null) snapshotFlow { screen.shown.value }.first { it > 0.9f }
        done = true
        at.animateTo(1f, tween(ChartDrawing.time, easing = LinearEasing))
    }
    return { at.value }
}

/** [under]: bars that go down from the line, in the colour of spending. [parts]: what each bar is made of, in these [colors] and in their order from the bottom, instead of one [color]. */
@Composable
fun Bars(title: String, spoken: String, bars: List<DailySpend>, months: Boolean, color: Color, under: List<DailySpend>? = null,
    parts: List<Map<String, Long>>? = null, colors: List<Pair<String, Color>> = emptyList(), chosen: String? = null, say: (Int) -> String) {
    var touched by remember(bars) { mutableStateOf<Int?>(null) }
    // The whole bars step back and the chosen category comes in.
    val only = remember { Animatable(0f) }
    var last by remember { mutableStateOf(chosen) }
    LaunchedEffect(chosen) {
        if (chosen != null) last = chosen
        only.animateTo(if (chosen != null) 1f else 0f, tween(220))
    }
    val drawn = drawnIn("${bars.first().day} ${bars.size}")
    val figures = gliding(remember(bars, under, parts) {
        val all: Map<Any, Float> = if (parts != null) bars.indices.flatMap { i -> parts[i].map { (name, sen) -> bars[i].day to name to sen.toFloat() } }.toMap()
            else bars.associate { it.day to "up" to it.amountSen.toFloat() } + under.orEmpty().associate { it.day to "down" to -it.amountSen.toFloat() }
        // A day with more refunds than spending in a category goes below the line as well.
        val ends = parts?.flatMap { day -> listOf(day.values.sumOf { maxOf(it, 0) }, day.values.sumOf { minOf(it, 0) }) } ?: (bars.map { it.amountSen } + under.orEmpty().map { -it.amountSen })
        all + mapOf("top" to maxOf(ends.max(), if (ends.min() < 0) 0 else 1).toFloat(), "bottom" to minOf(ends.min(), 0).toFloat())
    })
    // Also those that are on their way out.
    val known = remember { mutableMapOf<String, Color>() }
    known.putAll(colors)
    val haptics = LocalHapticFeedback.current
    val measurer = rememberTextMeasurer()
    val ink = c
    val labels = F.caption2.copy(color = c.muted)
    ReportCard {
        // While a bar is touched, its day and amount stand right above the line through it, in the title's place.
        Box(Modifier.fillMaxWidth()) {
            Text(title, Modifier.graphicsLayer { alpha = if (touched == null) 1f else 0f }.semantics { heading() }, style = F.headline, color = c.text, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            touched?.let {
                Text(buildAnnotatedString { withStyle(SpanStyle(c.muted)) { append(bars[it].day.show(if (months) "MMM yyyy" else "EEE d MMM")) }; append("  ${say(it)}") },
                    Modifier.align(Alignment.BottomStart).layout { text, room ->
                        val placed = text.measure(room.copy(minWidth = 0))
                        layout(room.maxWidth, placed.height) { placed.place(((it + 0.5f) / bars.size * room.maxWidth - placed.width / 2f).roundToInt().coerceIn(0, room.maxWidth - placed.width), 0) }
                    }, style = F.subhead.semi, color = c.text, maxLines = 1)
            }
        }
        Canvas(Modifier.fillMaxWidth().height(170.dp).semantics { contentDescription = spoken }.pointerInput(bars) {
            follow { x ->
                val next = x?.let { (it / size.width * bars.size).toInt().coerceIn(bars.indices) }
                if (next != null && touched != null && next != touched) haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                touched = next
            }
        }) {
            val plot = size.height - 20.dp.toPx()
            val top = figures["top"]
            val bottom = figures["bottom"]
            fun y(sen: Float) = (top - sen) / (top - bottom) * plot
            val step = size.width / bars.size
            val every = maxOf(1, (bars.size + 5) / 6)
            fun bar(i: Int, sen: Float, color: Color) {
                val end = y(sen * ChartDrawing.bar(i, bars.size, drawn()))
                val height = Math.abs(end - y(0f))
                if (height == 0f) return
                // Round at its end and flat where it stands.
                val round = CornerRadius(minOf(3.dp.toPx(), step * 0.35f, height))
                val flat = CornerRadius.Zero
                val place = Rect(Offset(step * (i + 0.15f), minOf(y(0f), end)), Size(step * 0.7f, height))
                val shape = if (sen > 0) RoundRect(place, round, round, flat, flat) else RoundRect(place, flat, flat, round, round)
                drawPath(Path().apply { addRoundRect(shape) }, color.copy(alpha = color.alpha * if (touched == null || touched == i) 1f else 0.35f))
            }
            /** Bar [i] made of these [colors], the first at the bottom. */
            fun pile(i: Int, colors: List<Pair<String, Color>>, alpha: Float) {
                val grown = ChartDrawing.bar(i, bars.size, drawn())
                for (up in listOf(true, false)) {
                    val some = colors.mapNotNull { (name, color) -> figures[bars[i].day to name].takeIf { it != 0f && it > 0 == up }?.let { it * grown to color } }
                    val end = y(some.map { it.first }.sum())
                    val height = Math.abs(end - y(0f))
                    if (height == 0f) continue
                    val round = CornerRadius(minOf(3.dp.toPx(), step * 0.35f, height))
                    val flat = CornerRadius.Zero
                    val place = Rect(Offset(step * (i + 0.15f), minOf(y(0f), end)), Size(step * 0.7f, height))
                    clipPath(Path().apply { addRoundRect(if (up) RoundRect(place, round, round, flat, flat) else RoundRect(place, flat, flat, round, round)) }) {
                        var sen = 0f
                        for ((more, color) in some) {
                            val from = y(sen)
                            sen += more
                            drawRect(color.copy(alpha = alpha * if (touched == null || touched == i) 1f else 0.35f), Offset(place.left, minOf(from, y(sen))), Size(place.width, Math.abs(y(sen) - from)))
                        }
                    }
                }
            }
            for (level in 0..4) {
                val height = plot * level / 4
                drawLine(ink.gridline, Offset(0f, height), Offset(size.width, height), 0.75.dp.toPx())
            }
            val dash = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 3.dp.toPx()))
            for (i in bars.indices step maxOf(1, (bars.size + 30) / 31)) {
                val x = step * (i + 0.5f)
                drawLine(ink.gridline, Offset(x, 0f), Offset(x, plot), 0.5.dp.toPx(), pathEffect = dash)
            }
            touched?.let { drawLine(ink.chartGuide, Offset(step * (it + 0.5f), -8.dp.toPx()), Offset(step * (it + 0.5f), plot), 1.5.dp.toPx()) }
            if (under != null) drawLine(ink.gridline, Offset(0f, y(0f)), Offset(size.width, y(0f)), 1.dp.toPx())
            val piles = colors + known.filterKeys { name -> colors.none { it.first == name } }.toList()
            for ((i, one) in bars.withIndex()) {
                if (parts == null) bar(i, figures[one.day to "up"], color)
                else {
                    pile(i, piles, 1 - 0.8f * only.value)
                    if (only.value > 0) pile(i, colors.filter { it.first == last }, only.value)
                }
                if (under != null) bar(i, figures[one.day to "down"], ink.chart[0])
                if (i % every == 0) {
                    val text = measurer.measure(one.day.show(if (months) "MMM" else if (bars.size <= 7) "EEE" else "d"), labels)
                    drawText(text, topLeft = Offset((step * (i + 0.5f) - text.size.width / 2).coerceIn(0f, maxOf(0f, size.width - text.size.width)), plot + 3.dp.toPx()))
                }
            }
        }
    }
}

/** One report at a time: the last one is removed first. */
private fun writeReport(context: Context, name: String, content: ByteArray): File {
    val folder = File(context.cacheDir, "reports")
    folder.deleteRecursively()
    folder.mkdirs()
    return File(folder, name).also { it.writeBytes(content) }
}

/** The summary on one or two A4 pages. Always dark text on white, whatever the app looks like. */
private fun reportPdf(report: Report): ByteArray {
    val width = 595
    val height = 842
    val margin = 48f
    val document = PdfDocument()
    var page: PdfDocument.Page? = null
    var y = 0f
    fun paint(size: Float, bold: Boolean = false, dark: Boolean = true) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size; typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT; color = if (dark) 0xFF000000.toInt() else 0xFF555555.toInt()
    }
    fun start() {
        page?.let(document::finishPage)
        page = document.startPage(PdfDocument.PageInfo.Builder(width, height, document.pages.size + 1).create())
        y = margin
    }
    fun need(space: Float) { if (y + space > height - margin) start() }
    /** [y] is the top of the line. */
    fun draw(text: String, x: Float, paint: TextPaint) = page!!.canvas.drawText(text, x, y - paint.ascent(), paint)
    val label = paint(11f, dark = false)
    val value = paint(11f)
    try {
        start()
        draw("Trekk report", margin, paint(22f, true)); y += 30
        draw(report.period.title, margin, paint(13f, dark = false)); y += 26
        for (section in report.summary) {
            need(54f) // a title is never alone at the bottom
            y += 10
            draw(section.title, margin, paint(13f, true)); y += 22
            for ((name, amount) in section.lines) {
                need(17f)
                val right = width - margin - value.measureText(amount)
                draw(TextUtils.ellipsize(name, label, right - 12 - margin, TextUtils.TruncateAt.END).toString(), margin, label)
                draw(amount, right, value)
                y += 17
            }
        }
        document.finishPage(page)
        return ByteArrayOutputStream().also(document::writeTo).toByteArray()
    } finally { document.close() }
}

// MARK: Monthly Report

@Composable
fun MonthlyReportPage() {
    val book = LocalBook.current
    val today = Ledger.today()
    val months = remember(book, today) { MonthlyReport.months(book.transactions, today) }
    /** Null shows the last finished month. */
    var chosen by remember { mutableStateOf<ReportPeriod?>(null) }
    val month = months.find { it == chosen } ?: months.lastOrNull()
    val monthly = remember(book, month, today) {
        month?.let { MonthlyReport(it, book.transactions, book.accounts, book.categories, book.budgets, book.subscriptions, book.ledger, book.purchases.filter { p -> p.tracksInBills }.map { p -> p.id }.toSet(), today) }
    }
    Page("Monthly Report") {
        if (month == null || monthly == null) {
            emptyPage("No finished month yet", R.drawable.ic_calendar_today)
            return@Page
        }
        val report = monthly.report
        item { PeriodStepper(month.title, if (month == months.first()) null else ({ chosen = month.moved(-1) }), if (month == months.last()) null else ({ chosen = month.moved(1) })) }
        item { ScoreCard(monthly) }
        item {
            ReportCard("Key Figures") {
                FigureRow("Spent", Money.format(report.totals.spendingSen), report.before?.let { report.change(report.totals.spendingSen, it.spendingSen) })
                FigureRow("Earned", Money.format(report.totals.incomeSen), report.before?.let { report.change(report.totals.incomeSen, it.incomeSen) })
                FigureRow("Left", Money.format(report.leftSen), color = if (report.leftSen < 0) c.warning else c.income)
            }
        }
        val (slices, net) = Ledger.categorySpending(report.rows, book.categories)
        if (slices.isNotEmpty()) item { CategoryRingCard("Spending by Category", emptyList(), slices, net) }
        if (monthly.changes.isNotEmpty()) item {
            ReportCard("Biggest Changes", "Against ${report.compared.second.title}") {
                for (change in monthly.changes.take(5)) FigureRow(change.name, (if (change.changeSen > 0) "+" else "") + Money.format(change.changeSen), "${Money.format(change.nowSen)}, before ${Money.format(change.beforeSen)}")
            }
        }
        if (monthly.budgets.isNotEmpty() || monthly.otherBudgets > 0) item {
            ReportCard("Budgets", "Checked against the limits set now." + if (monthly.otherBudgets > 0) " Only monthly budgets are checked here." else "") {
                for (budget in monthly.budgets) FigureRow(budget.name, if (budget.kept) "Kept" else "Over", "${Money.format(budget.spentSen)} of ${Money.format(budget.limitSen)}", if (budget.kept) c.income else c.warning)
            }
        }
        if (monthly.billCount > 0) item {
            ReportCard("Bills") { FigureRow("Paid", "${monthly.billsPaid} of ${monthly.billCount}", "${Money.format(monthly.billsPaidSen)} of ${Money.format(monthly.billsSen)}") }
        }
        if (book.goals.isNotEmpty()) item {
            ReportCard("Savings Goals", "As they are today") {
                for (goal in book.goals) FigureRow(goal.name, if (goal.targetSen > 0) "${goal.savedSen * 100 / goal.targetSen}%" else "–", "${Money.format(goal.savedSen)} of ${Money.format(goal.targetSen)}")
            }
        }
        item { ExplainCard(monthly.facts) }
    }
}

@Composable
private fun ScoreCard(monthly: MonthlyReport) {
    val score = monthly.score
    ReportCard("Health Score", if (score == null) "Not enough data for a score. It needs at least ${MonthlyReport.partsNeeded} of these parts."
        else "The parts below, weighted. A part without data doesn't count.") {
        if (score != null) {
            Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp)) {
                RollingText("$score", F.largeTitle, c.text, Modifier.alignByBaseline())
                Text("of 100", Modifier.alignByBaseline(), style = F.subhead, color = c.muted)
            }
            Track(score / 100f, c.controlAccent, Modifier.clearAndSetSemantics {})
        }
        for (part in monthly.parts) {
            HorizontalDivider(thickness = 0.5.dp, color = c.divider)
            Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                FigureRow(part.title, part.points?.let { "$it of 100" } ?: "Not counted", color = if (part.points == null) c.muted else c.text)
                Note(part.figures, color = c.text)
                Text("${part.rule} Weight ${part.weight}.", style = F.caption2, color = c.muted)
            }
        }
    }
}

// MARK: Net Worth

@Composable
fun NetWorthPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val today = Ledger.today()
    val assets = remember(book) { book.items(AssetType) }
    val worth = remember(book, today) {
        val ids = book.payLaterAccounts.map { it.id }.toSet()
        NetWorth(book.accounts, book.transactions, book.purchases, PayLaterLedger.payments(book.transactions, book.purchases, ids), ids, assets, book.items(DebtType), today, book.sharedBills, book.items(PersonPaymentType))
    }
    fun edit(asset: Asset?) = ui.push(form = true) { AssetForm(asset) }
    Page("Net Worth", actions = { IconButton({ edit(null) }) { Icon(painterResource(R.drawable.ic_add), "Add something you own or owe", tint = c.amber) } }) {
        if (worth.own.isEmpty() && worth.owe.isEmpty() && worth.leftOut.isEmpty()) return@Page emptyPage("Nothing to add up yet", R.drawable.ic_balance)
        item {
            ReportCard {
                FigureRow("Net worth", Money.format(worth.totalSen), large = true)
                FigureRow("You own", Money.format(worth.ownSen))
                FigureRow("You owe", Money.format(worth.oweSen))
            }
        }
        if (worth.own.isEmpty() && worth.owe.isEmpty()) emptyBelow("Nothing to add up yet", R.drawable.ic_balance)
        else item { WorthLine(worth.points) }
        for ((title, note, lines) in listOf(Triple("You Own", "Tap one you added to change its value.", worth.own), Triple("You Owe", "Credit cards, PayLater, loans, people and what you added.", worth.owe),
            Triple("Not Counted", "Accounts you left out of net worth.", worth.leftOut))) if (lines.isNotEmpty()) item(title) {
            ReportCard(title, note, 4) {
                Rows(inset = 50.dp) {
                    for (line in lines) {
                        val account = if (line.isAsset) null else book.account(line.id)
                        val asset = if (line.isAsset) assets.find { it.id == line.id } else null
                        CardRow(if (line.isAsset) R.drawable.ic_sell else R.drawable.ic_account_balance, line.name.ifEmpty { "No name" },
                            account?.let { it.extra.note ?: it.provider.label } ?: asset?.values?.lastOrNull()?.let { "Set ${it.date.short}" } ?: if (line.isAsset) "No value yet" else "Paybacks",
                            amount = Money.format(line.sen), small = true, accountStyle = account?.style, onClick = asset?.let { { edit(it) } })
                    }
                }
            }
        }
        item { Note("Money in savings goals isn't added, because it is already in your accounts. To leave an account out, open it in More → Accounts.", Modifier.padding(horizontal = 4.dp)) }
    }
}

/** Net worth at each month's end, and today. */
@Composable
private fun WorthLine(points: List<NetWorth.Point>) = ReportCard("Over Time", if (points.size > 1) "At the end of each month, and today"
    else "The line starts after the first month's end where every balance is known. A balance you set yourself says nothing about the time before it, so Trekk doesn't guess.") {
    if (points.size > 1) LineChart("Net worth chart", points.map { DailySpend(it.day, it.sen) }, points.first().day.show("MMM yyyy"), "Today") { if (it.day == points.last().day) "Today" else it.day.short }
}

/** An amount over time. Touching it shows a point. */
@Composable
fun LineChart(name: String, points: List<DailySpend>, start: String, end: String, title: (DailySpend) -> String) {
    var finger by remember(points) { mutableStateOf<Float?>(null) }
    val drawn = drawnIn("${points.first().day} ${points.size}")
    val figures = gliding(remember(points) { points.associate { it.day as Any to it.amountSen.toFloat() } + mapOf("top" to points.maxOf { it.amountSen }.toFloat(), "bottom" to points.minOf { it.amountSen }.toFloat()) })
    val colors = c
    val first = points.first().day
    val span = maxOf(points.last().day.toEpochDay() - first.toEpochDay(), 1).toFloat()
    fun at(day: LocalDate) = (day.toEpochDay() - first.toEpochDay()) / span
    val shown = finger?.let { f -> points.minBy { Math.abs(at(it.day) - f) } } ?: points.last()
    Text("${title(shown)} · ${Money.format(shown.amountSen)}", style = F.caption.semi, color = c.apricot)
    val spoken = points.joinToString { "${it.day.show("d MMMM yyyy")} ${Money.format(it.amountSen)}" }
    Canvas(Modifier.fillMaxWidth().height(170.dp).clipToBounds().semantics { contentDescription = "$name. $spoken" }.pointerInput(points) { follow { x -> finger = x?.let { it / size.width } } }) {
        val pad = 8.dp.toPx()
        val top = figures["top"]
        val bottom = figures["bottom"]
        fun x(day: LocalDate) = pad + at(day) * (size.width - 2 * pad)
        fun y(sen: Float) = if (top == bottom) size.height / 2 else pad + (top - sen) / (top - bottom) * (size.height - 2 * pad)
        if (bottom < 0 && top >= 0) drawLine(colors.chartGuide, Offset(0f, y(0f)), Offset(size.width, y(0f)), 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 3.dp.toPx())))
        if (finger != null) drawLine(colors.chartGuide, Offset(x(shown.day), 0f), Offset(x(shown.day), size.height), 1.5.dp.toPx())
        val line = Path().apply { points.forEachIndexed { i, p -> if (i == 0) moveTo(x(p.day), y(figures[p.day])) else lineTo(x(p.day), y(figures[p.day])) } }
        clipRect(right = size.width * ChartDrawing.line(drawn())) { drawPath(line, colors.trendStroke.first(), style = Stroke(3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)) }
        drawCircle(if (finger == null) colors.apricot else colors.text, 5.dp.toPx() * ChartDrawing.dot(drawn()), Offset(x(shown.day), y(figures[shown.day])))
    }
    Row { Text(start, Modifier.weight(1f), style = F.caption2, color = c.muted); Text(end, style = F.caption2, color = c.muted) }
}

@Composable
private fun AssetForm(old: Asset?) {
    val ui = LocalUi.current
    val draft = rememberDraft("asset", old?.id, old)
    var asset by draft.keep("asset") { old ?: Asset(newId()) }
    var note by draft.keep("note") { asset.note.orEmpty() }
    var amount by draft.keep("amount") { "" }
    var day by draft.keep("day") { Ledger.today() }
    var deleting by remember { mutableStateOf(false) }
    val asking = rememberAsking()
    FormPage(if (old == null) "New item" else "Edit item", onSave = {
        val sen = if (amount.isBlank()) null else Money.parseBalance(amount)
        when {
            amount.isNotBlank() && sen == null -> asking.ask(Spot.AMOUNT, Money.problem(amount))
            sen != null && sen < 0 -> asking.ask(Spot.AMOUNT, "Enter a value of RM0.00 or more, and choose \"I owe it\" for a debt.")
            else -> {
                val saved = asset.copy(name = asset.name.trim(), note = note.trim().ifEmpty { null })
                ui.save { saveItem(AssetType, if (sen == null) saved else saved.set(sen, day)) }
            }
        }
    }) {
        Segments(listOf(false, true), asset.isDebt, { if (it) "I owe it" else "I own it" }) { asset = asset.copy(isDebt = it) }
        Section(footer = "For things no account in Trekk holds, such as a car, a house or a car loan.") {
            InputRow(asset.name, "Name") { asset = asset.copy(name = it) }
            InputRow(note, "Note (optional)", 4) { note = it }
        }
        Section(if (asset.values.isEmpty()) "Value" else "New value", "A value counts from its date until the next one. Add older values to see them in the line over time.") {
            Asked(asking, Spot.AMOUNT, amount) { MoneyRow(amount) { amount = it } }
            DateRow("On", day) { day = it }
        }
        if (asset.values.isNotEmpty()) Section("Earlier values") {
            for (value in asset.values.reversed()) FormRow {
                Text(value.date.short, Modifier.weight(1f), style = F.body, color = c.text)
                Text(Money.format(value.amountSen), style = F.body, color = c.muted)
                IconButton({ asset = asset.copy(values = asset.values - value) }) { Icon(painterResource(R.drawable.ic_delete), "Remove the value of ${value.date.short}", Modifier.size(20.dp), c.error) }
            }
        }
        if (old != null) Section { ActionRow("Delete", c.error, center = true) { deleting = true } }
    }
    if (deleting) Ask("Delete ${old!!.name}?", "It and its values are removed from your net worth.", "Delete", close = { deleting = false }) { ui.save("Couldn't delete") { deleteItem(old.id) } }
}
