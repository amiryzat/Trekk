package com.amiryzat.trekk.ui

import android.app.Activity
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.*
import java.time.format.DateTimeFormatter

/** Dates to remember. A repeating one moves to its next date when it is ticked. */
@Composable
fun RemindersPage() {
    val ui = LocalUi.current
    val all = LocalBook.current.items(ReminderType).sortedWith(compareBy({ it.at }, { it.title }))
    val (done, open) = all.partition { it.done == true }
    Page("Reminders", actions = { IconButton({ ui.push(form = true) { ReminderForm(null) } }) { Icon(painterResource(R.drawable.ic_add), "Add reminder", tint = c.amber) } }) {
        if (open.isNotEmpty()) item { NotifyHint("Without this Trekk can't remind you.") }
        if (all.isEmpty()) item { Empty("No reminders", R.drawable.ic_notifications, "Add a date you don't want to miss.") }
        rows(open)
        if (done.isNotEmpty()) item { Heading("Done") }
        rows(done)
        if (all.isNotEmpty()) item { Note("Swipe left to delete.", Modifier.padding(start = 4.dp)) }
    }
}

private val timeText = DateTimeFormatter.ofPattern("d MMM yyyy, h:mm a", java.util.Locale.ENGLISH)

private fun LazyListScope.rows(reminders: List<Reminder>) = items(reminders, { it.id }) { r ->
    val ui = LocalUi.current
    val done = r.done == true
    val late = !done && r.at < System.currentTimeMillis()
    SwipeDelete(r.title, { ui.write("Couldn't delete") { deleteItem(r.id) } }) {
        Row(Modifier.fillMaxWidth().card().padding(6.dp, 10.dp, 14.dp, 10.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
            IconButton({ ui.write { saveItem(ReminderType, if (done) r.copy(done = null) else r.completed(now)) } }) {
                Icon(painterResource(if (done) R.drawable.ic_check_circle_fill else R.drawable.ic_radio_button_unchecked), "Mark ${r.title} ${if (done) "not done" else "done"}", tint = if (done) c.income else c.accentIcon)
            }
            Column(Modifier.weight(1f).clickable { ui.push(form = true) { ReminderForm(r) } }.heightIn(min = 44.dp), Arrangement.spacedBy(3.dp, Alignment.CenterVertically)) {
                Text(r.title, style = F.headline, color = if (done) c.muted else c.text, textDecoration = if (done) TextDecoration.LineThrough else null)
                Note(listOfNotNull("Overdue".takeIf { late }, java.time.Instant.ofEpochMilli(r.at).atZone(Ledger.zone).format(timeText), r.cycle?.label).joinToString(" · "), color = if (late) c.warning else c.muted)
                r.note?.let { Text(it, style = F.caption, color = c.muted, maxLines = 2, overflow = TextOverflow.Ellipsis) }
            }
        }
    }
}

@Composable
private fun ReminderForm(start: Reminder?) {
    val ui = LocalUi.current
    var title by remember { mutableStateOf(start?.title.orEmpty()) }
    var at by remember { mutableLongStateOf(start?.at ?: (System.currentTimeMillis() / 3_600_000 + 1) * 3_600_000) }
    var cycle by remember { mutableStateOf(start?.cycle) }
    var note by remember { mutableStateOf(start?.note.orEmpty()) }
    FormPage(if (start == null) "New reminder" else "Edit reminder", onSave = {
        if (title.isBlank()) ui.problem = "Couldn't save" to "Enter what to remember."
        else ui.save { saveItem(ReminderType, Reminder(start?.id ?: newId(), title.trim(), at, cycle, start?.day?.takeIf { at == start.at } ?: Ledger.day(at).dayOfMonth, note.trim().ifEmpty { null }, start?.done)) }
    }) {
        Section {
            InputRow(title, "What to remember") { title = it }
            MomentRow("When", at) { at = it }
            Picker("Repeat", listOf<RepeatCycle?>(null) + RepeatCycle.entries, cycle, { it?.label ?: "Never" }) { cycle = it }
        }
        Section { InputRow(note, "Note (optional)") { note = it } }
        NotifyHint("Without this Trekk can't remind you.")
    }
}

@Composable
fun AppLockPage() {
    val activity = LocalActivity.current ?: return
    val ui = LocalUi.current
    var turnOn by remember { mutableStateOf(false) }
    val check = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { if (it.resultCode == Activity.RESULT_OK) AppLock.set(activity, turnOn) }
    Page("App Lock") {
        item {
            Section(footer = "Opens with your fingerprint, face or the phone's PIN, and hides Trekk in the recent apps. Screenshots of Trekk are blocked too, and the widget hides its amounts. Payments are still logged while it is locked.") {
                SwitchRow("Lock Trekk", AppLock.on) { on ->
                    val page = AppLock.check(activity, if (on) "Turn on App Lock" else "Turn off App Lock")
                    turnOn = on
                    if (page != null) check.launch(page)
                    else if (on) ui.problem = "Couldn't turn it on" to "This phone has no screen lock. Set a PIN, pattern or password in Settings first."
                    else AppLock.set(activity, false)
                }
                if (AppLock.on) Picker("Lock", listOf(0L, 60_000L, 300_000L), AppLock.delayMs, { if (it == 0L) "Immediately" else if (it == 60_000L) "After 1 minute" else "After 5 minutes" }) { AppLock.setDelay(activity, it) }
            }
        }
    }
}
