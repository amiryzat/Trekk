package com.amiryzat.trekk.ui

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
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.input.KeyboardType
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

// Reports, Monthly Report and Net Worth: the twins of ReportsView, MonthlyReportView and NetWorthView.

// MARK: Shared by these pages and the Money Plan

/** Title between two arrows. A missing action is a dimmed arrow. */
@Composable
fun PeriodStepper(title: String, back: (() -> Unit)?, forward: (() -> Unit)?) = Row(Modifier.card(), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
    IconButton({ back?.invoke() }, enabled = back != null) { Icon(painterResource(R.drawable.ic_chevron_left), "Earlier", tint = if (back != null) c.apricot else c.muted.copy(alpha = 0.4f)) }
    Fit(title, F.headline.copy(textAlign = TextAlign.Center), c.apricot, Modifier.weight(1f).semantics { heading(); liveRegion = LiveRegionMode.Polite })
    IconButton({ forward?.invoke() }, enabled = forward != null) { Icon(painterResource(R.drawable.ic_chevron_right), "Later", tint = if (forward != null) c.apricot else c.muted.copy(alpha = 0.4f)) }
}

@Composable
fun ReportCard(title: String? = null, note: String? = null, gap: Int = 14, content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.card(22.dp).fillMaxWidth().padding(18.dp), Arrangement.spacedBy(gap.dp)) {
        if (title != null) Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(title, Modifier.semantics { heading() }, style = F.headline, color = c.text)
            if (note != null) Note(note)
        }
        content()
    }

/** A label and its amount, with an optional line under them. */
@Composable
fun FigureRow(label: String, value: String, note: String? = null, color: Color = c.text, large: Boolean = false) =
    Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(3.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(label, Modifier.weight(1f).alignByBaseline(), style = F.subhead, color = c.muted)
            Text(value, Modifier.alignByBaseline(), style = if (large) F.title2 else F.callout, color = color, maxLines = 1)
        }
        if (note != null) Note(note)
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

// MARK: Reports

@Composable
fun ReportsPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val today = Ledger.today()
    var period by remember { mutableStateOf(ReportPeriod.of(ReportPeriod.Kind.MONTH, today)) }
    val report = remember(book, period, today) { Report(period, book.transactions, book.accounts, book.categories, today) }
    val latest = remember(book, today) { maxOf(book.confirmed.maxOfOrNull { Ledger.day(it.occurredAt) } ?: today, today) }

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

    Page("Reports", actions = {
        if (report.rows.isNotEmpty()) MenuButton(R.drawable.ic_ios_share, "Share", listOf(
            MenuItem("CSV File", R.drawable.ic_csv) { share("csv", "text/csv") { WalletCsv.export(report.rows, book.accounts, book.categories, ::csvFields).toByteArray() } },
            MenuItem("PDF Summary", R.drawable.ic_description) { share("pdf", "application/pdf") { reportPdf(report) } }))
    }) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Segments(ReportPeriod.Kind.entries, period.kind, { it.label }) { kind ->
                    // Stays around the same days: the current period when today was in view, else the one the last day is in.
                    val day = if (today in period) today else period.lastDay
                    if (kind != period.kind) period = if (kind == ReportPeriod.Kind.DATES) ReportPeriod.of(period.start, day) else ReportPeriod.of(kind, day)
                }
                PeriodStepper(period.title, { period = period.moved(-1) }, if (period.end <= latest) ({ period = period.moved(1) }) else null)
                if (period.kind == ReportPeriod.Kind.DATES) Rows(Modifier.card(22.dp)) {
                    DateRow("From", period.start, to = period.lastDay) { period = ReportPeriod.of(it, period.lastDay) }
                    DateRow("To", period.lastDay, from = period.start) { period = ReportPeriod.of(period.start, it) }
                }
            }
        }
        item {
            ReportCard {
                val before = report.before
                FigureRow("Spent", Money.format(report.totals.spendingSen), before?.let { report.change(report.soFar.spendingSen, it.spendingSen) }, large = true)
                FigureRow("Earned", Money.format(report.totals.incomeSen), before?.let { report.change(report.soFar.incomeSen, it.incomeSen) })
                FigureRow("Left", Money.format(report.leftSen), color = if (report.leftSen < 0) c.warning else c.income)
                if (before == null) Note("Nothing was recorded for ${report.compared.second.title}, so there is nothing to compare with.")
            }
        }
        if (report.accounts.isEmpty()) item { Empty("Nothing recorded", R.drawable.ic_show_chart, "There is no spending or income in this period.") }
        else {
            if (report.bars.size > 1) item { BarsCard(report) }
            lines(ui, "Spending by Category", report.categories, report) { line ->
                val category = book.category((line.key as ReportKey.OfCategory).id)
                symbolIcon(category?.symbol ?: "tag") to category?.colorHex
            }
            lines(ui, "Accounts", report.accounts, report) { R.drawable.ic_account_balance to null }
            lines(ui, "Top Shops", report.shops, report) { R.drawable.ic_shopping_bag to null }
            if (report.biggest.isNotEmpty()) item { ReportCard("Biggest Payments", gap = 4) { Rows(inset = 50.dp) { for (t in report.biggest) TransactionRow(t, true) } } }
        }
        item { Note("Transfers and entries you left out of reports aren't counted. The CSV file holds them too.", Modifier.padding(horizontal = 4.dp)) }
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.lines(ui: Ui, title: String, lines: List<ReportLine>, report: Report, icon: (ReportLine) -> Pair<Int, Int?>) {
    if (lines.isNotEmpty()) item {
        ReportCard(title, gap = 4) {
            Rows(inset = 50.dp) {
                for (line in lines) {
                    val (symbol, color) = icon(line)
                    val count = plural(line.count, "entry", "entries")
                    val share = if (line.spendingSen > 0 && report.totals.spendingSen > 0) "${line.spendingSen * 100 / report.totals.spendingSen}% · " else ""
                    CardRow(symbol, line.name, share + count, iconColor = color?.let { c.category(it) } ?: c.accentIcon, amount = Money.format(line.spendingSen),
                        caption = if (line.incomeSen > 0) "+" + Money.format(line.incomeSen) else null, small = true) { ui.push { ReportRowsPage(line, report.period) } }
                }
            }
        }
    }
}

