package com.amiryzat.trekk.ui

import android.app.Activity
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import com.amiryzat.trekk.*
import com.amiryzat.trekk.domain.*

@Composable
fun AppLockPage() {
    val activity = LocalActivity.current ?: return
    val ui = LocalUi.current
    var turnOn by remember { mutableStateOf(false) }
    val check = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { if (it.resultCode == Activity.RESULT_OK) AppLock.set(activity, turnOn) }
    Page("App Lock") {
        item {
            Section(footer = "Opens with your fingerprint, face or the phone's PIN, and hides Trekk in the recent apps. Screenshots of Trekk are blocked too, and the widget hides its amounts. Payments are still logged while it is locked.") {
                SwitchRow("Lock Trekk", AppLock.on) { on ->
                    val page = AppLock.check(activity, if (on) "Turn on App Lock" else "Turn off App Lock")
                    turnOn = on
                    if (page != null) check.launch(page)
                    else if (on) ui.problem = "Couldn't turn it on" to "This phone has no screen lock. Set a PIN, pattern or password in Settings first."
                    else AppLock.set(activity, false)
                }
                if (AppLock.on) Picker("Lock", listOf(0L, 60_000L, 300_000L), AppLock.delayMs, { if (it == 0L) "Immediately" else if (it == 60_000L) "After 1 minute" else "After 5 minutes" }) { AppLock.setDelay(activity, it) }
            }
        }
    }
}
