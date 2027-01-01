package com.amiryzat.trekk.ui

import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.draw.drawBehind
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.animateFloatAsState
import android.Manifest
import android.animation.ValueAnimator
import android.app.Activity
import android.content.ContextWrapper
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.os.Handler
import android.os.Looper
import android.view.PixelCopy
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.view.animation.PathInterpolator
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.io.IOException
import kotlin.math.hypot
import androidx.core.animation.doOnEnd

/** A single still frame covers the old colours until the live theme is revealed. */
private class AppearanceReveal(private val window: Window) {
    private var pending = false
    private var disposed = false
    private var movement: ValueAnimator? = null

    fun show(origin: Rect, change: () -> Unit) {
        if (pending || movement != null) return
        val host = window.decorView as? ViewGroup
        if (!ValueAnimator.areAnimatorsEnabled() || origin.isEmpty || host == null || host.width == 0 || host.height == 0) {
            change()
            return
        }
        val before = Bitmap.createBitmap(host.width, host.height, Bitmap.Config.ARGB_8888)
        pending = true
        try {
            PixelCopy.request(window, before, { result ->
                pending = false
                if (!host.isAttachedToWindow) return@request
                if (result != PixelCopy.SUCCESS || disposed || !host.hasWindowFocus() ||
                    host.width != before.width || host.height != before.height) {
                    change()
                    return@request
                }

                val center = origin.center
                var radius = hypot(origin.width, origin.height) / 2
                val end = hypot(maxOf(center.x, host.width - center.x), maxOf(center.y, host.height - center.y)) + 1f
                val picture = object : View(host.context) {
                    private val cover = Path()
                    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        shader = BitmapShader(before, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
                    }

                    override fun onDraw(canvas: Canvas) {
                        cover.rewind()
                        cover.fillType = Path.FillType.EVEN_ODD
                        cover.addRect(0f, 0f, width.toFloat(), height.toFloat(), Path.Direction.CW)
                        cover.addCircle(center.x, center.y, radius, Path.Direction.CW)
                        canvas.drawPath(cover, paint)
                    }
                }
                picture.layout(0, 0, host.width, host.height)
                host.overlay.add(picture)
                movement = ValueAnimator.ofFloat(radius, end).apply {
                    duration = 620
                    interpolator = PathInterpolator(0.42f, 0f, 0.58f, 1f)
                    addUpdateListener { radius = it.animatedValue as Float; picture.invalidate() }
                    doOnEnd { host.overlay.remove(picture); movement = null }
                }
                change()
                movement?.start()
            }, Handler(Looper.getMainLooper()))
        } catch (_: IllegalArgumentException) {
            pending = false
            change()
        }
    }

    fun clear() {
        disposed = true
        movement?.cancel()
    }
}

/** A moon and a sun that change places. The knob takes the new look at once, then slides over while the pill fades. The row around it is the button. */
@Composable
private fun AppearanceSwitch(dark: Boolean, modifier: Modifier = Modifier) {
    val at = animateFloatAsState(if (dark) 0f else 1f, springy(0.4f, 0.1f), label = "appearance")
    val (night, day) = remember { Palette(true) to Palette(false) }
    Box(Modifier.padding(end = 14.dp).size(64.dp, 34.dp).then(modifier).drawBehind {
        val round = CornerRadius(size.height / 2)
        val part = at.value.coerceIn(0f, 1f)
        drawRoundRect(lerp(night.background, day.background, part), cornerRadius = round)
        val line = 1.dp.toPx()
        drawRoundRect(lerp(night.hairline, day.hairline, part), Offset(line / 2, line / 2), Size(size.width - line, size.height - line), round, Stroke(line))
    }, Alignment.Center) {
        @Composable fun icon(id: Int, color: Color, side: Int, modifier: Modifier = Modifier) =
            Box(Modifier.graphicsLayer { translationX = side * (at.value * 2 - 1) * 15.dp.toPx() }.size(26.dp).then(modifier), Alignment.Center) { Icon(painterResource(id), null, Modifier.size(15.dp), color) }
        icon(if (dark) R.drawable.ic_sun else R.drawable.ic_moon, c.muted, -1)
        icon(if (dark) R.drawable.ic_moon else R.drawable.ic_sun, c.text, 1, Modifier.background(c.raised, CircleShape))
    }
}

