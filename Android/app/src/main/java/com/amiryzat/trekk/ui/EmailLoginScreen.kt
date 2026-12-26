package com.amiryzat.trekk.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.amiryzat.trekk.CloudError
import com.amiryzat.trekk.Sync
import com.amiryzat.trekk.domain.EmailAddress
import com.amiryzat.trekk.domain.PasswordRules
import com.amiryzat.trekk.domain.Username
import kotlinx.coroutines.delay

// The pages for signing up and for a forgotten password. [Welcome] holds what was typed, and the one main button.

/** A page of the sign-in page: its title, then the fields. [Welcome] puts the button right under it and scrolls them together. */
@Composable
private fun StepPage(title: String, line: String? = null, content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        Column(Modifier.padding(vertical = 12.dp), Arrangement.spacedBy(8.dp)) {
            Text(title, Modifier.semantics { heading() }, style = F.largeTitle, color = c.text)
            if (line != null) Text(line, style = F.body, color = c.muted)
        }
        content()
    }

@Composable
private fun rememberFirstField() = remember { FocusRequester() }.also { LaunchedEffect(Unit) { it.requestFocus() } }

@Composable
fun EmailStep(title: String, address: String, setAddress: (String) -> Unit, send: () -> Unit, wrong: String?) = StepPage(title) {
    Field("Email", address, "you@example.com", KeyboardType.Email, ContentType.EmailAddress, Modifier.focusRequester(rememberFirstField()), wrong, onDone = send, onChange = setAddress)
    MeantAddress(address, setAddress)
}

/** Three parts, filled up to the page that is open. */
@Composable
fun SignUpProgress(part: Int) = Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "Step $part of 3" }, Arrangement.spacedBy(6.dp)) {
    for (number in 1..3) {
        val filled by animateFloatAsState(if (number <= part) 1f else 0f, tween(420), label = "part")
        val track = c.raised
        val fill = c.actionFill
        Box(Modifier.weight(1f).height(4.dp).clip(CircleShape).drawBehind { drawRect(track); drawRect(fill, size = Size(size.width * filled, size.height)) })
    }
}

/** Offered, never filled in by itself. */
@Composable
fun MeantAddress(address: String, use: (String) -> Unit) {
    val meant = EmailAddress.suggestion(address) ?: return
    Link(buildAnnotatedString {
        withStyle(SpanStyle(c.muted, fontWeight = FontWeight.Normal)) { append("Did you mean ") }
        append(meant)
        withStyle(SpanStyle(c.muted, fontWeight = FontWeight.Normal)) { append("?") }
    }, true, 44.dp) { use(meant) }
}

const val codeLength = 6
/** A code can be pasted with spaces or dashes in it. */
fun codeDigits(typed: String) = typed.filter { it in '0'..'9' }.take(codeLength)

/** Whole seconds until another email can go out: the server sends one a minute. */
@Composable
fun secondsLeft(sentAt: Long): Long {
    fun left() = ((sentAt + 60_999 - System.currentTimeMillis()) / 1000).coerceIn(0, 60)
    var left by remember(sentAt) { mutableLongStateOf(left()) }
    LaunchedEffect(sentAt) { while (left > 0) { delay(250); left = left() } }
    return left
}
fun countdown(seconds: Long) = "%d:%02d".format(seconds / 60, seconds % 60)

@Composable
fun SendAgain(sentAt: Long, enabled: Boolean, again: () -> Unit) {
    val left = secondsLeft(sentAt)
    if (left > 0) Box(Modifier.heightIn(min = 44.dp).padding(horizontal = 12.dp), Alignment.Center) { Text("Send again in ${countdown(left)}", style = F.subhead, color = c.muted) }
    else Link("Send a new code", enabled, 44.dp, onClick = again)
}

/** The last part of signing up, and after a login that has no username. [later] only when choosing one didn't work, so nobody is locked out of their data. */
@Composable
fun UsernameStep(name: String, setName: (String) -> Unit, send: () -> Unit, enabled: Boolean, wrong: String?, later: (() -> Unit)?) = StepPage("Choose a username") {
    Field("Username", name, "Your username", KeyboardType.Email, ContentType.NewUsername, Modifier.focusRequester(rememberFirstField()), wrong, onDone = send, below = { NameCheck(name, wrong = wrong) }, onChange = setName)
    if (later != null) Box(Modifier.align(Alignment.CenterHorizontally)) { Link("Not now", enabled, 44.dp, onClick = later) }
}

@Composable
fun PasswordStep(title: String, password: String, setPassword: (String) -> Unit, again: String, setAgain: (String) -> Unit, send: () -> Unit, wrong: String?) = StepPage(title) {
    // Not the same, or nothing to do with the password: under the last field.
    val last = wrong == CloudError.Offline().message || wrong == offline || PasswordRules.problem(password, password) == null && password != again
    Field("Password", password, "Enter your password", KeyboardType.Password, ContentType.NewPassword, Modifier.focusRequester(rememberFirstField()), wrong.takeIf { !last }, next = true, onChange = setPassword)
    Field("Confirm password", again, "Re-enter your password", KeyboardType.Password, ContentType.NewPassword, wrong = wrong.takeIf { last }, onDone = send, onChange = setAgain)
}

/** [wrong], or what is wrong with it, or "Available" or "Taken" shortly after the last key. Nothing about [own], or when the server won't say. */
@Composable
fun NameCheck(name: String, own: String? = null, wrong: String? = null) {
    val sync = Sync.get(androidx.compose.ui.platform.LocalContext.current)
    val typed = name.trim()
    var free by remember(typed) { mutableStateOf<Boolean?>(null) }
    LaunchedEffect(typed) {
        if (Username.problem(typed) != null || typed == own) return@LaunchedEffect
        delay(400)
        free = sync.isFree(typed)
    }
    Text(wrong ?: when (free) { true -> "Available"; false -> "Taken"; null -> if (typed.isEmpty()) "" else Username.problem(typed).orEmpty() }, Modifier.padding(horizontal = 4.dp).semantics { liveRegion = LiveRegionMode.Polite },
        style = F.footnote, color = if (wrong != null || free == false) c.error else if (free == true) c.income else c.muted)
}
