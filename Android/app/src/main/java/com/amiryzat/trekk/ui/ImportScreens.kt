package com.amiryzat.trekk.ui

import androidx.compose.foundation.lazy.rememberLazyListState
import android.content.Context
import android.graphics.Bitmap
import android.graphics.pdf.LoadParams
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import com.google.mlkit.vision.common.InputImage
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException

private class LockedPdf : Exception()

/** One line per row of the page, and a form feed between pages. Android can only open a password from version 15. */
private suspend fun pdfText(context: Context, uri: Uri, password: String?): String = withContext(Dispatchers.IO) {
    // The renderer needs a file it can jump around in. The copy is deleted once it is read.
    val file = File(context.cacheDir, "statement.pdf")
    try {
        (context.contentResolver.openInputStream(uri) ?: throw IOException()).use { from -> file.outputStream().use { from.copyTo(it) } }
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { source ->
            val pdf = try {
                if (password != null && Build.VERSION.SDK_INT >= 35) PdfRenderer(source, LoadParams.Builder().setPassword(password).build()) else PdfRenderer(source)
            } catch (_: SecurityException) { throw LockedPdf() }
            pdf.use {
                (0 until it.pageCount).map { number ->
                    it.openPage(number).use { page ->
                        val width = minOf(page.width * 3, 2000)
                        val image = Bitmap.createBitmap(width, (page.height.toLong() * width / page.width).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
                        image.eraseColor(android.graphics.Color.WHITE)
                        page.render(image, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        try { ReceiptOcr.text(InputImage.fromBitmap(image, 0)) } finally { image.recycle() }
                    }
                }.joinToString("\u000C")
            }
        }
    } finally { file.delete() }
}

@Composable
fun StatementImportPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var reading by remember { mutableStateOf(false) }
    /** A PDF waiting for its password. */
    var locked by remember { mutableStateOf<Uri?>(null) }
    var password by remember { mutableStateOf("") }
    var triedPassword by remember { mutableStateOf(false) }
    var rows by remember { mutableStateOf(emptyList<StatementRow>()) }
    var undated by remember { mutableIntStateOf(0) }
    var account by remember { mutableStateOf<String?>(null) }
    var asksAccount by remember { mutableStateOf(false) }
    val list = rememberLazyListState()
    var picked by remember { mutableStateOf(emptySet<Int>()) }
    var known by remember { mutableStateOf(emptySet<Int>()) }
    // PayLater balances only change through plans.
    val accounts = book.payable

    /** Unticks what seems to be in the chosen account already. */
    fun mark(id: String?) {
        account = id
        known = id?.let { StatementParser.known(rows, book.transactions, it) }.orEmpty()
        picked = rows.map { it.id }.toSet() - known
    }
    fun read(load: suspend () -> String) {
        reading = true
        rows = emptyList()
        scope.launch {
            try {
                val text = load()
                val result = withContext(Dispatchers.Default) { StatementParser.read(text) }
                locked = null; triedPassword = false
                rows = result.rows
                undated = result.undated
                mark(account?.takeIf { id -> accounts.any { it.id == id } } ?: accounts.singleOrNull()?.id)
                if (rows.isEmpty()) ui.problem = "Statement Import" to "No payments were found. Trekk needs lines with a date, a description and an amount."
            } catch (_: LockedPdf) {
                if (Build.VERSION.SDK_INT < 35) { locked = null; ui.problem = "Statement Import" to "This Android version can't open a PDF with a password. Use a screenshot of it instead." }
            } catch (e: kotlinx.coroutines.CancellationException) { throw e
            } catch (_: Exception) {
                locked = null
                ui.problem = "Statement Import" to "This file could not be read. Try another one, or a screenshot of it."
            }
            reading = false
        }
    }
    var asking by remember { mutableStateOf(false) }
    fun readPdf(uri: Uri, typed: String?) = read {
        try { pdfText(context, uri, typed) } catch (e: LockedPdf) {
            locked = uri; triedPassword = typed != null; asking = Build.VERSION.SDK_INT >= 35
            throw e
        }
    }
    val file = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { if (it != null) readPdf(it, null) }
    val photos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia()) { chosen ->
        if (chosen.isNotEmpty()) read { chosen.map { ReceiptOcr.text(context, it) }.joinToString("\u000C") }
    }

    Page("Statement Import", state = list) {
        item {
            Section {
                FormText("Trekk looks for a date, a description and an amount on each line. It doesn't know any bank's own layout, so check every row before you save. The file is read on this phone and isn't kept.")
                ActionRow("Choose PDF", icon = R.drawable.ic_description, enabled = !reading) { file.launch(arrayOf("application/pdf")) }
                ActionRow("Choose Photos or Screenshots", icon = R.drawable.ic_image, enabled = !reading) { photos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
                if (reading) LoadingRow("Reading statement…")
                if (accounts.isEmpty()) FormText("Add an account before importing a statement.", style = F.caption)
            }
        }
        if (rows.isNotEmpty()) {
            item {
                Section {
                    AccountPicker("Account", accounts, account) { mark(it) }
                    if (asksAccount && account == null) FormText("Choose an account.", c.error, F.caption)
                    if (undated > 0) FormText("${plural(undated, "more line has", "more lines have")} an amount but no date, so ${if (undated == 1) "it isn't" else "they aren't"} listed.", c.warning)
                }
            }
            item {
                Section("${picked.size} of ${rows.size} ticked", "Tap an amount to switch between money in and money out.", trailing = {
                    TextButton({ picked = if (picked.isEmpty()) rows.map { it.id }.toSet() else emptySet() }) { Text(if (picked.isEmpty()) "Tick all" else "Untick all", style = F.subhead, color = c.amber) }
                }) {
                    Rows { for (row in rows) key(row.id) {
                        val on = row.id in picked
                        val hint = if (row.id in known) "Already in Trekk?" else if (row.guess) "In or out?" else null
                        val sen = Money.format(row.amountSen)
                        FormRow {
                            Row(Modifier.weight(1f).clickable(role = Role.Checkbox) { picked = if (on) picked - row.id else picked + row.id }.semantics(mergeDescendants = true) { selected = on },
                                Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                                Icon(painterResource(if (on) R.drawable.ic_check_circle_fill else R.drawable.ic_radio_button_unchecked), null, Modifier.size(22.dp), if (on) c.controlAccent else c.muted)
                                Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                    Text(row.text.ifEmpty { "No description" }, style = F.subhead.semi, color = if (on) c.text else c.muted, maxLines = 2)
                                    Row {
                                        Note(row.day.short)
                                        if (hint != null) Note(" · $hint", color = c.warning)
                                    }
                                }
                            }
                            Text("${if (row.incoming) "+" else "-"}$sen ⇅", Modifier.clickable(onClickLabel = "Switch between money in and out", role = Role.Button) {
                                rows = rows.map { if (it.id == row.id) it.copy(incoming = !it.incoming, guess = false) else it }
                            }.heightIn(min = 44.dp).wrapContentHeight().semantics { contentDescription = "$sen ${if (row.incoming) "in" else "out"}" },
                                style = F.subhead.semi, color = if (row.incoming) c.income else c.text, maxLines = 1)
                        }
                    } }
                }
            }
            item {
                Section {
                    ActionRow("Save ${plural(picked.size, "transaction")}", enabled = picked.isNotEmpty() && !ui.busy) {
                        val chosen = rows.filter { it.id in picked }
                        val into = account ?: run { asksAccount = true; scope.launch { list.animateScrollToItem(1) }; return@ActionRow }
                        ui.write("Statement Import", { _: Unit -> rows = emptyList(); ui.problem = "Statement Import" to "Saved ${plural(chosen.size, "transaction")}." }) { importStatement(chosen, into) }
                    }
                    ActionRow("Start over", c.muted) { rows = emptyList() }
                }
            }
        }
    }

    if (asking) {
        fun cancel() { asking = false; password = ""; locked = null; triedPassword = false }
        AlertDialog(::cancel,
            { TextButton({ val typed = password; password = ""; asking = false; locked?.let { readPdf(it, typed) } }) { Text("Open", style = F.subhead.semi, color = c.amber) } },
            dismissButton = { TextButton(::cancel) { Text("Cancel", style = F.subhead.semi, color = c.muted) } },
            title = { Text("This PDF has a password", style = F.title3) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(if (triedPassword) "That password didn't work. Try again." else "Trekk uses it once and doesn't keep it.", style = F.subhead, color = c.muted)
                    OutlinedTextField(password, { password = it }, placeholder = { Text("Password") }, singleLine = true, visualTransformation = PasswordVisualTransformation(),
                        keyboardOptions = androidx.compose.foundation.text.KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, keyboardType = androidx.compose.ui.text.input.KeyboardType.Password))
                }
            }, containerColor = c.card)
    }
}
