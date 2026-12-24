package com.amiryzat.trekk.ui

import kotlinx.coroutines.CoroutineStart
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.AnimationVector1D
import androidx.compose.animation.core.Animatable
import android.Manifest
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
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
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
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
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

@Composable
fun MoreTab(dark: Boolean, setDark: (Boolean) -> Unit) {
    val ui = LocalUi.current
    val cloud by Sync.get(LocalContext.current).state.collectAsState()
    TabList(gap = 10.dp) {
        item { TabTitle("More") }
        item {
            val profile = LocalBook.current.profile
            Row(Modifier.card().fillMaxWidth().clickable { ui.push { ProfilePage() } }.padding(14.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Avatar(profile, 48.dp)
                Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                    Text(profile?.username ?: "Profile", style = F.headline, color = c.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(cloud.email ?: "Add your name and picture", style = F.caption, color = c.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Icon(painterResource(R.drawable.ic_chevron_right), null, Modifier.size(20.dp), c.muted)
            }
        }
        item {
            CardRow(R.drawable.ic_contrast, "Appearance", if (dark) "Dark" else "Light", Modifier.semantics { onClick(if (dark) "Switch to Light" else "Switch to Dark", null) }) { setDark(!dark) }
        }
        item { CardRow(R.drawable.ic_cloud_sync, "Backup & Sync", cloud.email ?: "Optional Google login") { ui.push { CloudPage() } } }
        item { CardRow(R.drawable.ic_csv, "CSV Import & Export", "Wallet-compatible transactions") { ui.push { CsvPage() } } }
        item { CardRow(R.drawable.ic_document_scanner, "Scan Receipt", "Camera or receipt image") { ui.push { ReceiptPage() } } }
        item { CardRow(R.drawable.ic_warning, "Review Inbox", "Unrecognised notifications", highlighted = true) { ui.push { ReviewPage() } } }
        item { CardRow(R.drawable.ic_account_balance, "Accounts", "Manage your accounts") { ui.push { AccountsPage() } } }
        item { CardRow(R.drawable.ic_sell, "Categories", "Manage icons and colours") { ui.push { CategoriesPage() } } }
        item { CardRow(R.drawable.ic_calendar_clock, "Bills & Debt", "Monthly checklist, PayLater and instalments") { ui.push { BillsPage() } } }
        item { CardRow(R.drawable.ic_autorenew, "Recurring", "Salary, subscriptions and bills") { ui.push { RecurringPage() } } }
        item { CardRow(R.drawable.ic_bolt, "Smart Automation", "Log payments from bank notifications", highlighted = true) { ui.push { AutomationPage() } } }
        group("Everyday")
        item { CardRow(R.drawable.ic_list_alt, "Templates", "Save time on repeat entries") { ui.push { TemplatesPage() } } }
        item { CardRow(R.drawable.ic_description, "Statement Import", "A bank's PDF or screenshot") { ui.push { StatementImportPage() } } }
        item { CardRow(R.drawable.ic_shopping_cart, "Item Prices", "What you paid for things before") { ui.push { ItemPricesPage() } } }
        group("Planning")
        item { CardRow(R.drawable.ic_percent, "Money Plan", "Needs, wants and savings") { ui.push { MoneyPlanPage() } } }
        item { CardRow(R.drawable.ic_flight, "Trips", "One trip's spending in one place") { ui.push { TripsPage() } } }
        item { CardRow(R.drawable.ic_notifications, "Reminders", "Dates you don't want to miss") { ui.push { RemindersPage() } } }
        group("People")
        item { CardRow(R.drawable.ic_swap_horiz, "Who Owes Who", "Money lent and borrowed") { ui.push { PeoplePage() } } }
        item { CardRow(R.drawable.ic_restaurant, "Bill Split", "Share a bill with friends") { ui.push { BillSplitPage() } } }
        group("Insights")
        item { CardRow(R.drawable.ic_show_chart, "Reports", "Any week, month or year") { ui.push { ReportsPage() } } }
        item { CardRow(R.drawable.ic_lightbulb, "Monthly Report", "How last month went, and your health score") { ui.push { MonthlyReportPage() } } }
        item { CardRow(R.drawable.ic_balance, "Net Worth", "What you own minus what you owe") { ui.push { NetWorthPage() } } }
        group("Security")
        item { CardRow(R.drawable.ic_verified, "App Lock", "Fingerprint or face when Trekk opens") { ui.push { AppLockPage() } } }
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.group(title: String) = item { Text(title, Modifier.padding(start = 4.dp, top = 12.dp).semantics { heading() }, style = F.headline, color = c.text) }

// MARK: Backup & Sync

@Composable
private fun CloudPage() = Page("Backup & Sync") {
    item {
        val context = LocalContext.current
        val sync = Sync.get(context)
        val state by sync.state.collectAsState()
        var deleting by remember { mutableStateOf(false) }
        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
            val email = state.email
            if (email == null) Section(footer = "Everything in Trekk is uploaded to your account: transactions, balances and the text of bank alerts in Review. Verification codes are never saved. If an account has the same name on two phones, it becomes one, so check your balances after the first sync.") {
                FormText("Back up Trekk and see the same data on all your phones. It's optional: Trekk works the same without an account.")
                Box(Modifier.padding(16.dp)) {
                    BigButton(if (state.busy) "Please wait…" else "Continue with Google", enabled = !state.busy) { sync.openGoogle(context) }
                }
                EmailLogin()
            } else {
                Section("Account") {
                    FormText(email, c.text, F.body)
                    ValueRow("Last synced", state.lastSynced?.let { stamp(it) } ?: "Not yet")
                    ActionRow(if (state.busy) "Syncing…" else "Sync now", icon = R.drawable.ic_cloud_sync, enabled = !state.busy, onClick = sync::now)
                }
                Section(footer = "Logging out keeps your data on this phone and stops syncing. Deleting your account removes everything Trekk stored online; the data on this phone stays.") {
                    ActionRow("Log Out", onClick = sync::logOut)
                    ActionRow("Delete Account and Cloud Data", c.error) { deleting = true }
                }
            }
            state.error?.let { Note(it, Modifier.padding(horizontal = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }, c.error) }
            if (state.refused > 0) Note("${plural(state.refused, "item")} couldn't be uploaded. They're safe on this phone.", Modifier.padding(horizontal = 16.dp), c.error)
        }
        if (deleting) Ask("Delete your account and cloud data?", "This can't be undone. Your other phones stop syncing but keep the data they have.", "Delete", close = { deleting = false }, action = sync::deleteAccount)
        state.switching?.let { other ->
            AlertDialog(sync::cancelSwitch, { TextButton(sync::confirmSwitch) { Text("Replace", style = F.subhead.semi, color = c.error) } }, dismissButton = { TextButton(sync::cancelSwitch) { Text("Cancel", color = c.muted) } },
                containerColor = c.card, title = { Text("Replace the data on this phone?", style = F.title3) },
                text = { Text("This phone holds another account's data. Continuing as ${other.email} removes it from this phone. Its cloud copy stays." +
                    if (state.unsaved == 0) "" else " ${state.unsaved} change${if (state.unsaved == 1) " hasn't" else "s haven't"} been uploaded and would be lost.", style = F.subhead, color = c.muted) })
        }
    }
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
                    ActionRow(if (reading) "Reading CSV…" else "Choose Wallet CSV", icon = R.drawable.ic_csv, enabled = !reading && !ui.busy) { open.launch(arrayOf("text/*", "application/csv", "application/vnd.ms-excel", "application/octet-stream")) }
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
                    FormText("Existing account and category names are matched automatically, and a bank's name goes to your account at that bank. Missing accounts start at RM0.00. Wallet category names, notes and labels are preserved. Payments from before you last set an account's balance don't change that balance.", style = F.footnote)
                    FormText("Matching account, timestamp, type, amount, note and payee are treated as duplicates, including identical rows in this file. Review overlapping bank or manual records before importing.", style = F.footnote)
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
                if (reading) FormRow { CircularProgressIndicator(Modifier.size(20.dp), c.controlAccent, 2.dp); Text("Reading receipt…", style = F.subhead, color = c.muted) }
                if (LocalBook.current.accounts.isEmpty()) FormText("Add an account before saving your scanned expense.")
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
    Page("Review Inbox", actions = { MenuButton(R.drawable.ic_more_vert, "More options", listOf(MenuItem("Export for Claude", R.drawable.ic_ios_share) { export("trekk-review-log.jsonl") })) }) {
        if (items.isEmpty()) item { Empty("No items to review", R.drawable.ic_check_circle, "Unrecognised notifications will appear here.") }
        items(items, { it.id }) { t ->
            CardRow(R.drawable.ic_warning, t.reviewReason ?: "Needs review", listOfNotNull(book.account(t.accountId)?.name, stamp(t.createdAt)).joinToString(" · "), highlighted = true) { ui.push(form = true) { ReviewItem(t.id) } }
        }
    }
}

/** What the parsers made of every alert, for writing better ones. The only export that holds alert text. */
private fun reviewLog(book: Book) = book.transactions.filter { it.rawText != null }.joinToString("\n") { t ->
    JSONObject().put("raw_text", t.rawText).put("status", t.status.wire).put("account_id", t.accountId).put("type", t.type?.wire).put("amount_sen", t.amountSen?.toString())
        .put("merchant", t.merchant).put("payment_method", t.method?.wire).put("review_reason", t.reviewReason).put("created_at", time(t.createdAt)).toString()
}

@Composable
private fun ReviewItem(id: String) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val open = book[Kinds.transactions][id]?.takeIf { it.status == Status.NEEDS_REVIEW }
    val t = lastKnown(open) ?: return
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
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            BigButton(if (read) "Check and Save" else "Convert to Transaction", icon = R.drawable.ic_check_circle) { ui.open(t) }
            BigButton("Dismiss as Noise", icon = R.drawable.ic_cancel, fill = c.card, color = c.text) { ui.write("Couldn't update") { dismissReview(id) } }
        }
    }
}

// MARK: Accounts

@Composable
fun AccountsPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    var moving by remember { mutableStateOf<Account?>(null) }
    var arranging by remember { mutableStateOf(false) }
    Page("Accounts", actions = {
        if (book.accounts.size > 1) IconButton({ arranging = !arranging }) { Icon(painterResource(if (arranging) R.drawable.ic_check else R.drawable.ic_swap_vert), if (arranging) "Done" else "Rearrange accounts", tint = c.amber) }
        IconButton({ ui.push(form = true) { AccountForm() } }) { Icon(painterResource(R.drawable.ic_add), "Add account", tint = c.amber) } }) {
        if (book.accounts.isEmpty()) item { Empty("No accounts", R.drawable.ic_account_balance, "Tap + to add your first account.") }
        if (arranging) item { ArrangeAccounts() } else items(book.accounts, { it.id }) { a ->
            val used = book.uses(a) > 0
            SwipeDelete(a.name, { if (used) moving = a else ui.write("Couldn't delete") { deleteAccount(a.id) } }, if (used) null else "This account will be permanently removed.") {
                CardRow(a.provider.icon, a.name, "${a.provider.label} · ${Money.format(book.balances[a.id] ?: 0)}") { ui.push(form = true) { AccountEdit(a.id) } }
            }
        }
        if (book.accounts.isNotEmpty()) item { Note(if (arranging) "Hold an account and drag it. Home shows your cards in this order." else "Swipe left to delete.", Modifier.padding(start = 4.dp)) }
    }
    moving?.let { a ->
        AlertDialog({ moving = null }, { TextButton({ moving = null }) { Text("Cancel", color = c.muted) } }, containerColor = c.card, title = { Text("${a.name} is used by ${plural(book.uses(a), "record")}", style = F.title3) }, text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                val targets = book.accounts.filter { it.id != a.id }
                if (targets.isEmpty()) Text("Add another account first, then move the transactions to it.", style = F.subhead)
                for (to in targets) TextButton({ moving = null; ui.write("Couldn't delete") { deleteAccount(a.id, to.id) } }) { Text("Move them to ${to.name} and delete", style = F.subhead, color = c.error) }
            }
        })
    }
}

