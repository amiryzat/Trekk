package com.amiryzat.trekk

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.amiryzat.trekk.domain.Ledger
import com.amiryzat.trekk.domain.Money
import com.amiryzat.trekk.domain.PayLaterBill
import com.amiryzat.trekk.ui.dayText
import java.util.concurrent.Executors

/**
 * PayLater due dates at 09:00 Kuala Lumpur time. One alarm waits for the next reminder; when it goes off, the
 * records are read again, so a bill paid meanwhile stays quiet. The alarm is inexact (no extra permission) and may be some minutes late.
 */
class Reminders : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // Android forgets alarms on a restart, an update and a clock change; those broadcasts end up here too.
        if (intent.action != null && intent.action !in system) return
        if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) Notices.updated(context)
        val pending = goAsync()
        worker.execute {
            try {
                val store = Store.get(context)
                if (intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) lookBack(context, store)
                store.book().let { book -> show(context, book); schedule(context, book) }
            } finally { pending.finish() }
        }
    }

    companion object {
        private val system = setOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_TIME_CHANGED)
        private val worker = Executors.newSingleThreadExecutor()
        private const val lastKey = "reminders.shownUpTo"

        /** Right after an update, which may have taught Trekk new wordings: the alerts it couldn't read are read again. */
        private fun lookBack(context: Context, store: Store) { try {
            val read = store.write { pairOwnTransfers(); readReview().also { settleFuelHolds(); combinePlanPayments() } }
            store.book().let { book -> read.mapNotNull { book[Kinds.transactions][it] }.forEach { Notices.logged(context, book, it) } }
            if (read.isNotEmpty()) { BudgetAlerts.check(context, store); Sync.get(context).again() }
        } catch (e: Exception) { android.util.Log.e("Trekk", "Alerts not read again: ${e.javaClass.simpleName}") } } // Trekk tries again when it opens

        private class Alert(val at: Long, val id: Int, val title: String, val text: String)

        /** The next alert after [from] of each unpaid bill. */
        private fun after(from: Long, book: Book): List<Alert> = bills(book).filter { it.first > from }.map { (at, bill) ->
            Alert(at, "bill ${bill.id}".hashCode(), "PayLater bill due",
                "${book.account(bill.id.accountId)?.name ?: "PayLater"} · ${bill.due.dayText} · ${Money.format(bill.remainingSen)} left to pay${if (bill.hasEstimate) ", including an estimate" else ""}.")
        }

        /** Every unpaid bill with reminders on, and when to remind. */
        private fun bills(book: Book): List<Pair<Long, PayLaterBill>> {
            val settings = book.payLaterAccounts.associateBy { it.id }
            return book.ledger.bills.mapNotNull { bill ->
                val account = settings[bill.id.accountId]?.takeIf { it.remindersOn && bill.remainingSen > 0 } ?: return@mapNotNull null
                bill.due.minusDays(account.reminderDaysBefore.toLong()).atTime(9, 0).atZone(Ledger.zone).toInstant().toEpochMilli() to bill
            }
        }

        fun schedule(context: Context, book: Book) {
            val now = System.currentTimeMillis()
            val prefs = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)
            if (!prefs.contains(lastKey)) prefs.edit().putLong(lastKey, now).apply()
            val alarms = context.getSystemService(AlarmManager::class.java)
            val alarm = PendingIntent.getBroadcast(context, 0, Intent(context, Reminders::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val next = after(now, book).minOfOrNull { it.at } ?: return alarms.cancel(alarm)
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, alarm)
        }

        private fun show(context: Context, book: Book) {
            val now = System.currentTimeMillis()
            val prefs = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)
            val from = prefs.getLong(lastKey, now)
            prefs.edit().putLong(lastKey, now).apply()
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel("reminders", "Reminders", NotificationManager.IMPORTANCE_DEFAULT))
            val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java).setAction("com.amiryzat.trekk.OPEN_DEBT")
                .putExtra("open", "debt"), PendingIntent.FLAG_IMMUTABLE)
            if (Sync.isSignedOut(context)) return
            for (alert in after(from, book)) if (alert.at <= now) manager.notify(alert.id, Notification.Builder(context, "reminders").setSmallIcon(R.drawable.ic_notify)
                .setContentTitle(alert.title).setContentText(alert.text)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setStyle(Notification.BigTextStyle().bigText(alert.text))
                .setContentIntent(open).setAutoCancel(true).build())
        }
    }
}
