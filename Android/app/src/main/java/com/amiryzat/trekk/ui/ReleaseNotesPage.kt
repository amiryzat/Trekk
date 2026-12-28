package com.amiryzat.trekk.ui

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import com.amiryzat.trekk.ReleaseNotes

@Composable
internal fun ReleaseNotesPage() {
    val context = LocalContext.current
    val notes = remember(context) { ReleaseNotes.current(context) }
    Page("What's New") {
        if (notes == null) {
            item { Text("No release notes for this build.") }
        } else {
            item { Text("Version ${notes.version} · Build ${notes.build}") }
            for ((heading, entries) in notes.sections) {
                item { Text(heading, style = F.headline) }
                for (entry in entries) item { Text(entry) }
            }
        }
    }
}