/** Hold and drag. ponytail: no scrolling by itself at the edges; lift and drag again on a very long list. */
@Composable
private fun ArrangeAccounts() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val haptic = LocalHapticFeedback.current
    var ids by remember(book) { mutableStateOf(book.accounts.map { it.id }) }
    val scope = rememberCoroutineScope()
    var held by remember { mutableStateOf<String?>(null) }
    var offset by remember { mutableFloatStateOf(0f) }
    val slides = remember { mutableStateMapOf<String, Animatable<Float, AnimationVector1D>>() } // rows gliding to their place
    var step by remember { mutableFloatStateOf(1f) } // one row and its gap
    val gap = with(LocalDensity.current) { 10.dp.toPx() }
    fun glide(id: String, from: Float) {
        val slide = slides.getOrPut(id) { Animatable(0f) }
        scope.launch(start = CoroutineStart.UNDISPATCHED) { slide.snapTo(slide.value + from); slide.animateTo(0f, spring(dampingRatio = 1f, stiffness = 400f)) }
    }
    fun move(id: String, by: Int): Boolean {
        val from = ids.indexOf(id); val to = from + by
        if (from < 0 || to !in ids.indices) return false
        glide(ids[to], by * step)
        ids = ids.toMutableList().apply { add(to, removeAt(from)) }
        return true
    }
    fun save() { if (ids != book.accounts.map { it.id }) ui.write("Couldn't save") { arrangeAccounts(ids) } }
    fun drop() { held?.let { glide(it, offset) }; held = null; save() }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        for (a in ids.mapNotNull(book::account)) key(a.id) {
            val id = a.id
            Box(Modifier.zIndex(if (held == id) 1f else 0f).graphicsLayer { translationY = if (held == id) offset else slides[id]?.value ?: 0f }.onSizeChanged { step = it.height + gap }
                .semantics { customActions = listOf(CustomAccessibilityAction("Move up") { move(id, -1).also { save() } }, CustomAccessibilityAction("Move down") { move(id, 1).also { save() } }) }
                .pointerInput(id, book) {
                    detectDragGesturesAfterLongPress({ held = id; offset = slides[id]?.value ?: 0f; haptic.performHapticFeedback(HapticFeedbackType.LongPress) }, ::drop, ::drop) { change, by ->
                        change.consume()
                        offset += by.y
                        while (offset > step / 2 && move(id, 1)) offset -= step
                        while (offset < -step / 2 && move(id, -1)) offset += step
                    }
                }) {
                CardRow(a.provider.icon, a.name, "${a.provider.label} · ${Money.format(book.balances[a.id] ?: 0)}")
                Icon(painterResource(R.drawable.ic_swap_vert), null, Modifier.align(Alignment.CenterEnd).padding(end = 16.dp).size(20.dp), c.muted)
            }
        }
    }
}

