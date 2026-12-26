package com.amiryzat.trekk.ui

import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*

/** The picture, and what a login that has expired still shows. The rest of Profile is in [ProfilePage]. */
@Composable
fun ProfileTop() {
    val ui = LocalUi.current
    val profile = LocalBook.current.profile
    val cloud by Sync.get(LocalContext.current).state.collectAsState()
    val pick = rememberLogoPicker(square = true) { picture -> ui.write { saveProfile(book.profile?.username, picture) } }
    Column(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Avatar(profile, 96.dp, Modifier.semantics { contentDescription = "Your profile picture" })
        Spacer(Modifier.height(4.dp))
        Link(if (profile?.picture == null) "Choose Picture" else "Change Picture", true, 48.dp, c.apricot, pick)
        if (profile?.picture != null) Link("Remove Picture", true, 48.dp, c.error) { ui.write { saveProfile(book.profile?.username, null) } }
        if (cloud.email == null) Column(Modifier.padding(top = 16.dp), Arrangement.spacedBy(24.dp)) {
            Section {
                FormText("Your login expired. Sign in again to keep syncing.")
                SignInRows()
            }
            Section { ValueRow("Username", profile?.username ?: "None") { ui.push(form = true) { UsernamePage() } } }
        }
    }
}

/** For a login that has expired. */
@Composable
fun SignInRows() {
    val ui = LocalUi.current
    val cloud by Sync.get(LocalContext.current).state.collectAsState()
    ActionRow(if (cloud.passwords == false) "Sign in with Google" else "Sign In") { ui.signIn() }
}