@Composable
fun MoreTab(dark: Boolean, setDark: (Boolean) -> Unit) {
    val ui = LocalUi.current
    val context = LocalContext.current
    val cloud by Sync.get(context).state.collectAsState()
    val reveal = remember(context) {
        val activity = generateSequence(context) { (it as? ContextWrapper)?.baseContext }.filterIsInstance<Activity>().firstOrNull()
        activity?.window?.let(::AppearanceReveal)
    }
    DisposableEffect(reveal) { onDispose { reveal?.clear() } }
    var switchFrame by remember { mutableStateOf(Rect.Zero) }
    TabList(gap = 24.dp) {
        item { TabTitle("More") }
        item {
            val profile = LocalBook.current.profile
            Row(Modifier.card(radius = 24.dp).fillMaxWidth().clickable(role = Role.Button) { ui.push { ProfilePage() } }.padding(20.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Avatar(profile, 68.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(profile?.username ?: "Profile", style = F.title2, color = c.text)
                    Text(cloud.account ?: if (cloud.linked) "Not signed in" else "Not backed up. Create an account", style = F.subhead, color = c.muted)
                }
                Box(Modifier.size(30.dp).background(c.amberWash, CircleShape), Alignment.Center) {
                    Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(16.dp), c.apricot)
                }
            }
        }
        group("Preferences") {
            Row(Modifier.clickable(onClickLabel = if (dark) "Switch to Light" else "Switch to Dark") {
                if (reveal == null) setDark(!dark) else reveal.show(switchFrame) { setDark(!dark) }
            }.semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
                CardRow(R.drawable.ic_contrast, "Appearance", if (dark) "Dark" else "Light", Modifier.weight(1f), grouped = true)
                AppearanceSwitch(dark, Modifier.onGloballyPositioned { switchFrame = it.boundsInWindow(clipBounds = false) })
            }
            Row(Modifier.clickable(role = Role.Button) { ui.push { AccentPage() } }.padding(end = 14.dp),
                Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                CardRow(R.drawable.ic_palette, "Accent colour", c.accent.hueName, Modifier.weight(1f), grouped = true, titleLines = 2)
                Box(Modifier.size(22.dp).background(c.controlAccent, CircleShape))
                Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(16.dp), c.muted)
            }
            CardRow(symbolIcon("lock"), "App Lock", "Fingerprint or face when Trekk opens", grouped = true) { ui.push { AppLockPage() } }
        }
        group("Money") {
            CardRow(R.drawable.ic_list_alt, "Transactions", "Everything you've logged", grouped = true) { ui.push { TransactionsPage() } }
            CardRow(R.drawable.ic_account_balance, "Accounts", "Manage your accounts", grouped = true) { ui.push { AccountsPage() } }
            CardRow(R.drawable.ic_sell, "Categories", "Manage icons and colours", grouped = true) { ui.push { CategoriesPage() } }
            CardRow(R.drawable.ic_calendar_clock, "Bills & Debt", "Monthly checklist, PayLater and instalments", grouped = true) { ui.push { BillsPage() } }
            CardRow(symbolIcon("calendar.badge.clock"), "Recurring", "Salary, subscriptions and bills", grouped = true) { ui.push { RecurringPage() } }
        }
        group("Logging") {
            CardRow(symbolIcon("bolt.fill"), "Smart Automation", "Log payments from bank notifications", highlighted = true, grouped = true) { ui.push { AutomationPage() } }
            CardRow(R.drawable.ic_warning, "Review Inbox", "Unrecognised notifications", highlighted = true, grouped = true) { ui.push { ReviewPage() } }
            CardRow(R.drawable.ic_document_scanner, "Scan Receipt", "Camera or receipt image", grouped = true) { ui.push { ReceiptPage() } }
            CardRow(symbolIcon("character.cursor.ibeam"), "Learned Names", "Shops and people you renamed", grouped = true) { ui.push { LearnedNamesPage() } }
            CardRow(symbolIcon("square.on.square"), "Templates", "Save time on repeat entries", grouped = true) { ui.push { TemplatesPage() } }
        }
        group("People") {
            CardRow(symbolIcon("person.2"), "Who Owes Who", "Money lent and borrowed", grouped = true) { ui.push { PeoplePage() } }
            CardRow(symbolIcon("divide.circle"), "Bill Splits", "Scan a receipt or share a payment", grouped = true) { ui.push { BillSplitPage() } }
        }
        group("Insights") {
            CardRow(R.drawable.ic_lightbulb, "Monthly Report", "How last month went, and your health score", grouped = true) { ui.push { MonthlyReportPage() } }
            CardRow(R.drawable.ic_balance, "Net Worth", "What you own minus what you owe", grouped = true) { ui.push { NetWorthPage() } }
        }
        group("About") {
            CardRow(symbolIcon("sparkles"), "What's New", "Release notes", grouped = true) { ui.push { ReleaseNotesPage() } }
        }
        group("Backup & Import") {
            CardRow(R.drawable.ic_cloud_sync, "Backup & Sync", if (cloud.email == null) "Off" else "On", grouped = true) { ui.push { CloudPage() } }
            CardRow(symbolIcon("doc.text.magnifyingglass"), "Statement Import", "A bank's PDF or screenshot", grouped = true) { ui.push { StatementImportPage() } }
            CardRow(symbolIcon("arrow.up.arrow.down"), "CSV Import & Export", "Wallet-compatible transactions", grouped = true) { ui.push { CsvPage() } }
        }
    }
}

/** Related settings in one card, with a line between them that starts at the text. */
fun androidx.compose.foundation.lazy.LazyListScope.group(title: String, rows: @Composable () -> Unit) = item {
    Text(title, Modifier.padding(start = 14.dp, bottom = 8.dp).semantics { heading() }, style = F.subhead.semi, color = c.muted)
    Rows(Modifier.fillMaxWidth().card(22.dp), inset = 66.dp, endInset = 14.dp, content = rows)
}

// MARK: Backup & Sync

@Composable
private fun CloudPage() = Page("Backup & Sync") {
    item {
        val context = LocalContext.current
        val sync = Sync.get(context)
        val state by sync.state.collectAsState()
        val ui = LocalUi.current
        var adding by remember { mutableStateOf(false) }
        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
            if (state.email == null) Section {
                FormText("Your login expired. Sign in again to keep syncing.")
                SignInRows()
            } else Section(footer = "Trekk syncs after each change and when you open it. It also works offline.") {
                ValueRow("Account", state.account.orEmpty())
                LocalBook.current.profile?.username?.let { ValueRow("Username", it) }
                ValueRow("Last synced", state.lastSynced?.let { stamp(it) } ?: "Not yet")
                ActionRow(if (state.busy) "Syncing…" else "Sync Now", enabled = !state.busy, onClick = sync::now)
            }
            state.error?.let { Note(it, Modifier.padding(horizontal = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }, c.error) }
            if (state.refused > 0) Note("${plural(state.refused, "item")} couldn't be uploaded. They're safe on this phone.", Modifier.padding(horizontal = 16.dp), c.error)
            if (state.email != null) Section {
                FormRow(Modifier.clickable { ui.push { ProfilePage() } }.semantics(mergeDescendants = true) {}) {
                    Text("Profile", Modifier.weight(1f), style = F.body, color = c.text)
                    Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
                }
                if (state.guest != null) ActionRow("Add Data From Before You Signed In") { adding = true }
            }
            if (adding) GuestQuestion { adding = false }
        }
    }
}

