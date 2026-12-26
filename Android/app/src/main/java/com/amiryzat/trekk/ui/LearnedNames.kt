package com.amiryzat.trekk.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.LearnedName

/** The names the user gave shops and people. New payments get them by themselves. */
@Composable
fun LearnedNamesPage() {
    val ui = LocalUi.current
    val book = LocalBook.current
    val names = remember(book) { book.learnedNames.sortedBy { it.name.lowercase() } }
    var editing by remember { mutableStateOf<LearnedName?>(null) }
    var text by remember { mutableStateOf("") }
    var resetting by remember { mutableStateOf(false) }
    Page("Learned Names", actions = { if (names.isNotEmpty()) TextButton({ resetting = true }) { Text("Reset", style = F.headline, color = c.amber) } }) {
        if (names.isEmpty()) emptyPage("No learned names", R.drawable.ic_edit)
        items(names, { it.id }) { learned ->
            val delete = { ui.write("Couldn't delete") { forgetLearnedNames(listOf(learned.id)) } }
            SwipeDelete(learned.name, delete) {
                HoldRow(MenuItem("Delete", R.drawable.ic_delete, color = c.error, action = delete), { text = learned.name; editing = learned }) {
                    CardRow(R.drawable.ic_edit, learned.name, learned.original)
                }
            }
        }
    }
    editing?.let { learned ->
        AlertDialog({ editing = null }, { TextButton({ editing = null; ui.write { changeLearnedName(learned, text) } }) { Text("Save", style = F.subhead.semi, color = c.amber) } },
            dismissButton = { TextButton({ editing = null }) { Text("Cancel", color = c.muted) } }, title = { Text("Name", style = F.title3) }, containerColor = c.card, text = {
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Text(learned.original, style = F.subhead, color = c.muted)
                    Input(text, "Name", Modifier.fillMaxWidth().card(12.dp, c.raised).padding(14.dp, 8.dp).heightIn(min = 36.dp)) { text = it }
                }
            })
    }
    if (resetting) Ask("Reset all learned names?", "Payments you renamed yourself keep their names.", "Reset", close = { resetting = false }) { ui.write { forgetLearnedNames(names.map { it.id }) } }
}
