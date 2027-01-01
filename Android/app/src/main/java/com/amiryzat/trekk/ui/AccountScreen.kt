package com.amiryzat.trekk.ui

import android.app.Activity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.animation.animateContentSize
import androidx.compose.ui.draw.alpha
import com.amiryzat.trekk.*
import com.amiryzat.trekk.R
import com.amiryzat.trekk.domain.EmailAddress
import com.amiryzat.trekk.domain.PasswordRules
import com.amiryzat.trekk.domain.Username
import kotlinx.coroutines.launch

/** The one page about the user: picture, username, email, ways to sign in, signing out and deleting the account. What isn't
 *  switched on at the server doesn't show. */
@Composable
fun ProfilePage() {
    val ui = LocalUi.current
    val context = LocalContext.current
    val sync = Sync.get(context)
    val state by sync.state.collectAsState()
    val scope = rememberCoroutineScope()
    val unlock = rememberUnlock()
    var info by remember { mutableStateOf<LoginInfo?>(null) }
    var problem by remember { mutableStateOf<String?>(null) }
    var working by remember { mutableStateOf(false) }
    var asking by remember { mutableStateOf(false) }
    /** Stands under the email it is about. */
    var emailProblem by remember { mutableStateOf<String?>(null) }
    /** Goes up after a change made here. */
    var turn by remember { mutableIntStateOf(0) }
    var leaving by remember { mutableStateOf<String?>(null) }
    /** The way to sign in that was changed last. What went wrong stands under it. */
    var changed by rememberSaveable { mutableStateOf<String?>(null) }
    var refused by remember { mutableStateOf<String?>(null) }
    var deleting by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { sync.checkOptions() }
    LaunchedEffect(state.email, state.connected, turn) {
        if (state.email == null) return@LaunchedEffect // the login expired: the page stays and offers Sign In
        problem = null
        sync.loginInfo().fold({ info = it; problem = null }, { problem = (it as? CloudError)?.message ?: "Couldn't check your login. Please try again." })
    }
    val email = state.email.orEmpty()
    val options = state.options
    val busy = working || state.busy

    Page("Profile", gap = 24.dp, moves = false) {
        item { ProfileTop() }
        if (state.email == null) return@Page
        group("Account") {
            CardRow(R.drawable.ic_person, "Username", LocalBook.current.profile?.username ?: "None", grouped = true) { ui.push(form = true) { UsernamePage() } }
            val change = if (options.emailCodes) ({ ui.push(form = true) { EmailPage(email) } }) else null
            val typed = state.typedEmail
            if (email.isEmpty() && typed != null) Column(Modifier.animateContentSize()) {
                // Nothing on the page moves or dims meanwhile, and an old message stays until there is an answer.
                Method(R.drawable.ic_mail, "Email", "$typed\nNot verified", action = "Verify", waiting = asking, onRow = change) {
                    if (!asking) {
                        asking = true
                        scope.launch { emailProblem = sync.startVerifying(); asking = false; if (emailProblem == null) ui.push { VerifyEmailPage(typed) } }
                    }
                }
                emailProblem?.let { Text(it, Modifier.padding(start = 66.dp, end = 14.dp, bottom = 14.dp).semantics { liveRegion = LiveRegionMode.Polite }, style = F.footnote, color = c.error) }
            } else CardRow(R.drawable.ic_mail, if (options.emailCodes && email.isEmpty()) "Add Email" else "Email", if (email.isEmpty()) "None" else "$email · Verified", grouped = true, onClick = change)
        }
        group("Sign-in methods") {
            if (state.passwords != false) {
                val has = info?.hasPassword
                CardRow(R.drawable.ic_lock, has?.let { if (it) "Change Password" else "Create Password" } ?: "Password",
                    grouped = true, onClick = has?.let { { ui.push(form = true) { PasswordForm(it) { turn++ } } } })
            }
            for ((provider, name, logo) in listOfNotNull(Triple("google", "Google", R.drawable.ic_google), Triple("apple", "Apple", R.drawable.ic_apple).takeIf { options.apple })) {
                val on = info?.has(provider)
                val action = when { !options.linking || on == null -> null; !on -> "Connect"; info?.canDisconnect(provider, options.emailCodes) == true -> "Disconnect"; else -> null }
                Column {
                    Method(logo, name, on?.let { if (it) "Connected" else "Not connected" }, if (provider == "google") Color.Unspecified else c.text, action, !busy, waiting = working && changed == provider) {
                        if (on == true) leaving = provider else unlock("Connect $name") { changed = provider; refused = null; sync.startConnecting(provider, context::browse) }
                    }
                    Box(Modifier.padding(start = 62.dp, end = 10.dp)) { Mistake((refused ?: state.error).takeIf { changed == provider && !busy }, below = 14.dp) }
                }
            }
            if (info == null) problem?.let {
                CardRow(R.drawable.ic_autorenew, "Try Again", it, grouped = true) { turn++ }
            }
        }
        item {
            Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                (problem.takeIf { info != null } ?: state.error.takeIf { changed == null })?.let { Problem(it) }
                // The same size, as the user asked. Colour tells them apart: deleting is grey, and asks twice more.
                Row(Modifier.padding(top = 8.dp).height(IntrinsicSize.Min), Arrangement.spacedBy(16.dp)) {
                    BigButton("Delete Account", Modifier.weight(1f).fillMaxHeight(), enabled = !busy, fill = c.card, color = c.muted) { deleting = true }
                    SignOutButton(Modifier.weight(1f).fillMaxHeight())
                }
            }
        }
    }
    leaving?.let { provider ->
        val name = if (provider == "google") "Google" else "Apple"
        Ask("Disconnect $name?", "If that $name account uses the same email address, signing in with $name opens this account again.", "Disconnect", close = { leaving = null }) {
            unlock("Disconnect $name") { changed = provider; refused = null; working = true; scope.launch { refused = sync.disconnect(provider); working = false; if (refused == null) turn++ } }
        }
    }
    if (deleting) Ask("Delete your account and cloud data?", "This removes everything Trekk stored online and can't be undone. Your phones keep their data, and your next account can take it over.", "Delete", close = { deleting = false }) {
        unlock("Delete Account") { sync.deleteAccount() }
    }
}