/** What was recorded without an account never goes up by itself. Asked after signing in, and again whenever the user wants. */
@Composable
fun GuestQuestion(close: () -> Unit) {
    val sync = Sync.get(LocalContext.current)
    val state by sync.state.collectAsState()
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val payments = state.guest?.payments ?: return
    AlertDialog({}, { TextButton({ busy = true; scope.launch { problem = sync.addGuest(); busy = false; if (problem == null) close() } }, enabled = !busy) { Text("Add to My Account", style = F.subhead.semi, color = if (busy) c.muted else c.amber) } },
        dismissButton = { TextButton({ sync.keepSeparate(); close() }, enabled = !busy) { Text("Keep Separate", style = F.subhead.semi, color = c.muted) } }, containerColor = c.card,
        title = { Text("Add the data on this phone?", style = F.title3) }, text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(if (payments == 0) "You used Trekk on this phone before signing in. That data can be copied to your account and backed up online, or stay on this phone, separate from your account."
                    else "You recorded ${plural(payments, "payment")} before signing in. They can be copied to your account and backed up online, or stay on this phone, separate from your account.", style = F.subhead, color = c.muted)
                problem?.let { Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = F.subhead, color = c.error) }
            }
        })
}

/** In Profile. MainActivity shows the login page afterwards. */
@Composable
fun SignOutButton(modifier: Modifier) {
    val sync = Sync.get(LocalContext.current)
    val state by sync.state.collectAsState()
    val scope = rememberCoroutineScope()
    var asking by remember { mutableStateOf(false) }
    var leaving by remember { mutableStateOf(false) }
    BigButton(if (leaving) "Backing up…" else "Sign Out", modifier, enabled = !leaving, fill = c.amberWash, color = c.apricot) { asking = true }
    if (asking) Ask("Sign out of Trekk?", "Your data stays in your account and opens again when you sign in." +
        if (state.email?.isEmpty() == true) "\n\nMake sure you know your password. It can't be reset by email yet." else "", "Sign Out", close = { asking = false }) { leaving = true; scope.launch { sync.signOut(); leaving = false } }
}

// MARK: Files

@Composable
private fun CsvPage() {
    val ui = LocalUi.current
    val book by rememberUpdatedState(LocalBook.current)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var rows by remember { mutableStateOf<List<CsvRow>?>(null) }
    var reading by remember { mutableStateOf(false) }
    val open = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch {
            reading = true; rows = null
            try {
                rows = withContext(Dispatchers.IO) {
                    val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: throw IOException()
                    val text = try { Charsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString() } catch (_: java.nio.charset.CharacterCodingException) { throw Problem("Expected a UTF-8 file.") }
                    WalletCsv.parse(text)
                }
            } catch (e: Problem) { ui.problem = "CSV" to e.message!! } catch (_: IOException) { ui.problem = "CSV" to "Could not open the file. Please try again." }
            catch (_: SecurityException) { ui.problem = "CSV" to "Could not open the file. Please try again." }
            reading = false
        }
    }
    val save = rememberSaver("text/csv") { book.exportCsv() }
    val preview = rows?.let { remember(it, book) { book.previewCsv(it) } }
    Page("CSV Import & Export") {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(22.dp)) {
                Section(footer = "Semicolon-delimited MYR files. Dates use Kuala Lumpur time. Nothing is saved until you confirm the preview.") {
                    ActionRow("Choose Wallet CSV", icon = R.drawable.ic_csv, enabled = !reading && !ui.busy) { open.launch(arrayOf("text/*", "application/csv", "application/vnd.ms-excel", "application/octet-stream")) }
                    if (reading) LoadingRow("Reading CSV…")
                }
                if (preview != null) Section("Import preview") {
                    ValueRow("New transactions", "${preview.rows.size}")
                    ValueRow("Duplicates skipped", "${preview.skipped}")
                    ValueRow("Expenses", Money.format(-preview.expensesSen))
                    ValueRow("Income", Money.format(preview.incomeSen))
                    ValueRow("Net income − expenses", Money.format(preview.incomeSen - preview.expensesSen))
                    if (preview.newAccounts.isNotEmpty()) FormText("New accounts: ${preview.newAccounts.joinToString()}", c.text)
                    if (preview.matchedAccounts.isNotEmpty()) FormText("Goes into: ${preview.matchedAccounts.joinToString()}", c.text)
                    if (preview.newCategories.isNotEmpty()) FormText("New categories: ${preview.newCategories.joinToString()}", c.text)
                    FormText("Existing account and category names are matched automatically, and a bank's name goes to your account at that bank. Missing accounts start at RM0.00. Wallet category names, notes and labels are preserved. Payments from before you last set an account's balance don't change that balance.", style = F.caption)
                    FormText("Matching account, timestamp, type, amount, note and payee are treated as duplicates, including identical rows in this file. Review overlapping bank or manual records before importing.", style = F.caption)
                    ActionRow("Import ${plural(preview.rows.size, "transaction")}", enabled = preview.rows.isNotEmpty() && !ui.busy) {
                        val chosen = rows.orEmpty()
                        ui.write("CSV", { done -> rows = null; ui.problem = "CSV" to "Imported ${plural(done.rows.size, "transaction")}. Skipped ${plural(done.skipped, "duplicate")}." }) { importCsv(chosen) }
                    }
                    ActionRow("Cancel preview", c.text) { rows = null }
                }
                Section("Export", "Exports all confirmed transactions with Wallet columns, signed MYR amounts and exact timestamps to the second. Extra Trekk columns preserve refunds, balance adjustments and transfer destinations. Review inbox text is excluded.") {
                    ActionRow("Export transactions CSV", icon = R.drawable.ic_ios_share) { save("Trekk-transactions.csv") }
                }
            }
        }
    }
}

