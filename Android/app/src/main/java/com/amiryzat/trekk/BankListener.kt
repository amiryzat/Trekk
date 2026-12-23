package com.amiryzat.trekk

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import com.amiryzat.trekk.domain.Money
import com.amiryzat.trekk.domain.OwnTransfers
import com.amiryzat.trekk.domain.Status
import com.amiryzat.trekk.domain.TransactionType
import com.amiryzat.trekk.domain.Transaction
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
    }

    /** Catches alerts still on screen that arrived while the phone had stopped Trekk. Handled ones are skipped. */
    override fun onListenerConnected() {
        Sync.get(this).schedule() // so payments logged while Trekk is closed are uploaded too
        activeNotifications.orEmpty().sortedBy { it.postTime }.forEach(::onNotificationPosted)
    }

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
                Store.get(this).handle(app, title, body, at, posted)?.let(::confirm)
            } catch (e: Exception) {
                Log.e("Trekk", "Alert not handled: ${e.javaClass.simpleName}") // never the text
            }
        }
    }

    private fun confirm(t: Transaction) {
        val account = Store.get(this).book().account(t.accountId)?.name.orEmpty()
        val (title, text) = when {
            t.status == Status.NEEDS_REVIEW -> "Needs review" to "A payment alert from $account couldn't be read"
            t.type == TransactionType.TRANSFER -> "Transfer ${Money.format(t.amountSen!!)}" to "Between your own accounts"
            else -> "Logged ${Money.format(t.amountSen!!)}" to listOfNotNull(t.merchant, account).joinToString(" · ")
        }
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel("logged", "Logged payments", NotificationManager.IMPORTANCE_DEFAULT))
        val open = PendingIntent.getActivity(this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        // An unread alert that turned out to be the other half has nothing left to review.
        if (t.type == TransactionType.TRANSFER) Store.get(this).book().transactions.filter { it.reviewReason == OwnTransfers.halfReason }.forEach { manager.cancel(it.id.hashCode()) }
        // Same id as the transaction, so a transfer replaces the notification of its first half.
        manager.notify(t.id.hashCode(), Notification.Builder(this, "logged").setSmallIcon(R.drawable.ic_trekk)
            .setContentTitle(title).setContentText(text).setContentIntent(open).setAutoCancel(true).build())
    }
}