@Composable
fun AccountForm() {
    val ui = LocalUi.current
    var name by remember { mutableStateOf("") }
    var provider by remember { mutableStateOf(Provider.CASH) }
    var balance by remember { mutableStateOf("") }
    var extra by remember { mutableStateOf(AccountExtra()) }
    FormPage("New account", onSave = {
        val sen = if (balance.isBlank()) 0 else Money.parseBalance(balance)
        if (sen == null) ui.problem = "Couldn't save" to "Invalid balance amount." else ui.save { createAccount(name, provider, sen, extra) }
    }) {
        Section(footer = "Current balance. It can be negative, for example for a credit card.") {
            InputRow(name, "Name") { name = it }
            Picker("Provider", Provider.entries, provider, { it.label }) { provider = it }
            MoneyRow(balance, "Balance", negative = true) { balance = it }
        }
        AccountExtras(extra) { extra = it }
    }
}

@Composable
private fun AccountExtras(extra: AccountExtra, onChange: (AccountExtra) -> Unit) = Section(footer = "Switch it off for money that isn't yours, such as a child's savings.") {
    SwitchRow("Count in Net Worth", extra.leftOutOfNetWorth != true) { onChange(extra.copy(leftOutOfNetWorth = if (it) null else true)) }
    InputRow(extra.note.orEmpty(), "Note (optional)", 4) { onChange(extra.copy(note = it.ifEmpty { null })) }
}