/** Asks where to save a file, then writes it. */
@Composable
private fun rememberSaver(type: String, text: () -> String): (String) -> Unit {
    val ui = LocalUi.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val content by rememberUpdatedState(text)
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument(type)) { uri ->
        if (uri != null) scope.launch {
            val failed = withContext(Dispatchers.IO) {
                try { (context.contentResolver.openOutputStream(uri, "wt") ?: throw IOException()).use { it.write(content().toByteArray()) }; false }
                catch (_: IOException) { true } catch (_: SecurityException) { true }
            }
            if (failed) ui.problem = "Couldn't export" to "Could not export the file. Please try again."
        }
    }
    return { launcher.launch(it) }
}

// MARK: Receipts

@Composable
private fun ReceiptPage() {
    val ui = LocalUi.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var reading by remember { mutableStateOf(false) }
    // One file, replaced by each photo and deleted once it is read.
    val file = remember { File(context.cacheDir, "receipts/photo.jpg") }
    val photo = remember { FileProvider.getUriForFile(context, "${context.packageName}.files", file.also { it.parentFile?.mkdirs() }) }
    fun read(uri: Uri, source: Source) = scope.launch {
        reading = true
        val text = try { ReceiptOcr.text(context, uri) } catch (_: IOException) { null } finally { file.delete() }
        val found = text?.takeIf { it.isNotBlank() }?.let(ReceiptParser::read)
        reading = false
        when {
            text.isNullOrBlank() -> ui.problem = "Couldn't read receipt" to "No readable receipt text was found. Try a clearer image with the full receipt visible."
            found == null -> ui.problem = "Couldn't read receipt" to "This image appears to contain a verification code and was discarded."
            else -> ui.push(form = true) { TransactionForm(scan = found, source = source) }
        }
    }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { if (it) read(photo, Source.RECEIPT) }
    val library = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { if (it != null) read(it, Source.SCREENSHOT) }
    Page("Scan Receipt") {
        item {
            Section {
                FormText("Photograph one receipt at a time or import a receipt image. Review the suggested details before saving an expense. The photo is read on this phone and isn't kept.")
                ActionRow("Scan Receipt", icon = R.drawable.ic_document_scanner, enabled = !reading) {
                    try { camera.launch(photo) } catch (_: ActivityNotFoundException) { ui.problem = "Couldn't open the camera" to "Import an image instead." }
                }
                ActionRow("Import Receipt Image", icon = R.drawable.ic_image, enabled = !reading) { library.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
                if (reading) LoadingRow("Reading receipt…")
                if (LocalBook.current.accounts.isEmpty()) FormText("Add an account before saving your scanned expense.", style = F.caption)
            }
        }
    }
}

// MARK: Review

@Composable
fun ReviewPage() {
    val ui = LocalUi.current
    val book by rememberUpdatedState(LocalBook.current)
    val export = rememberSaver("application/x-ndjson") { reviewLog(book) }
    val items = remember(book) { book.review.sortedByDescending { it.createdAt } }
    val filtered = remember(book) { book.filtered() }
    Page("Review Inbox", actions = { MenuButton(R.drawable.ic_more_vert, "More options", listOf(MenuItem("Export for Claude", R.drawable.ic_ios_share) { export("trekk-review-log.jsonl") })) }) {
        if (items.isEmpty()) { if (filtered.isEmpty()) emptyPage("No items to review", R.drawable.ic_check_circle) else emptyBelow("No items to review", R.drawable.ic_check_circle) }
        items(items, { it.id }) { t ->
            CardRow(R.drawable.ic_warning, t.reviewReason ?: "Needs review", listOfNotNull(book.account(t.accountId)?.name, stamp(t.createdAt)).joinToString(" · "), highlighted = true) { ui.push(form = true) { ReviewItem(t.id) } }
        }
        if (filtered.isNotEmpty()) item { CardRow(R.drawable.ic_notifications, "Filtered alerts", "Promotions Trekk put away in the last 30 days") { ui.push { FilteredPage() } } }
    }
}

private fun Book.filtered() = transactions.filter { AlertNoise.isFiltered(it) && it.createdAt > System.currentTimeMillis() - 30 * 86_400_000L }.sortedByDescending { it.createdAt }

@Composable
private fun FilteredPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val items = remember(book) { book.filtered() }
    Page("Filtered Alerts") {
        item { Note("Trekk put these away because they aren't payments. Open one to bring it back if that is wrong.", Modifier.padding(start = 4.dp)) }
        items(items, { it.id }) { t ->
            CardRow(R.drawable.ic_notifications, t.rawText.orEmpty().replace('\n', ' '), listOfNotNull(t.reviewReason?.removePrefix(AlertNoise.prefix)?.replaceFirstChar(Char::uppercase), stamp(t.createdAt)).joinToString(" · ")) { ui.push(form = true) { ReviewItem(t.id) } }
        }
    }
}