/** Whoever holds an unlocked phone must not be able to take the account. Without a lock on the phone there is nothing to ask. */
@Composable
private fun rememberUnlock(): (String, () -> Unit) -> Unit {
    val context = LocalContext.current
    var next by remember { mutableStateOf<(() -> Unit)?>(null) }
    val page = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { if (it.resultCode == Activity.RESULT_OK) next?.invoke(); next = null }
    return { title, then ->
        val check = AppLock.check(context, title)
        if (check == null) then() else { next = then; page.launch(check) }
    }
}

/** One way to sign in. A company's [logo] has its own colour and never lies on orange. */
@Composable
private fun Method(icon: Int, name: String, status: String?, logo: Color? = null, action: String? = null, enabled: Boolean = true, waiting: Boolean = false, onRow: (() -> Unit)? = null, onClick: () -> Unit = {}) =
    Row(Modifier.fillMaxWidth().then(if (onRow != null) Modifier.clickable(onClick = onRow) else Modifier).padding(14.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        if (logo == null) IconBadge(icon) else Box(Modifier.size(40.dp).clip(RoundedCornerShape(12.dp)).background(c.raised), Alignment.Center) { Icon(painterResource(icon), null, Modifier.size(20.dp), logo) }
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(2.dp)) {
            Text(name, style = F.headline, color = c.text)
            if (status != null) Text(status, style = F.caption, color = c.muted)
        }
        if (action != null) Box(contentAlignment = Alignment.Center) {
            TextButton(onClick, Modifier.alpha(if (waiting) 0f else 1f).semantics { contentDescription = "$action $name" }, enabled) { Text(action, style = F.subhead.semi, color = if (enabled) c.amber else c.muted) }
            if (waiting) LoadingDots(size = 18.dp)
        }
    }

@Composable
private fun Problem(text: String) = Note(text, Modifier.padding(horizontal = 16.dp).semantics { liveRegion = LiveRegionMode.Polite }, c.error)

/** A field of a form about the login. Nothing here is corrected or starts with a capital. */
@Composable
private fun Plain(value: String, hint: String, fill: ContentType, keyboard: KeyboardType = KeyboardType.Email, next: Boolean = false, onDone: (() -> Unit)? = null, onChange: (String) -> Unit) =
    Input(value, hint, Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(16.dp, 10.dp), keyboard, caps = KeyboardCapitalization.None, fill = fill, next = next, onDone = onDone, onChange = onChange)

// MARK: Username

@Composable
fun UsernamePage() {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val sync = Sync.get(LocalContext.current)
    val scope = rememberCoroutineScope()
    val own = LocalBook.current.profile?.username
    val loggedIn = sync.state.collectAsState().value.email != null
    var name by remember { mutableStateOf(own.orEmpty()) }
    var problem by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    fun save() {
        if (busy) return
        if (name.isEmpty() && loggedIn) { problem = "Enter a username."; return }
        busy = true
        scope.launch { problem = sync.saveUsername(name); busy = false; if (problem == null) ui.close(screen) }
    }
    FormPage("Username", onSave = ::save, enabled = !busy) {
        Column {
            Section(footer = if (loggedIn) "Nobody else can have the same one. With a password, you can sign in with it." else null) { Plain(name, "Username", ContentType.Username, onDone = { save() }) { name = it } }
            if (loggedIn) NameCheck(name, own)
        }
        problem?.let { Problem(it) }
    }
}

// MARK: Password

