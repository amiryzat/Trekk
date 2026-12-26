package com.amiryzat.trekk.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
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
import com.amiryzat.trekk.R
import com.amiryzat.trekk.Sync
import com.amiryzat.trekk.domain.EmailAddress
import com.amiryzat.trekk.domain.Username
import kotlinx.coroutines.delay

// The pages for signing up and for a forgotten password. [Welcome] holds what was typed, and the one main button.

/** A page of the sign-in page: its question, then what answers it. The links stay above the keyboard. */
@Composable
fun StepPage(title: String, line: String? = null, content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()), Arrangement.spacedBy(12.dp)) {
        Column(Modifier.padding(vertical = 12.dp), Arrangement.spacedBy(8.dp)) {
            Text(title, Modifier.semantics { heading() }, style = F.largeTitle, color = c.text)
            if (line != null) Text(line, style = F.body, color = c.muted)
        }
        content()
    }

@Composable
private fun rememberFirstField() = remember { FocusRequester() }.also { LaunchedEffect(Unit) { it.requestFocus() } }

@Composable
fun SignUpStep(address: String, setAddress: (String) -> Unit, send: () -> Unit) = StepPage("What's your email?") {
    Field(R.drawable.ic_mail, address, "Email", KeyboardType.Email, ContentType.EmailAddress, Modifier.focusRequester(rememberFirstField()), onDone = send, onChange = setAddress)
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

@Composable
fun ForgotStep(address: String, setAddress: (String) -> Unit, send: () -> Unit) = StepPage("Forgot your password?") {
    Field(R.drawable.ic_mail, address, "Email", KeyboardType.Email, ContentType.EmailAddress, Modifier.focusRequester(rememberFirstField()), onDone = send, onChange = setAddress)
    MeantAddress(address, setAddress)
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

@Composable
fun CodeStep(line: String, code: String, setCode: (String) -> Unit, send: () -> Unit, sentAt: Long, enabled: Boolean, again: () -> Unit, change: () -> Unit) = StepPage("Enter the code", line) {
    CodeField(code, setCode, send)
    Column(Modifier.align(Alignment.CenterHorizontally), horizontalAlignment = Alignment.CenterHorizontally) {
        SendAgain(sentAt, enabled, again)
        Link("Change email", enabled, 44.dp, change)
    }
}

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
    else Link("Send a new code", enabled, 44.dp, again)
}

/** After asking for a reset. Its link opens Trekk again. Codes work here too once they are switched on. */
@Composable
fun CheckEmailStep(address: String, codes: Boolean, code: String, setCode: (String) -> Unit, send: () -> Unit, sentAt: Long, enabled: Boolean, again: () -> Unit, change: () -> Unit) =
    StepPage("Check your email", "If $address can be reset by email, a link is on its way.") {
        if (codes) CodeField(code, setCode, send)
        Column(Modifier.align(Alignment.CenterHorizontally), horizontalAlignment = Alignment.CenterHorizontally) {
            if (codes) SendAgain(sentAt, enabled, again)
            Link("Change email", enabled, 44.dp, change)
        }
    }

/** The same on a page that scrolls by itself. */
@Composable
fun CodeFields(title: String, line: String, code: String, setCode: (String) -> Unit, send: () -> Unit) {
    Text(title, Modifier.semantics { heading() }, style = F.largeTitle, color = c.text)
    Text(line, style = F.body, color = c.muted)
    CodeField(code, setCode, send)
}

@Composable
private fun CodeField(code: String, setCode: (String) -> Unit, send: () -> Unit) =
    Field(R.drawable.ic_lock, code, "6-digit code", KeyboardType.Number, ContentType.SmsOtpCode, Modifier.focusRequester(rememberFirstField()), onDone = send, onChange = setCode)

/** The last part of signing up, and after a login that has no username. [later] only when choosing one didn't work, so nobody is locked out of their data. */
@Composable
fun UsernameStep(name: String, setName: (String) -> Unit, send: () -> Unit, enabled: Boolean, later: (() -> Unit)?) = StepPage("Choose a username") {
    NewName(name, setName, send)
    if (later != null) Box(Modifier.align(Alignment.CenterHorizontally)) { Link("Not now", enabled, 44.dp, later) }
}

@Composable
private fun NewName(name: String, setName: (String) -> Unit, send: () -> Unit) {
    Field(R.drawable.ic_person, name, "Username", KeyboardType.Email, ContentType.NewUsername, Modifier.focusRequester(rememberFirstField()), onDone = send, onChange = setName)
    NameCheck(name)
}

@Composable
fun PasswordStep(title: String, password: String, setPassword: (String) -> Unit, again: String, setAgain: (String) -> Unit, send: () -> Unit) = StepPage(title) {
    Field(R.drawable.ic_lock, password, "Password", KeyboardType.Password, ContentType.NewPassword, Modifier.focusRequester(rememberFirstField()), next = true, onChange = setPassword)
    Field(R.drawable.ic_lock, again, "Repeat password", KeyboardType.Password, ContentType.NewPassword, onDone = send, onChange = setAgain)
}

/** What is wrong with it, or "Available" or "Taken" shortly after the last key. Nothing about [own], or when the server won't say. */
@Composable
fun NameCheck(name: String, own: String? = null) {
    val sync = Sync.get(androidx.compose.ui.platform.LocalContext.current)
    val typed = name.trim()
    var free by remember(typed) { mutableStateOf<Boolean?>(null) }
    LaunchedEffect(typed) {
        if (Username.problem(typed) != null || typed == own) return@LaunchedEffect
        delay(400)
        free = sync.isFree(typed)
    }
    Text(when (free) { true -> "Available"; false -> "Taken"; null -> if (typed.isEmpty()) "" else Username.problem(typed).orEmpty() }, Modifier.padding(horizontal = 18.dp).semantics { liveRegion = LiveRegionMode.Polite },
        style = F.footnote, color = when (free) { true -> c.income; false -> c.error; null -> c.muted })
}
