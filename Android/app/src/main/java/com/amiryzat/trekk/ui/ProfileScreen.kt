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
import com.amiryzat.trekk.R

/** Name and picture follow the login to every phone. The login itself is in [AccountPage]. */
@Composable
fun ProfilePage() = Page("Profile", gap = 22.dp) {
    item {
        val ui = LocalUi.current
        val profile = LocalBook.current.profile
        val cloud by Sync.get(LocalContext.current).state.collectAsState()
        val pick = rememberLogoPicker(square = true) { picture -> ui.write { saveProfile(book.profile?.username, picture) } }
        Column(verticalArrangement = Arrangement.spacedBy(22.dp)) {
            Box(Modifier.fillMaxWidth().padding(top = 8.dp), Alignment.Center) { Avatar(profile, 112.dp, Modifier.semantics { contentDescription = "Your profile picture" }) }
            Section("Picture") {
                ActionRow(if (profile?.picture == null) "Choose picture" else "Change picture", icon = R.drawable.ic_image, onClick = pick)
                if (profile?.picture != null) ActionRow("Remove picture", c.error) { ui.write { saveProfile(book.profile?.username, null) } }
            }
            Section("Name") { ValueRow("Username", profile?.username ?: "None") { ui.push(form = true) { UsernamePage() } } }
            if (cloud.email == null) Section("Account") {
                FormText("Your login expired. Sign in again to keep syncing.")
                SignInRows()
            } else Section("Account") {
                CardRow(R.drawable.ic_mail, "Email", cloud.email!!.ifEmpty { cloud.typedEmail ?: "None" }, amount = if (cloud.email!!.isEmpty()) null else "Verified", amountColor = c.muted, grouped = true)
                CardRow(R.drawable.ic_verified, "Account & Security", "Password and sign-in methods", grouped = true) { ui.push { AccountPage() } }
            }
        }
    }
}

/** For a login that has expired. */
@Composable
fun SignInRows() {
    val ui = LocalUi.current
    val cloud by Sync.get(LocalContext.current).state.collectAsState()
    if (cloud.passwords == false) return ActionRow("Sign in with Google") { ui.signIn(SignIn.START) }
    ActionRow("Sign In") { ui.signIn(SignIn.LOG_IN) }
}
