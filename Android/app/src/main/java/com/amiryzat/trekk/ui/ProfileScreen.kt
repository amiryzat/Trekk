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
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.Username
import kotlinx.coroutines.launch

/** Name and picture work without an account and follow the login to every phone. */
@Composable
fun ProfilePage() = Page("Profile", gap = 22.dp) {
    item {
        val ui = LocalUi.current
        val profile = LocalBook.current.profile
        val sync = Sync.get(LocalContext.current)
        val cloud by sync.state.collectAsState()
        val scope = rememberCoroutineScope()
        var saving by remember { mutableStateOf(false) }
        var name by remember(profile?.username) { mutableStateOf(profile?.username.orEmpty()) }
        val pick = rememberLogoPicker(square = true) { picture -> ui.write { saveProfile(book.profile?.username, picture) } }
        Column(verticalArrangement = Arrangement.spacedBy(22.dp)) {
            Box(Modifier.fillMaxWidth().padding(top = 8.dp), Alignment.Center) { Avatar(profile, 112.dp, Modifier.semantics { contentDescription = "Your profile picture" }) }
            Section("Picture") {
                ActionRow(if (profile?.picture == null) "Choose picture" else "Change picture", icon = R.drawable.ic_image, onClick = pick)
                if (profile?.picture != null) ActionRow("Remove picture", c.error) { ui.write { saveProfile(book.profile?.username, null) } }
            }
            Section("Username", if (cloud.email == null) "Your username and picture stay on this phone until you log in under Backup & Sync. If your account already has a username, you get that one." else "Nobody else can have your username. With a password, you can log in with it. It shows on all your phones.") {
                UsernameInput(name) { name = it }
                if (name.trim() != profile?.username.orEmpty()) ActionRow(if (saving) "Saving…" else "Save username", enabled = !saving) {
                    saving = true
                    scope.launch { sync.saveUsername(name)?.let { ui.problem = "Couldn't save" to it }; saving = false }
                }
            }
            PasswordSection(cloud.email)
            if (cloud.email != null) Section { SignOutRow() }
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
    Section("Password", if (has == null) null else if (email.isNullOrEmpty()) "Use it with your username to log in. There's no email to reset a forgotten password. While you're logged in, you can always set a new one here."
        else "Use it with your username or $email to log in without Google. Forgot it? Log in with Google and set a new one here.") {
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

@Composable
private fun UsernameInput(value: String, hint: String = "Username", next: Boolean = false, onDone: (() -> Unit)? = null, onChange: (String) -> Unit) =
    // The email keyboard is the one that doesn't correct words.
    Input(value, hint, Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 10.dp), KeyboardType.Email, caps = KeyboardCapitalization.None, fill = ContentType.Username, next = next, onDone = onDone, onChange = onChange)

/** After the first login without a username, or when the one on this phone, [taken], is someone else's. */
@Composable
fun UsernamePage(taken: String?) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val sync = Sync.get(LocalContext.current)
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf(taken ?: Username.suggestion(sync.state.value.email)) }
    var problem by remember { mutableStateOf(taken?.let { "Someone else already has “$it”. Choose another one." }) }
    var busy by remember { mutableStateOf(false) }
    fun save() {
        if (busy) return
        busy = true
        scope.launch { problem = sync.saveUsername(name); busy = false; if (problem == null) ui.close(screen) }
    }
    FormPage("Choose a username", onSave = ::save, enabled = name.isNotEmpty() && !busy) {
        Section(footer = "Nobody else can have the same one. To log in with it, also create a password in More → Profile. You can change both there later, or skip this for now.") {
            UsernameInput(name, onDone = { save() }) { name = it }
        }
        problem?.let { Note(it, Modifier.padding(horizontal = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }, c.error) }
    }
}

/** Logging in with a password, or signing up with a username. Shown only when Supabase allows it. [boxed]: outside a card. */
@Composable
fun PasswordLogin(creating: Boolean = false, boxed: Boolean = false) {
    val sync = Sync.get(LocalContext.current)
    val state by sync.state.collectAsState()
    val on by produceState(false) { value = sync.passwordIsOn() }
    var open by remember { mutableStateOf(false) }
    var name by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var again by remember { mutableStateOf("") }
    var problem by remember { mutableStateOf<String?>(null) }
    if (!on) return
    if (!open) return TextButton({ open = true }, Modifier.fillMaxWidth()) { Text(if (creating) "Sign up with a username" else "Use username and password", style = F.subhead.semi, color = c.amber) }
    val ready = !state.busy && name.isNotBlank() && password.isNotEmpty() && (!creating || again.isNotEmpty())
    fun send() {
        if (!ready) return
        problem = if (creating) Username.problem(name.trim()) ?: passwordProblem(password, again) else null
        if (problem == null) { if (creating) sync.signUp(name.trim(), password) else sync.logIn(name, password) }
    }
    Column(Modifier.fillMaxWidth().padding(if (boxed) 0.dp else 16.dp), Arrangement.spacedBy(12.dp)) {
        Column(if (boxed) Modifier.fillMaxWidth().card() else Modifier.fillMaxWidth()) {
            UsernameInput(name, if (creating) "Username" else "Username or email", next = true) { name = it }
            Secret(password, "Password", if (creating) ContentType.NewPassword else ContentType.Password, next = creating, onDone = if (creating) null else ::send) { password = it }
            if (creating) Secret(again, "Repeat password", ContentType.NewPassword, onDone = ::send) { again = it }
        }
        problem?.let { Note(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, c.error) }
        BigButton(if (state.busy) "Please wait…" else if (creating) "Create account" else "Log in", enabled = ready, fill = c.raised, color = c.text, onClick = ::send)
        Note(if (creating) "Keep the password safe. Without an email, Trekk can't reset it for you. You can only change it on a phone that is still logged in."
            else "Forgot it or never made one? Continue with Google, then set a password in More → Profile.")
    }
}