/** What the parsers made of every alert, for writing better ones. The only export that holds alert text. */
private fun reviewLog(book: Book) = book.transactions.filter { it.rawText != null }.joinToString("\n") { t ->
    JSONObject().put("raw_text", t.rawText).put("status", t.status.wire).put("account_id", t.accountId).put("type", t.type?.wire).put("amount_sen", t.amountSen?.toString())
        .put("merchant", t.detectedName).put("payment_method", t.method?.wire).put("review_reason", t.reviewReason).put("created_at", time(t.createdAt)).toString()
}

@Composable
private fun ReviewItem(id: String) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val open = book[Kinds.transactions][id]?.takeIf { it.status == Status.NEEDS_REVIEW || AlertNoise.isFiltered(it) }
    val t = lastKnown(open) ?: return
    LaunchedEffect(id) { ui.logged.mark(listOf(id), book.transactions) } // saved by the user, so it isn't news afterwards
    LaunchedEffect(open == null) { if (open == null) ui.close(screen) } // converted, dismissed, or handled on another phone
    FormPage("Review Item", save = null) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            IconBadge(R.drawable.ic_warning, true)
            Column { Text(t.reviewReason ?: "Needs review", style = F.headline, color = c.text); Note(listOfNotNull(book.account(t.accountId)?.name, stamp(t.createdAt)).joinToString(" · ")) }
        }
        Section(if (t.rawText != null) "Raw notification" else null) {
            if (t.rawText != null) SelectionContainer { FormText(t.rawText, c.text, F.body) } else FormText("No raw text stored for this item.")
        }
        val read = t.type != null && t.amountSen != null
        if (read) Section("What Trekk read", "Nothing is recorded until you save it.") {
            ValueRow(t.type.label, Money.format(t.amountSen))
            t.merchant?.let { ValueRow("Shop or person", it) }
        }
        if (AlertNoise.isFiltered(t)) BigButton("Bring Back to Review", icon = R.drawable.ic_undo) { ui.write("Couldn't update") { keepAlert(id) } }
        else Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            BigButton(if (read) "Check and Save" else "Convert to Transaction", icon = R.drawable.ic_check_circle) { ui.open(t) }
            BigButton("Dismiss as Noise", icon = R.drawable.ic_cancel, fill = c.card, color = c.text) { ui.write("Couldn't update") { dismissReview(id) } }
            Note("Trekk learns from this: alerts like one you dismiss stay out of Review.")
        }
    }
}

// MARK: Balance adjustment

@Composable
fun AdjustmentPage(t: Transaction) = FormPage("Balance adjustment", save = null) {
    Section {
        t.amountSen?.let { ValueRow("Change", (if (t.type == TransactionType.BALANCE_INCREASE) "+" else "-") + Money.format(it)) }
        ValueRow("Account", LocalBook.current.account(t.accountId)?.name ?: "Unknown account")
        ValueRow("Recorded", stamp(t.occurredAt))
        t.note?.let { ValueRow("Reason", it) }
    }
}

// MARK: Categories

@Composable
private fun CategoriesPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val categories = remember(book.categories) { CategoryRules.ordered(book.categories) }
    Page("Categories", actions = { IconButton({ ui.push(form = true) { CategoryForm(null) } }) { Icon(painterResource(R.drawable.ic_add), "Add category", tint = c.amber) } }) {
        if (book.categories.isEmpty()) emptyPage("No categories", R.drawable.ic_sell)
        items(categories, { it.id }) { item ->
            val linked = book.uses(item) > 0 || book.budgets.any { it.categoryId == item.id }
            SwipeDelete(item.name, { if (linked) ui.push(form = true) { MoveCategory(item) } else ui.write("Couldn't delete") { deleteCategory(item.id) } }) {
                CardRow(symbolIcon(item.symbol), item.name, iconColor = c.category(item.color), titleLines = Int.MAX_VALUE) { ui.push(form = true) { CategoryForm(item) } }
            }
        }
        if (book.categories.isNotEmpty()) item { Note("Swipe left to delete.", Modifier.padding(start = 4.dp)) }
    }
}

@Composable
private fun MoveCategory(item: Category) {
    val ui = LocalUi.current
    val book = LocalBook.current
    val targets = book.categories.filter { it.id != item.id }
    val budget = book.budgets.any { it.categoryId == item.id }
    var chosen by remember { mutableStateOf(false) }
    var to by remember { mutableStateOf<String?>(null) }
    var open by remember { mutableStateOf(false) }
    val target = book.category(to)
    val count = book.transactions.count { it.categoryId == item.id && it.status != Status.DISCARDED }
    val asking = rememberAsking()
    FormPage("Delete ${item.name}", save = null) {
        Text(if (count == 0) "Move linked items before deleting" else "Move ${plural(count, "transaction")} before deleting", style = F.title3, color = c.text)
        Column(Modifier.card(18.dp).padding(14.dp), Arrangement.spacedBy(8.dp)) {
            Note("From")
            CategoryLine(item, item.name)
            Box(Modifier.align(Alignment.CenterHorizontally).size(30.dp).clip(CircleShape).background(c.amberWash), Alignment.Center) { Icon(painterResource(R.drawable.ic_arrow_downward), null, Modifier.size(16.dp), c.controlAccent) }
            Note("To")
            Box {
                Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(c.raised).clickable(targets.isNotEmpty() || !budget, onClickLabel = "Choose destination", role = Role.DropdownList) { open = true }.padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)) { CategoryLine(target, if (chosen) "Uncategorised" else "Choose category", !chosen) }
                    Icon(painterResource(R.drawable.ic_keyboard_arrow_down), null, Modifier.size(20.dp), c.muted)
                }
                Menu(open, { open = false }, targets.map { MenuItem(it.name, symbolIcon(it.symbol)) { to = it.id; chosen = true } } + if (budget) emptyList() else listOf(MenuItem("Uncategorised", R.drawable.ic_sell) { to = null; chosen = true }))
            }
        }
        Asked(asking, Spot.CHOICE, chosen, centered = true) {}
        if (budget) Note(if (targets.isEmpty()) "Add a destination category or remove the budget in Goals." else "The category's budget will move too.")
        BigButton("Move & Delete", enabled = !ui.busy) {
            if (!chosen) asking.ask(Spot.CHOICE, "Choose a category.") else ui.save("Couldn't move category") { deleteCategory(item.id, true, to) }
        }
    }
}

