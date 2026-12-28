package com.amiryzat.trekk.ui

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.R
import com.amiryzat.trekk.ReleaseNotes
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
internal fun ReleaseNotesPage() {
    val context = LocalContext.current
    val notes = remember(context) { ReleaseNotes.presentation(context) }
    Page("What's New") { releaseContents(notes, showTitle = false) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ReleaseNotesPrompt(ready: Boolean) {
    val context = LocalContext.current
    val prefs = LocalUi.current.prefs
    var notes by remember { mutableStateOf<ReleaseNotes.Presentation?>(null) }
    LaunchedEffect(ready) {
        if (ready && notes == null) {
            delay(400)
            notes = ReleaseNotes.presentation(context, prefs)
        }
    }
    notes?.let { release ->
        val finish = {
            ReleaseNotes.acknowledge(prefs, release.build)
            notes = null
        }
        val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
        val scope = rememberCoroutineScope()
        var closing by remember { mutableStateOf(false) }
        val maxHeight = LocalConfiguration.current.screenHeightDp.dp * 0.82f
        ModalBottomSheet(onDismissRequest = finish, sheetState = sheetState, containerColor = c.canvas,
            contentColor = c.text, sheetMaxWidth = 560.dp) {
            Column(Modifier.fillMaxWidth().heightIn(max = maxHeight)) {
                LazyColumn(Modifier.weight(1f, fill = false).fillMaxWidth(),
                    contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    releaseContents(release, showTitle = true)
                }
                BigButton("Continue", Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, bottom = 12.dp),
                    enabled = !closing) {
                    closing = true
                    ReleaseNotes.acknowledge(prefs, release.build)
                    scope.launch {
                        try { sheetState.hide() } finally { notes = null }
                    }
                }
            }
        }
    }
}

private fun LazyListScope.releaseContents(notes: ReleaseNotes.Presentation?, showTitle: Boolean) {
    item {
        Column(Modifier.fillMaxWidth().padding(vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.size(68.dp).card(18.dp), contentAlignment = Alignment.Center) {
                Icon(painterResource(R.drawable.ic_trekk), null, Modifier.size(33.dp).scale(108f / 40f), tint = c.text)
            }
            if (showTitle) Text("What's New", Modifier.semantics { heading() }, style = F.largeTitle, color = c.text)
            if (notes != null) Text("Version ${notes.version} · Build ${notes.build}", style = F.subhead, color = c.muted, textAlign = TextAlign.Center)
        }
    }
    notes?.releases?.forEach { release ->
        if (release.build != notes.build) item {
            Text("Build ${release.build}", Modifier.semantics { heading() }, color = c.muted, style = F.headline)
        }
        release.sections.forEach { (heading, entries) ->
            item {
                Column(Modifier.fillMaxWidth().card(18.dp).padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        val icon = when (heading) {
                            "New features" -> R.drawable.ic_lightbulb
                            "Improvements" -> R.drawable.ic_arrow_outward
                            else -> R.drawable.ic_check
                        }
                        Icon(painterResource(icon), null, Modifier.size(19.dp), tint = c.apricot)
                        Text(heading, Modifier.semantics { heading() }, style = F.headline, color = c.apricot)
                    }
                    entries.forEach { Text(it, style = F.body, color = c.text) }
                }
            }
        }
    }
}
