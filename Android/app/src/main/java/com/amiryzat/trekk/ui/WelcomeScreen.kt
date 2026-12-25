package com.amiryzat.trekk.ui

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.CloudError
import com.amiryzat.trekk.R
import com.amiryzat.trekk.Sync

/** Opens Google's page in the browser. The browser comes back through MainActivity. */
fun Sync.openGoogle(context: Context) = startLogin { page ->
    try { context.startActivity(Intent(Intent.ACTION_VIEW, page).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    catch (_: ActivityNotFoundException) { throw CloudError.NoBrowser() }
}

/** The first page a new user sees. [done] opens the app: after the first sync, or when the user goes on without waiting. */
@Composable
fun Welcome(done: () -> Unit) {
    val context = LocalContext.current
    val sync = remember { Sync.get(context) }
    val state by sync.state.collectAsState()
    var creating by rememberSaveable { mutableStateOf(false) }
    var removing by remember { mutableStateOf(false) }
    if (removing) Ask("Remove the data from this phone?", "Trekk starts empty. What is in your account stays there, and you get it back when you sign in." + unsavedWarning(state.unsaved),
        "Remove and Continue", close = { removing = false }) { sync.startWithoutAccount(done) }
    ReplaceDataQuestion()
    val signedIn = state.email != null
    val synced = signedIn && state.lastSynced != null
    LaunchedEffect(synced) { if (synced) done() }
    BoxWithConstraints(Modifier.fillMaxSize().background(c.canvas).glow().safeDrawingPadding(), Alignment.TopCenter) {
        // At least as tall as the screen, so the buttons sit at the bottom; taller content scrolls.
        Column(Modifier.verticalScroll(rememberScrollState()).widthIn(max = 520.dp).fillMaxWidth().heightIn(min = maxHeight).padding(horizontal = 20.dp, vertical = 24.dp), Arrangement.SpaceBetween) {
            Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                Box(Modifier.size(64.dp).card(18.dp), Alignment.Center) { Icon(painterResource(R.drawable.ic_trekk), null, Modifier.size(64.dp), c.text) }
                Text("Welcome to Trekk", Modifier.semantics { heading() }, style = F.largeTitle, color = c.text)
                if (!signedIn) Segments(listOf(false, true), creating, { if (it) "Create account" else "Sign in" }) { creating = it }
                Column(Modifier.fillMaxWidth().card().padding(16.dp), Arrangement.spacedBy(8.dp)) {
                    Text(if (signedIn) "You're signed in" else if (creating) "Back up from day one" else "Get your data back", style = F.title3, color = c.text)
                    Text(when {
                        signedIn -> state.account.orEmpty()
                        creating -> "Trekk keeps a copy of everything under your login and shows the same data on all your phones. No Google? A username and a password work too."
                        else -> "Use the same login as on your other phone. Your accounts, transactions, budgets and plans come to this one."
                    }, style = F.subhead, color = c.muted)
                }
                if (state.signedOut) Note("You're signed out. Your data is safe and locked until you sign in again." + if (state.unsaved == 0) "" else " ${plural(state.unsaved, "change")} on this phone will be uploaded then.", color = c.text)
                if (!signedIn) Note("Not sure which? With Google, either one works: it opens your Trekk account, or makes one if you don't have it yet.")
            }
            Column(Modifier.fillMaxWidth().padding(top = 32.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
                val waiting = signedIn && (state.busy || state.error == null)
                if (waiting) Row(Modifier.heightIn(min = 54.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    CircularProgressIndicator(Modifier.size(22.dp), c.controlAccent, 2.5.dp)
                    Text("Getting your data…", style = F.headline, color = c.text)
                } else {
                    state.error?.let { Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = F.subhead, color = c.error, textAlign = TextAlign.Center) }
                    BigButton(when { signedIn -> "Try again"; state.busy -> "Please wait…"; creating -> "Create account with Google"; else -> "Sign in with Google" }, enabled = !state.busy) {
                        if (signedIn) sync.now() else sync.openGoogle(context)
                    }
                }
                if (!signedIn) key(creating) { PasswordLogin(creating, boxed = true) }
                // Signed in but the first sync failed: Trekk tries again by itself while it's open.
                if (!waiting) TextButton({ if (state.signedOut) removing = true else done() }) { Text(if (signedIn) "Continue, sync later" else "Continue without an account", style = F.subhead.semi, color = c.amber, textAlign = TextAlign.Center) }
                if (!signedIn) Text("An account is optional. With one, everything in Trekk is uploaded to it, including the text of bank alerts in Review. Verification codes are never saved. You can sign in later in More → Backup & Sync.",
                    style = F.caption, color = c.muted, textAlign = TextAlign.Center)
            }
        }
    }
}