@Composable
private fun AccountEdit(id: String) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val book = LocalBook.current
    val account = lastKnown(book.account(id)) ?: return
    LaunchedEffect(book.account(id) == null) { if (book.account(id) == null) ui.close(screen) }
    var name by remember { mutableStateOf(account.name) }
    var provider by remember { mutableStateOf(account.provider) }
    var extra by remember { mutableStateOf(account.extra) }
    val balance = book.balances[id] ?: 0
    // Only these two details: the rest, such as its place on Home, may have changed since.
    FormPage("Edit account", onSave = { ui.save { updateAccount(id, name, provider, this.book.account(id)?.extra?.copy(leftOutOfNetWorth = extra.leftOutOfNetWorth, note = extra.note)) } }) {
        Section("Current balance", "Opening balance plus transactions recorded after it was set.") { Box(Modifier.padding(16.dp, 14.dp)) { Fit(Money.format(balance), F.largeTitle, c.text) } }
        Section("Account details") {
            InputRow(name, "Name") { name = it }
            Picker("Provider", Provider.entries, provider, { it.label }) { provider = it }
        }
        AccountExtras(extra) { extra = it }
        Section("Balance", "Changing the opening balance makes it the current balance right now; earlier history is kept but no longer counted. A recorded adjustment adds a dated entry to transaction history.") {
            ValueRow("Opening balance", Money.format(account.startingSen))
            ActionRow("Change Opening Balance") { ui.push(form = true) { OpeningForm(account) } }
            ActionRow("Adjust Balance With Record") { ui.push(form = true) { AdjustForm(account, balance) } }
        }
    }
}

