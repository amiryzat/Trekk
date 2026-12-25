package com.amiryzat.trekk

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import java.util.concurrent.Executors

/**
 * Android's version of the Shortcuts automation. The system starts this once the user allows notification access
 * and calls it for every notification, with the phone locked or Trekk closed.
 */
class BankListener : NotificationListenerService() {
    companion object {
        // One thread, so two alerts arriving together are handled in order and can pair as a transfer.
        private val worker = Executors.newSingleThreadExecutor()

        fun isAllowed(context: Context): Boolean =
            android.provider.Settings.Secure.getString(context.contentResolver, "enabled_notification_listeners").orEmpty()
                .split(":").any { ComponentName.unflattenFromString(it) == ComponentName(context, BankListener::class.java) }

        @Volatile private var live: BankListener? = null
        /** Reads the alerts still on screen, for an app that was just linked. Handled ones are skipped. */
        fun reread() { live?.readAll() }
    }

    /** Catches alerts still on screen that arrived while the phone had stopped Trekk. Handled ones are skipped. */
    override fun onListenerConnected() {
        live = this
        Sync.get(this).schedule() // so payments logged while Trekk is closed are uploaded too
        readAll()
    }

    override fun onListenerDisconnected() { live = null }

    private fun readAll() = try { activeNotifications.orEmpty().sortedBy { it.postTime }.forEach(::onNotificationPosted) }
        catch (_: SecurityException) {} // access was just taken away

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (sbn.packageName == packageName) return
        val extras = sbn.notification.extras
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val body = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.takeIf { it.isNotBlank() }
            ?: extras.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty()
        if (title.isBlank() && body.isBlank()) return
        val app = sbn.packageName
        val posted = sbn.postTime
        // `when` stays the same if an app re-posts an alert. Ignore it if unset or in the future.
        val at = sbn.notification.`when`.takeIf { it in 1..posted } ?: posted
        worker.execute {
            try {
                val store = Store.get(this)
                if (store.book().apps.none { it.packageName == app }) return@execute Notices.askToLink(this, store, app, "$title\n$body", posted)
                store.handle(app, title, body, at, posted)?.let {
                    Notices.logged(this, store.book(), it)
                    BudgetAlerts.check(this, store)
                    Sync.get(this).again()
                }
            } catch (e: Exception) {
                Log.e("Trekk", "Alert not handled: ${e.javaClass.simpleName}") // never the text
            }
        }
    }
}