/** The entries behind one line of a report, with the finer labels of a category. */
@Composable
private fun ReportRowsPage(line: ReportLine, period: ReportPeriod) {
    val book = LocalBook.current
    val rows = remember(book) { Report(period, book.transactions, book.accounts, book.categories, Ledger.today()).rows(line.key, book.accounts, book.categories) }
    val totals = Report.totals(rows)
    Page(line.name) {
        item {
            ReportCard {
                FigureRow("Spent", Money.format(totals.spendingSen), period.title, large = true)
                if (totals.incomeSen > 0) FigureRow("Earned", Money.format(totals.incomeSen))
                if (line.key is ReportKey.OfCategory) for (part in Report.details(rows)) FigureRow(part.name, Money.format(part.amountSen))
            }
        }
        for ((day, list) in rows.groupBy { Ledger.day(it.occurredAt) }) item(day.toString()) {
            ReportCard(day.show("EEEE d MMMM"), gap = 4) { Rows(inset = 50.dp) { for (t in list) TransactionRow(t, false) } }
        }
    }
}

/** Net spending per day or month. Touching a bar shows its amount. */
@Composable
private fun BarsCard(report: Report) {
    val bars = report.bars
    val months = report.barsAreMonths
    var touched by remember(report) { mutableStateOf<Int?>(null) }
    val measurer = rememberTextMeasurer()
    val colors = c
    val labels = F.caption2.copy(color = c.muted)
    val spoken = bars.filter { it.amountSen != 0L }.joinToString { "${it.day.show(if (months) "MMMM yyyy" else "d MMMM")} ${Money.format(it.amountSen)}" }
    ReportCard {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(if (months) "Spending by Month" else "Spending by Day", Modifier.weight(1f).alignByBaseline().semantics { heading() }, style = F.headline, color = c.text)
            touched?.let { bars[it] }?.let { Text("${it.day.show(if (months) "MMM yyyy" else "d MMM")} · ${Money.format(it.amountSen)}", Modifier.alignByBaseline(), style = F.caption.semi, color = c.apricot, maxLines = 1) }
        }
        Canvas(Modifier.fillMaxWidth().height(170.dp).clipToBounds().semantics { contentDescription = "Spending chart. $spoken" }.pointerInput(report) {
            follow { x -> touched = x?.let { (it / size.width * bars.size).toInt().coerceIn(bars.indices) } }
        }) {
            val plot = size.height - 20.dp.toPx()
            val top = maxOf(bars.maxOf { it.amountSen }, 1).toFloat()
            val bottom = minOf(bars.minOf { it.amountSen }, 0).toFloat()
            fun y(sen: Float) = (top - sen) / (top - bottom) * plot
            val step = size.width / bars.size
            val every = maxOf(1, (bars.size + 5) / 6)
            drawLine(colors.gridline, Offset(0f, y(0f)), Offset(size.width, y(0f)), 1.dp.toPx())
            for ((i, bar) in bars.withIndex()) {
                val height = Math.abs(y(bar.amountSen.toFloat()) - y(0f))
                if (height > 0) drawRoundRect(colors.chart[0].copy(alpha = if (touched == null || touched == i) 1f else 0.35f), Offset(step * (i + 0.15f), minOf(y(0f), y(bar.amountSen.toFloat()))),
                    Size(step * 0.7f, height), CornerRadius(minOf(3.dp.toPx(), step * 0.35f, height / 2)))
                if (i % every == 0) {
                    val text = measurer.measure(bar.day.show(if (months) "MMM" else if (bars.size <= 7) "EEE" else "d"), labels)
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
            emptyPage("No finished month yet", R.drawable.ic_calendar_today, "Your first report appears when a month with entries has ended.")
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
                Text("$score", Modifier.alignByBaseline(), style = F.largeTitle, color = c.text)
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
        NetWorth(book.accounts, book.transactions, book.purchases, PayLaterLedger.payments(book.transactions, book.purchases, ids), ids, assets, book.items(DebtType), today)
    }
    fun edit(asset: Asset?) = ui.push(form = true) { AssetForm(asset) }
    Page("Net Worth", actions = { IconButton({ edit(null) }) { Icon(painterResource(R.drawable.ic_add), "Add something you own or owe", tint = c.amber) } }) {
        if (worth.own.isEmpty() && worth.owe.isEmpty() && worth.leftOut.isEmpty()) return@Page emptyPage("Nothing to add up yet", R.drawable.ic_balance, "Add an account in More → Accounts, or tap + to add something you own or owe.")
        item {
            ReportCard {
                FigureRow("Net worth", Money.format(worth.totalSen), large = true)
                FigureRow("You own", Money.format(worth.ownSen))
                FigureRow("You owe", Money.format(worth.oweSen))
            }
        }
        if (worth.own.isEmpty() && worth.owe.isEmpty()) emptyBelow("Nothing to add up yet", R.drawable.ic_balance, "Add an account in More → Accounts, or tap + to add something you own or owe.")
        else item { WorthLine(worth.points) }
        for ((title, note, lines) in listOf(Triple("You Own", "Tap one you added to change its value.", worth.own), Triple("You Owe", "Credit cards, PayLater, loans, people and what you added.", worth.owe),
            Triple("Not Counted", "Accounts you left out of net worth.", worth.leftOut))) if (lines.isNotEmpty()) item(title) {
            ReportCard(title, note, 4) {
                Rows(inset = 50.dp) {
                    for (line in lines) {
                        val account = if (line.isAsset) null else book.account(line.id)
                        val asset = if (line.isAsset) assets.find { it.id == line.id } else null
                        CardRow(if (line.isAsset) R.drawable.ic_sell else R.drawable.ic_account_balance, line.name.ifEmpty { "No name" },
                            account?.let { it.extra.note ?: it.provider.label } ?: asset?.values?.lastOrNull()?.let { "Set ${it.date.short}" } ?: if (line.isAsset) "No value yet" else "Who Owes Who",
                            amount = Money.format(line.sen), small = true, onClick = asset?.let { { edit(it) } })
                    }
                }
            }
        }
        item { Note("Money in savings goals isn't added, because it is already in your accounts. To leave an account out, open it in More → Accounts.", Modifier.padding(horizontal = 4.dp)) }
    }
}

/** Net worth at each month's end, and today. */
@Composable
private fun WorthLine(points: List<NetWorth.Point>) {
    var finger by remember(points) { mutableStateOf<Float?>(null) }
    val colors = c
    val first = points.first().day
    val span = maxOf(points.last().day.toEpochDay() - first.toEpochDay(), 1).toFloat()
    fun at(day: LocalDate) = (day.toEpochDay() - first.toEpochDay()) / span
    ReportCard("Over Time", if (points.size > 1) "At the end of each month, and today"
        else "The line starts after the first month's end where every balance is known. A balance you set yourself says nothing about the time before it, so Trekk doesn't guess.") {
        if (points.size > 1) {
            val shown = finger?.let { f -> points.minBy { Math.abs(at(it.day) - f) } } ?: points.last()
            Text("${if (shown == points.last()) "Today" else shown.day.short} · ${Money.format(shown.sen)}", style = F.caption.semi, color = c.apricot)
            val spoken = points.joinToString { "${it.day.show("d MMMM yyyy")} ${Money.format(it.sen)}" }
            Canvas(Modifier.fillMaxWidth().height(170.dp).clipToBounds().semantics { contentDescription = "Net worth chart. $spoken" }.pointerInput(points) { follow { x -> finger = x?.let { it / size.width } } }) {
                val pad = 8.dp.toPx()
                val top = points.maxOf { it.sen }
                val bottom = points.minOf { it.sen }
                fun x(day: LocalDate) = pad + at(day) * (size.width - 2 * pad)
                fun y(sen: Long) = if (top == bottom) size.height / 2 else pad + (top - sen).toFloat() / (top - bottom) * (size.height - 2 * pad)
                if (bottom < 0 && top >= 0) drawLine(colors.chartGuide, Offset(0f, y(0)), Offset(size.width, y(0)), 1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(2.dp.toPx(), 3.dp.toPx())))
                val line = Path().apply { points.forEachIndexed { i, p -> if (i == 0) moveTo(x(p.day), y(p.sen)) else lineTo(x(p.day), y(p.sen)) } }
                drawPath(line, colors.trendStroke.first(), style = Stroke(3.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
                drawCircle(if (finger == null) colors.apricot else colors.text, 5.dp.toPx(), Offset(x(shown.day), y(shown.sen)))
            }
            Row { Text(first.show("MMM yyyy"), Modifier.weight(1f), style = F.caption2, color = c.muted); Text("Today", style = F.caption2, color = c.muted) }
        }
    }
}

@Composable
private fun AssetForm(old: Asset?) {
    val ui = LocalUi.current
    var asset by remember { mutableStateOf(old ?: Asset(newId())) }
    var note by remember { mutableStateOf(asset.note.orEmpty()) }
    var amount by remember { mutableStateOf("") }
    var day by remember { mutableStateOf(Ledger.today()) }
    var deleting by remember { mutableStateOf(false) }
    FormPage(if (old == null) "New item" else "Edit item", onSave = {
        val sen = if (amount.isBlank()) null else Money.parseBalance(amount)
        when {
            amount.isNotBlank() && sen == null -> ui.problem = "Couldn't save" to Money.problem(amount)
            sen != null && sen < 0 -> ui.problem = "Couldn't save" to "Enter a value of RM0.00 or more, and choose \"I owe it\" for a debt."
            else -> {
                val saved = asset.copy(name = asset.name.trim(), note = note.trim().ifEmpty { null })
                ui.save { saveItem(AssetType, if (sen == null) saved else saved.set(sen, day)) }
            }
        }
    }) {
        Section(footer = "For things no account in Trekk holds, such as a car, a house or a car loan.") {
            SegmentRow(listOf(false, true), asset.isDebt, { if (it) "I owe it" else "I own it" }) { asset = asset.copy(isDebt = it) }
            InputRow(asset.name, "Name") { asset = asset.copy(name = it) }
            InputRow(note, "Note (optional)", 4) { note = it }
        }
        Section(if (asset.values.isEmpty()) "Value" else "New value", "A value counts from its date until the next one. Add older values to see them in the line over time.") {
            MoneyRow(amount) { amount = it }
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