@Composable
private fun CategoryLine(item: Category?, name: String, faint: Boolean = false) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
    IconBadge(item?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_sell, color = item?.let { c.category(it.color) } ?: c.financialHighlight)
    Text(item?.name ?: name, style = F.subhead.semi, color = if (faint) c.muted else c.text)
}

private val swatches = listOf(0xFF7938 to "Orange", 0x4ADE80 to "Green", 0x60A5FA to "Blue", 0xA78BFA to "Violet", 0xF472B6 to "Pink", 0xFACC15 to "Yellow", 0xFB7185 to "Rose", 0x22D3EE to "Cyan",
    0x2DD4BF to "Teal", 0xA3E635 to "Lime", 0x818CF8 to "Indigo", 0xE879F9 to "Fuchsia", 0xFDBA74 to "Peach", 0xF87171 to "Red", 0x34D399 to "Emerald", 0x94A3B8 to "Grey")

@Composable
private fun CategoryForm(item: Category?) {
    val ui = LocalUi.current
    val draft = rememberDraft("category", item?.id, item)
    var name by draft.keep("name") { item?.name.orEmpty() }
    var symbol by draft.keep("symbol") { item?.symbolName ?: "tag" }
    var color by draft.keep("color") { item?.color ?: 0xFF7938 }
    val details = draft.keepList("subcategories") { item?.choices.orEmpty().map { SubcategoryLine(it.id, it.name, it.symbol) } }
    val on = c.onSwatch
    val all = LocalBook.current.categories
    val asking = rememberAsking()
    FormPage(if (item == null) "New category" else "Edit category", onSave = {
        // A new category gets its id here, because those of its subcategories come from it.
        val category = item ?: Category(newId(), name)
        val extra = category.extra.keep(category.subcategories(details))
        val unnamed = NameRules.problem(name) ?: "That name is already used.".takeIf { all.any { it.id != item?.id && CategoryRules.categoryKey(it.name) == CategoryRules.categoryKey(name.trim()) } }
        if (unnamed != null) asking.ask(Spot.NAME, unnamed)
        else ui.save { saveCategory(item?.id, name, symbol, color, extra, category.id) }
    }) {
        Section("Name") { Asked(asking, Spot.NAME, name) { InputRow(name, "Category name") { name = it } } }
        Section("Icon") {
            FormRow(Modifier.clickable(role = Role.RadioButton) { symbol = "tag" }.semantics { selected = symbol == "tag" }) {
                Icon(painterResource(symbolIcon(CategoryRules.suggestedSymbol(name))), null, Modifier.size(22.dp), if (symbol == "tag") c.amber else c.text)
                Text("Automatic", Modifier.weight(1f), style = F.body, color = if (symbol == "tag") c.amber else c.text)
                if (symbol == "tag") Icon(painterResource(R.drawable.ic_check), null, Modifier.size(20.dp), c.amber)
            }
            Box(Modifier.padding(12.dp)) { SymbolGrid(CategoryRules.symbols, symbol, color) { symbol = it } }
        }
        Section("Colour") {
            Column(Modifier.padding(8.dp, 10.dp)) { for (line in swatches.chunked(8)) Row(Modifier.fillMaxWidth()) {
                for ((hex, label) in line) Box(Modifier.weight(1f).height(44.dp).clip(CircleShape).clickable(role = Role.RadioButton) { color = hex }.semantics { selected = color == hex; contentDescription = label }, Alignment.Center) {
                    Box(Modifier.size(30.dp).clip(CircleShape).background(Color(0xFF000000 or hex.toLong())), Alignment.Center) { if (color == hex) Icon(painterResource(R.drawable.ic_check), null, Modifier.size(18.dp), on) }
                }
            } }
        }
        Section("Subcategories", if (details.isEmpty()) "Such as Fuel and Parking under Transport." else "A new name also changes the entries using it. Entries keep a removed one.") {
            details.forEachIndexed { i, line ->
                val automatic = CategoryRules.detailSymbol(line.name) ?: if (symbol == "tag") CategoryRules.suggestedSymbol(name) else symbol
                RemovableRow(line.name.ifEmpty { "subcategory" }, { details.removeAt(i) }) {
                    Box(Modifier.size(32.dp).clip(CircleShape).background(c.raised).clickable(role = Role.Button) {
                        ui.push(form = true) { SubcategoryIcons(line.name, line.symbol, automatic, color) { details[i] = details[i].copy(symbol = it); ui.back() } }
                    }.semantics { contentDescription = "Icon for ${line.name.ifEmpty { "subcategory" }}" }, Alignment.Center) { Icon(painterResource(symbolIcon(line.symbol ?: automatic)), null, Modifier.size(20.dp), c.category(color)) }
                    Input(line.name, "Subcategory name", Modifier.weight(1f)) { details[i] = line.copy(name = it) }
                }
            }
            ActionRow("Add subcategory", icon = R.drawable.ic_add) { details += SubcategoryLine(null, "") }
        }
    }
}