private const val badAmount = "Use digits with an optional decimal point, like 12.50."

@Composable
private fun OpeningForm(account: Account) {
    val ui = LocalUi.current
    var amount by remember { mutableStateOf(Money.plain(account.startingSen)) }
    FormPage("Change opening balance", onSave = {
        val sen = Money.parseBalance(amount)
        if (sen == null) ui.problem = "Couldn't save" to badAmount else ui.save { setOpeningBalance(account.id, sen) }
    }) { Section("Opening balance", "This changes the baseline for the account. It does not add a transaction.") { MoneyRow(amount, negative = true) { amount = it } } }
}

@Composable
private fun AdjustForm(account: Account, balance: Long) {
    val ui = LocalUi.current
    var target by remember { mutableStateOf(Money.plain(balance)) }
    var reason by remember { mutableStateOf("") }
    val sen = Money.parseBalance(target)
    FormPage("Adjust balance", onSave = { if (sen == null) ui.problem = "Couldn't save" to badAmount else ui.save { adjustBalance(account.id, sen, reason) } }) {
        Section("Balance change") {
            ValueRow("Current balance", Money.format(balance))
            MoneyRow(target, "New balance", negative = true) { target = it }
            if (sen != null) ValueRow("Recorded change", (if (sen > balance) "+" else "") + Money.format(sen - balance))
        }
        Section("Note", "The change and date appear in transaction history, with your note if you add one. Spending and income totals are unaffected.") { InputRow(reason, "Reason (optional)", 4) { reason = it } }
    }
}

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
    Page("Categories", actions = { IconButton({ ui.push(form = true) { CategoryForm(null) } }) { Icon(painterResource(R.drawable.ic_add), "Add category", tint = c.amber) } }) {
        if (book.categories.isEmpty()) item { Empty("No categories", R.drawable.ic_sell, "Tap + to add one.") }
        items(book.categories, { it.id }) { item ->
            val linked = book.uses(item) > 0 || book.budgets.any { it.categoryId == item.id }
            SwipeDelete(item.name, { if (linked) ui.push(form = true) { MoveCategory(item) } else ui.write("Couldn't delete") { deleteCategory(item.id) } }, if (linked) null else "This category will be permanently removed.") {
                CardRow(symbolIcon(item.symbol), item.name, item.extra.details?.joinToString(), iconColor = c.category(item.colorHex)) { ui.push(form = true) { CategoryForm(item) } }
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
        if (budget) Note(if (targets.isEmpty()) "Add a destination category or remove the budget in Goals." else "The category's budget will move too.")
        BigButton("Move & Delete", enabled = chosen && !ui.busy) { ui.save("Couldn't move category") { deleteCategory(item.id, true, to) } }
    }
}

@Composable
private fun CategoryLine(item: Category?, name: String, faint: Boolean = false) = Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
    IconBadge(item?.let { symbolIcon(it.symbol) } ?: R.drawable.ic_sell, color = item?.let { c.category(it.colorHex) } ?: c.accentIcon)
    Text(item?.name ?: name, style = F.subhead.semi, color = if (faint) c.muted else c.text)
}

private val swatches = listOf(0xFF7938 to "Orange", 0x4ADE80 to "Green", 0x60A5FA to "Blue", 0xA78BFA to "Violet", 0xF472B6 to "Pink", 0xFACC15 to "Yellow", 0xFB7185 to "Rose", 0x22D3EE to "Cyan")