@Composable
private fun PasswordForm(change: Boolean, done: () -> Unit) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val sync = Sync.get(LocalContext.current)
    val scope = rememberCoroutineScope()
    val unlock = rememberUnlock()
    val username = LocalBook.current.profile?.username.orEmpty()
    // Never remembered beyond this page, and never written down.
    var password by remember { mutableStateOf("") }
    var again by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val title = if (change) "Change Password" else "Create Password"
    val asking = rememberAsking()
    FormPage(title, enabled = !busy, onSave = {
        val problem = PasswordRules.problem(password, again, username, sync.state.value.email.orEmpty())
        if (problem != null) asking.ask(Spot.PASSWORD, problem) else unlock(title) {
            busy = true
            scope.launch {
                val failed = sync.setPassword(password)
                busy = false
                if (failed != null) ui.problem = "Couldn't save" to failed else { done(); ui.close(screen) }
            }
        }
    }) {
        Section(footer = "Your other phones will ask you to sign in again.") {
            Plain(password, "New password", ContentType.NewPassword, KeyboardType.Password, next = true) { password = it }
            Asked(asking, Spot.PASSWORD, password to again) { Plain(again, "Repeat password", ContentType.NewPassword, KeyboardType.Password) { again = it } }
        }
        if (busy) Note("Saving…", Modifier.padding(horizontal = 16.dp))
    }
}

// MARK: Email

/** Behind Verify, for the address typed at sign-up. Its code is on the way when this opens. */
@Composable
private fun VerifyEmailPage(address: String) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val sync = Sync.get(LocalContext.current)
    val scope = rememberCoroutineScope()
    val boxes = rememberCodeBoxes()
    var sentAt by remember { mutableLongStateOf(sync.verifyCodeSentAt) }
    var problem by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    fun check() {
        if (boxes.code.length < codeLength || busy) return
        busy = true; problem = null; boxes.checking()
        scope.launch {
            problem = sync.verifyEmail(boxes.code)
            if (problem == null) { boxes.right(); ui.close(screen) } else boxes.wrong()
            busy = false
        }
    }
    fun again() {
        busy = true; problem = null
        scope.launch { problem = sync.sendVerifyCode(); sentAt = sync.verifyCodeSentAt; busy = false }
    }
    Page("Verify Email", moves = false, keepsKeyboard = true) {
        item {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                CodePage(address, boxes, problem) { problem = null; check() }
                BigButton("Verify Email", Modifier.padding(top = 20.dp, bottom = 8.dp), enabled = boxes.code.length == codeLength && !busy) { check() }
                ResendLine(sentAt, !busy, ::again)
            }
        }
    }
}

/** [old] is empty for an account made with a username. Otherwise both addresses get a code, and both are needed. */
@Composable
private fun EmailPage(old: String) {
    val ui = LocalUi.current
    val screen = LocalScreen.current
    val sync = Sync.get(LocalContext.current)
    val scope = rememberCoroutineScope()
    val unlock = rememberUnlock()
    var typed by remember { mutableStateOf(sync.state.value.typedEmail.orEmpty()) }
    /** Where the codes went, and which of those were right already. */
    var new by remember { mutableStateOf<String?>(null) }
    var sentAt by remember { mutableLongStateOf(0) }
    var confirmed by remember { mutableStateOf(setOf<String>()) }
    var problem by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val title = if (old.isEmpty()) "Add Email" else "Change Email"
    fun send(address: String) {
        busy = true
        scope.launch {
            problem = sync.changeEmail(address)
            busy = false
            if (problem == null) { new = address; sentAt = System.currentTimeMillis(); confirmed = emptySet() }
        }
    }
    fun check(code: String, address: String) {
        if (busy) return
        busy = true
        scope.launch {
            val answer = if (old.isEmpty()) sync.addEmail(address, code).let { failed -> problem = failed; failed == null }
                else sync.confirmEmailChange(code, address).fold({ problem = null; if (!it) confirmed = confirmed + address; it }, { problem = (it as? CloudError)?.message ?: "Something went wrong. Please try again."; false })
            busy = false
            if (answer) ui.close(screen)
        }
    }
    val sent = new
    FormPage(title, save = if (sent == null) "Send Code" else null, enabled = !busy, onSave = {
        val address = EmailAddress.clean(typed)
        problem = if (address.isEmpty()) "Enter your new email." else if (!EmailAddress.isValid(address)) CloudError.explain("email_address_invalid") else if (EmailAddress.key(address) == EmailAddress.key(old)) "That's already your email address." else null
        if (problem == null) unlock(title) { send(address) }
    }) {
        if (sent == null) Column {
            Section(footer = if (old.isEmpty()) "We send a code to it." else "We send a code to it, and one to $old.") {
                Plain(typed, "New email", ContentType.EmailAddress) { typed = it }
            }
            MeantAddress(typed) { typed = it }
        } else {
            for (address in listOf(old, sent)) if (address.isNotEmpty()) Section("Code sent to $address") {
                if (address in confirmed) FormText("Confirmed", c.income, F.body) else {
                    var code by remember(sentAt) { mutableStateOf("") }
                    Plain(code, "6-digit code", ContentType.SmsOtpCode, KeyboardType.Number) { val digits = codeDigits(it); if (digits != code) { code = digits; if (digits.length == codeLength) check(digits, address) } }
                }
            }
            SendAgain(sentAt, !busy) { send(sent) }
        }
        problem?.let { Problem(it) }
        if (busy) Note(if (sent == null) "Sending…" else "Checking…", Modifier.padding(horizontal = 16.dp))
    }
}