/** A form row with a button that takes it away. */
@Composable
fun RemovableRow(name: String, onRemove: () -> Unit, content: @Composable RowScope.() -> Unit) = FormRow {
    Icon(painterResource(R.drawable.ic_do_not_disturb_on), "Remove $name", Modifier.size(24.dp).clip(CircleShape).clickable(role = Role.Button, onClick = onRemove), c.error)
    content()
}

// MARK: Smart Automation

private data class Installed(val packageName: String, val label: String, val known: Boolean)

private fun launcherApps(context: Context): List<Installed> {
    val pm = context.packageManager
    return pm.queryIntentActivities(Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER), 0)
        .map { it.activityInfo.applicationInfo }.filter { it.packageName != context.packageName }.distinctBy { it.packageName }
        .map { app -> app.loadLabel(pm).toString().let { Installed(app.packageName, it, Provider.fromAppName(it) != null || FuelHold.isSetel(it)) } }
        .sortedWith(compareBy({ !it.known }, { it.label.lowercase() }))
}

/** What the Shortcuts automations are on iPhone: Trekk reads the bank apps' own alerts. */
@Composable
fun AutomationPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val context = LocalContext.current
    var allowed by remember { mutableStateOf(BankListener.isAllowed(context)) }
    LaunchedEffect(Unit) { while (true) { allowed = BankListener.isAllowed(context); delay(1000) } } // the switch lives in Settings
    val askNotify = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {}
    val installed by produceState(emptyList<Installed>()) { value = withContext(Dispatchers.IO) { launcherApps(context) } }
    var showAll by remember { mutableStateOf(false) }
    var picking by remember { mutableStateOf<Installed?>(null) }
    fun open(vararg intents: Intent) { for (intent in intents) try { return context.startActivity(intent) } catch (_: ActivityNotFoundException) {} catch (_: SecurityException) {} }
    val appInfo = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))

    Page("Smart Automation") {
        item {
            Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
                Icon(painterResource(R.drawable.ic_notifications_active), null, Modifier.size(52.dp), c.controlAccent)
                Text("Notification Logging", style = F.title2.bold, color = c.text)
                Text("Automatically log expenses when you get payment notifications from your bank apps.", style = F.subhead, color = c.muted, textAlign = TextAlign.Center)
            }
        }
        item {
            Step(1, if (allowed) "Notification access is on" else "Allow notification access", "Trekk only logs alerts from the apps you link below. It tells you when a bank app you have an account for isn't linked. Verification codes are thrown away. Nothing leaves this phone unless you sign in.", allowed) {
                BigButton(if (allowed) "Open Settings" else "Allow", fill = if (allowed) c.raised else c.actionFill, color = if (allowed) c.text else c.onAction) {
                    if (Build.VERSION.SDK_INT >= 33) askNotify.launch(Manifest.permission.POST_NOTIFICATIONS)
                    open(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                }
                if (!allowed) {
                    Note("Switch greyed out? Open Trekk's app info, tap ⋮ and choose Allow restricted settings, then try again.")
                    TextButton({ open(appInfo) }) { Text("Open app info", style = F.subhead.semi, color = c.amber) }
                }
            }
        }
        item {
            Step(2, "Link your bank apps", "Payments are logged from the moment you link an app. Link every app you move money between, so transfers pair up. Link Setel too, to the account of the card it charges, so fuel shows the final price instead of the amount on hold.", book.apps.isNotEmpty()) {
                if (book.payable.isEmpty()) BigButton("Add an account first") { ui.push(form = true) { AccountForm() } }
                else {
                    val linked = book.apps.map { it.packageName }.toSet()
                    for (app in book.apps) Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f).clickable(onClickLabel = "Change account") { picking = Installed(app.packageName, app.label, true) }.padding(vertical = 6.dp)) {
                            Text("${app.label} → ${book.account(app.accountId)?.name ?: "Unknown account"}", style = F.subhead.semi, color = c.text)
                            Note(app.lastAlertAt?.let { "Last alert ${stamp(it)}" } ?: "No alerts yet")
                        }
                        TextButton({ Unlinked.neverAsk(context, app.packageName); ui.write { unlinkApp(app.packageName) } }) { Text("Unlink", style = F.subhead, color = c.muted) }
                    }
                    for (app in installed) if (app.packageName !in linked && (app.known || showAll)) Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable { picking = app }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                        Icon(painterResource(R.drawable.ic_add_circle), null, Modifier.size(20.dp), c.amber)
                        Text("Link ${app.label}", style = F.subhead.semi, color = c.amber)
                    }
                    if (!showAll) TextButton({ showAll = true }) { Text("Show all apps", style = F.subhead, color = c.muted) }
                }
            }
        }
        item {
            Step(3, "Keep it running", "Phones like Xiaomi stop background apps to save power. Turn on Autostart for Trekk and set its battery saver to No restrictions, or payments may stop being logged.") {
                val xiaomi = remember { Intent().setClassName("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity") }
                if (Build.MANUFACTURER.equals("Xiaomi", true)) BigButton("Autostart Settings", fill = c.raised, color = c.text) { open(xiaomi, appInfo) }
                BigButton("Battery Settings", icon = R.drawable.ic_battery_full, fill = c.raised, color = c.text) { open(appInfo) }
            }
        }
        item { AiStatus() }
    }
    picking?.let { app ->
        AlertDialog({ picking = null }, { TextButton({ picking = null }) { Text("Cancel", color = c.muted) } }, title = { Text("Log ${app.label} to", style = F.title3) }, containerColor = c.card, text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                for (account in book.payable) TextButton({
                    picking = null
                    val since = Unlinked.since(context, app.packageName)?.takeIf { it != Unlinked.never }
                    ui.write(then = { _: Unit -> Unlinked.linked(context, app.packageName) }) { linkApp(app.packageName, app.label, account.id, since ?: now) }
                }, Modifier.fillMaxWidth()) { Text(account.name, style = F.body, color = c.amber) }
            }
        })
    }
}