@Composable
private fun CategoryForm(item: Category?) {
    val ui = LocalUi.current
    var name by remember { mutableStateOf(item?.name.orEmpty()) }
    var symbol by remember { mutableStateOf(item?.symbolName ?: "tag") }
    var color by remember { mutableIntStateOf(item?.colorHex ?: 0xFF7938) }
    // The saved name, or null for a new one, with the name as typed.
    val details = remember { mutableStateListOf(*item?.extra?.details.orEmpty().map { it as String? to it }.toTypedArray()) }
    var need by remember { mutableStateOf(item?.extra?.isNeed) }
    val on = if (c.dark) Color.White else Color(0xFF17171C)
    FormPage(if (item == null) "New category" else "Edit category", onSave = {
        val lines = details.map { it.first to it.second.trim() }.filter { it.second.isNotEmpty() }
        val extra = (item?.extra ?: CategoryExtra()).copy(details = lines.map { it.second }.distinct().ifEmpty { null }, isNeed = need)
        val renamed = lines.mapNotNull { (old, new) -> old?.takeIf { it != new }?.let { it to new } }.toMap()
        ui.save { saveCategory(item?.id, name, symbol, color, extra, renamed) }
    }) {
        Section("Name") { InputRow(name, "Category name") { name = it } }
        Section("Icon") {
            FormRow(Modifier.clickable(role = Role.RadioButton) { symbol = "tag" }.semantics { selected = symbol == "tag" }) {
                Icon(painterResource(symbolIcon(CategoryRules.suggestedSymbol(name))), null, Modifier.size(22.dp), if (symbol == "tag") c.amber else c.text)
                Text("Automatic", Modifier.weight(1f), style = F.body, color = if (symbol == "tag") c.amber else c.text)
                if (symbol == "tag") Icon(painterResource(R.drawable.ic_check), null, Modifier.size(20.dp), c.amber)
            }
            Column(Modifier.padding(12.dp), Arrangement.spacedBy(10.dp)) {
                for (row in CategoryRules.symbols.chunked(6)) Row {
                    for (choice in row) Box(Modifier.weight(1f), Alignment.Center) {
                        Box(Modifier.size(44.dp).clip(CircleShape).background(if (symbol == choice) Color(0xFF000000 or color.toLong()) else c.raised).clickable(role = Role.RadioButton) { symbol = choice }
                            .semantics { selected = symbol == choice; contentDescription = symbolLabel(choice) }, Alignment.Center) { Icon(painterResource(symbolIcon(choice)), null, Modifier.size(22.dp), if (symbol == choice) on else c.muted) }
                    }
                    repeat(6 - row.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
        Section("Colour") {
            Row(Modifier.fillMaxWidth().padding(8.dp, 10.dp)) {
                for ((hex, label) in swatches) Box(Modifier.weight(1f).height(44.dp).clip(CircleShape).clickable(role = Role.RadioButton) { color = hex }.semantics { selected = color == hex; contentDescription = label }, Alignment.Center) {
                    Box(Modifier.size(30.dp).clip(CircleShape).background(Color(0xFF000000 or hex.toLong())), Alignment.Center) { if (color == hex) Icon(painterResource(R.drawable.ic_check), null, Modifier.size(18.dp), on) }
                }
            }
        }
        Section("Subcategories", if (details.isEmpty()) "Such as Fuel and Parking under Transport." else "A new name also changes the entries using it. Entries keep a removed one.") {
            details.forEachIndexed { i, (old, text) ->
                RemovableRow(text.ifEmpty { "subcategory" }, { details.removeAt(i) }) { Input(text, "Subcategory name", Modifier.weight(1f)) { details[i] = old to it } }
            }
            ActionRow("Add subcategory", icon = R.drawable.ic_add) { details += null to "" }
        }
        Section("Need or want", "Used by Money Plan.") { SegmentRow(listOf(null, true, false), need, { when (it) { null -> "Not set"; true -> "Need"; false -> "Want" } }) { need = it } }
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
            Step(1, if (allowed) "Notification access is on" else "Allow notification access", "Trekk only logs alerts from the apps you link below. It tells you when a bank app you have an account for isn't linked. Verification codes are thrown away. Nothing leaves this phone unless you log in under Backup & Sync.", allowed) {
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
