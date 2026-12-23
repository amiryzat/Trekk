package com.amiryzat.trekk.ui

import android.app.Activity
import android.app.KeyguardManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import kotlinx.coroutines.launch

/** Name and picture work without an account and follow the login to every phone. */
@Composable
fun ProfilePage() = Page("Profile", gap = 22.dp) {
    item {
        val ui = LocalUi.current
        val profile = LocalBook.current.profile
        val sync = Sync.get(LocalContext.current)
        val cloud by sync.state.collectAsState()
        var name by remember(profile?.username) { mutableStateOf(profile?.username.orEmpty()) }
        val pick = rememberLogoPicker(square = true) { picture -> ui.write { saveProfile(book.profile?.username, picture) } }
        Column(verticalArrangement = Arrangement.spacedBy(22.dp)) {
            Box(Modifier.fillMaxWidth().padding(top = 8.dp), Alignment.Center) { Avatar(profile, 112.dp, Modifier.semantics { contentDescription = "Your profile picture" }) }
            Section("Picture") {
                ActionRow(if (profile?.picture == null) "Choose picture" else "Change picture", icon = R.drawable.ic_image, onClick = pick)
                if (profile?.picture != null) ActionRow("Remove picture", c.error) { ui.write { saveProfile(book.profile?.username, null) } }
            }
            Section("Username", if (cloud.email == null) "Your name and picture stay on this phone until you log in under Backup & Sync." else "Your name and picture are the same on all your phones.") {
                InputRow(name, "Username") { name = it }
                if (name.trim() != profile?.username.orEmpty()) ActionRow("Save username") { ui.write { saveProfile(name, book.profile?.picture) } }
            }
            PasswordSection(cloud.email)
        }
    }
}

@Composable
private fun PasswordSection(email: String?) {
    val ui = LocalUi.current
    val sync = Sync.get(LocalContext.current)
    var has by remember { mutableStateOf<Boolean?>(null) }
    var note by remember { mutableStateOf<String?>("Checking…") }
    var turn by remember { mutableIntStateOf(0) }
    LaunchedEffect(email, turn) {
        has = null
        note = when {
            email == null -> "Log in under Backup & Sync first. Then you can create a password here."
            !sync.passwordIsOn() -> "Password login isn't available right now. Check your connection and open this page again."
            else -> sync.hasPassword().fold({ has = it; null }, { (it as? CloudError)?.message ?: "Couldn't check your password. Please try again." })
        }
    }
    Section("Password", if (has == null) null else "Use it with $email to log in without Google. Forgot it? Log in with Google and set a new one here.") {
        note?.let { FormText(it) }
        has?.let { set -> ActionRow(if (set) "Change password" else "Create password") { ui.push(form = true) { PasswordForm(set) { turn++ } } } }
    }
}

@Composable
private fun PasswordForm(change: Boolean, done: () -> Unit) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val context = LocalContext.current
    val sync = Sync.get(context)
    val scope = rememberCoroutineScope()
    // Never remembered beyond this page, and never written down.
    var password by remember { mutableStateOf("") }
    var again by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val title = if (change) "Change password" else "Create password"
    fun send() {
        if (busy) return
        busy = true
        scope.launch {
            val problem = sync.setPassword(password)
            busy = false
            if (problem != null) ui.problem = "Couldn't save" to problem else { done(); ui.close(screen) }
        }
    }
    val unlock = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { if (it.resultCode == Activity.RESULT_OK) send() }
    FormPage(title, onSave = {
        val problem = passwordProblem(password, again)
        // Whoever holds an unlocked phone must not be able to give themselves a way into the account.
        @Suppress("DEPRECATION") val check = context.getSystemService(KeyguardManager::class.java).createConfirmDeviceCredentialIntent(title, "Confirm it's you")
        if (problem != null) ui.problem = "Couldn't save" to problem else if (check != null) unlock.launch(check) else send()
    }) {
        Section(footer = "At least 8 characters. Your other phones will ask you to log in again.") {
            Secret(password, "New password", ContentType.NewPassword, next = true) { password = it }
            Secret(again, "Repeat password", ContentType.NewPassword) { again = it }
        }
        if (busy) Note("Saving…", Modifier.padding(horizontal = 16.dp))
    }
}

@Composable
private fun Secret(value: String, hint: String, fill: ContentType, next: Boolean = false, onDone: (() -> Unit)? = null, onChange: (String) -> Unit) =
    Input(value, hint, Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 10.dp), KeyboardType.Password, caps = KeyboardCapitalization.None, fill = fill, next = next, onDone = onDone, onChange = onChange)

/** For an account that already has a password. Shown only when Supabase allows it. New accounts are made with Google. */
@Composable
fun EmailLogin() {
    val sync = Sync.get(LocalContext.current)
    val state by sync.state.collectAsState()
    val on by produceState(false) { value = sync.passwordIsOn() }
    var open by remember { mutableStateOf(false) }
    var email by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    if (!on) return
    if (!open) return TextButton({ open = true }, Modifier.fillMaxWidth()) { Text("Use email and password", style = F.subhead.semi, color = c.amber) }
    val ready = !state.busy && email.isNotBlank() && password.isNotEmpty()
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        Column(Modifier.fillMaxWidth().card()) {
            Input(email, "Email", Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 10.dp), KeyboardType.Email, caps = KeyboardCapitalization.None, fill = ContentType.EmailAddress, next = true) { email = it }
            Secret(password, "Password", ContentType.Password, onDone = { if (ready) sync.logIn(email, password) }) { password = it }
        }
        BigButton(if (state.busy) "Please wait…" else "Sign in with email", enabled = ready, fill = c.raised, color = c.text) { sync.logIn(email, password) }
    }
}