/** The phone's own model: whether it is there, and the download when it isn't yet. */
@Composable
private fun AiStatus() {
    val scope = rememberCoroutineScope()
    val status by LocalAi.status.collectAsState()
    LaunchedEffect(Unit) { LocalAi.check() }
    Section("On-device AI", "Sorts shops Trekk doesn't know and reads alerts in a new wording, which wait in Review until you confirm them. It runs on this phone while Trekk is open. Your data isn't sent anywhere.") {
        when (status) {
            LocalAi.Status.CHECKING -> FormText("Checking…")
            LocalAi.Status.UNAVAILABLE -> FormText("This phone doesn't offer Gemini Nano right now. Trekk uses your past choices and its shop list instead.")
            LocalAi.Status.DOWNLOADABLE -> ActionRow("Download the model", icon = R.drawable.ic_arrow_circle_down) { scope.launch { LocalAi.download() } }
            LocalAi.Status.DOWNLOADING -> FormText("Downloading. Android finishes this in the background.")
            LocalAi.Status.READY -> ValueRow("Gemini Nano", "Ready")
        }
    }
}

@Composable
private fun Step(number: Int, title: String, text: String, done: Boolean = false, content: @Composable ColumnScope.() -> Unit) = Row(Modifier.card().padding(16.dp), Arrangement.spacedBy(14.dp)) {
    Box(Modifier.size(32.dp).clip(CircleShape).background(c.amberWash), Alignment.Center) {
        if (done) Icon(painterResource(R.drawable.ic_check), "Done", Modifier.size(18.dp), c.income) else Text("$number", style = F.headline, color = c.amber)
    }
    Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) { Text(title, style = F.headline, color = c.text); Text(text, style = F.subhead, color = c.muted); content() }
}

private val Accent.hueName get() = if (choice.startsWith("hue:")) "Custom colour" else choice

@Composable
private fun AccentPage() {
    val context = LocalContext.current
    var saved by LocalAccent.current
    var alternate by remember { mutableStateOf(false) }
    var draft by remember { mutableStateOf<Float?>(null) }
    val hue = draft ?: (if (saved.hue < 0) 48f else saved.hue.toFloat())
    val sample = remember(saved, draft) { draft?.let { Accent("hue:${it.toInt()}") } ?: saved }
    val dark = c.dark != alternate
    val strong = c.strong
    val appAppearance = c.dark
    val current = remember(appAppearance, strong, sample) { Palette(appAppearance, strong, sample) }
    val preview = remember(dark, strong, sample) { Palette(dark, strong, sample) }
    val options = remember(appAppearance) { Accent.presets.keys.map { Palette(dark = appAppearance, accent = Accent(it)) } }
    fun applyAccent(value: Accent) {
        draft = null
        if (value.choice == saved.choice) return
        saved = value
        context.getSharedPreferences("trekk", Context.MODE_PRIVATE).edit().putString(Accent.key, value.choice).apply()
        SpendingWidget.update(context)
    }
    Page("Accent colour", gap = 16.dp) {
        item {
            Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(preview.card).padding(16.dp),
                Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
                TextButton({ alternate = !alternate }) {
                    Icon(painterResource(if (dark) R.drawable.ic_sun else R.drawable.ic_moon), null, Modifier.size(18.dp), preview.amber)
                    Spacer(Modifier.width(8.dp))
                    Text(if (dark) "Preview light mode" else "Preview dark mode", color = preview.amber, style = F.subhead.semi)
                }
                LinearProgressIndicator(progress = { 0.65f }, modifier = Modifier.fillMaxWidth().clearAndSetSemantics {},
                    color = preview.controlAccent, trackColor = preview.raised)
                BigButton("Reset to default", fill = preview.actionFill, color = preview.onAction) { applyAccent(options.first().accent) }
            }
        }
        item {
            Column(Modifier.fillMaxWidth().card(22.dp).padding(14.dp)) {
                for (option in options) {
                    val chosen = sample.choice == option.accent.choice
                    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(role = Role.RadioButton) { applyAccent(option.accent) }
                        .semantics { selected = chosen }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Box(Modifier.size(24.dp).background(option.controlAccent, CircleShape))
                        Text(option.accent.choice, Modifier.weight(1f), style = F.body, color = c.text)
                        if (chosen) Icon(painterResource(R.drawable.ic_check), null, Modifier.size(20.dp), option.amber)
                    }
                }
                Row(Modifier.heightIn(min = 48.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Box(Modifier.size(24.dp).background(current.controlAccent, CircleShape))
                    Text("Custom colour", Modifier.weight(1f), style = F.body, color = c.text)
                    if (sample.choice.startsWith("hue:")) Icon(painterResource(R.drawable.ic_check), null, Modifier.size(20.dp), c.amber)
                }
                Slider(hue, { draft = it }, Modifier.semantics { contentDescription = "Custom colour"; stateDescription = "${hue.toInt()} degrees" },
                    valueRange = 0f..359f, colors = SliderDefaults.colors(thumbColor = current.amber, activeTrackColor = current.controlAccent), onValueChangeFinished = { draft?.let { applyAccent(Accent("hue:${it.toInt()}")) } })
            }
        }
    }
}
