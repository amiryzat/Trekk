package com.amiryzat.trekk

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.amiryzat.trekk.domain.DebtLedger
import com.amiryzat.trekk.domain.Direction
import com.amiryzat.trekk.domain.Ledger
import com.amiryzat.trekk.domain.Money
import com.amiryzat.trekk.ui.dayText
import org.json.JSONObject
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import java.util.concurrent.Executors

/**
 * PayLater due dates, money the user borrowed, and the end of the iPhone's 7 days, at 09:00 Kuala Lumpur time. One alarm waits for the next reminder; when it goes off, the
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
                // An alarm: the other phone may have said something since Trekk was last open, such as a new end date.
                if (intent.action == null) Sync.get(context).nowAndWait()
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

        private class Alert(val at: Long, val id: Int, val title: String, val text: String, val open: String?)

        /** Android never stops opening. It says when the iPhone will, on the same days as the iPhone (`RenewReminder.swift`). */
        private fun iPhone(book: Book): List<Alert> {
            val ends = book[Kinds.items].values.firstOrNull { it.kind == "renewal" }
                ?.let { runCatching { JSONObject(it.data).appleMs("expiry") }.getOrNull() } ?: return emptyList()
            return listOf(3L, 1L).map { days ->
                val at = Ledger.day(ends).minusDays(days).atTime(9, 0).atZone(Ledger.zone).toInstant().toEpochMilli()
                Alert(at, "renew".hashCode(), "Trekk on your iPhone stops opening ${inDays(Ledger.day(ends))}",
                    "It works until ${Ledger.day(ends).dayText}. Open your Mac on the same Wi-Fi and unlock the iPhone, and it renews itself within an hour.", null)
            }
        }

        /** Said from today, so that an alert that comes late, after the phone was off, is still right. */
        private fun inDays(date: LocalDate) = ChronoUnit.DAYS.between(Ledger.today(), date).let { if (it == 1L) "tomorrow" else if (it > 1) "in $it days" else "today" }

        /** Every alert still to come after [from]: unpaid bills, money borrowed and the iPhone's end. */
        private fun after(from: Long, book: Book): List<Alert> = (iPhone(book) + bills(book) + owed(book)).filter { it.at > from }

        /** [first] days before the due date, on the day before and on the day itself, as on the iPhone (`PayLaterReminders`). One id,
         *  so the later one takes the earlier one's place. */
        private fun due(date: LocalDate, first: Int, id: String, text: String, open: String?) = setOf(first, minOf(first, 1), 0).map { days ->
            Alert(date.minusDays(days.toLong()).atTime(9, 0).atZone(Ledger.zone).toInstant().toEpochMilli(), id.hashCode(),
                if (date.isBefore(Ledger.today())) "Payment overdue" else "Payment due ${inDays(date)}", text, open)
        }

        /** Every unpaid bill with reminders on. */
        private fun bills(book: Book): List<Alert> {
            val settings = book.payLaterAccounts.associateBy { it.id }
            return book.ledger.bills.flatMap { bill ->
                val account = settings[bill.id.accountId]?.takeIf { it.remindersOn && bill.remainingSen > 0 } ?: return@flatMap emptyList()
                due(bill.due, account.reminderDaysBefore, "bill ${bill.id}",
                    "${book.account(bill.id.accountId)?.name ?: "PayLater"} · ${bill.due.dayText} · ${Money.format(bill.remainingSen)} left to pay${if (bill.hasEstimate) ", including an estimate" else ""}.", "debt")
            }
        }

        /** Money borrowed in Who Owes Who, with a date to pay it back by. */
        private fun owed(book: Book): List<Alert> {
            val ledger = DebtLedger(book.items(DebtType), book.confirmed)
            return ledger.debts.flatMap { debt ->
                val date = debt.due?.takeIf { debt.direction == Direction.BORROWED && ledger.leftSen(debt) > 0 } ?: return@flatMap emptyList()
                due(date, 3, "owed ${debt.id}", "${debt.person} · ${date.dayText} · ${Money.format(ledger.leftSen(debt))} left to pay.", null)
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

        private fun opens(context: Context, page: String?) = PendingIntent.getActivity(context, page.hashCode(),
            Intent(context, MainActivity::class.java).setAction("com.amiryzat.trekk.OPEN_${page.orEmpty()}").putExtra("open", page), PendingIntent.FLAG_IMMUTABLE)

        private fun show(context: Context, book: Book) {
            val now = System.currentTimeMillis()
            val prefs = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)
            val from = prefs.getLong(lastKey, now)
            prefs.edit().putLong(lastKey, now).apply()
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel("reminders", "Reminders", NotificationManager.IMPORTANCE_DEFAULT))
            if (Sync.isSignedOut(context)) return
            for (alert in after(from, book)) if (alert.at <= now) manager.notify(alert.id, Notification.Builder(context, "reminders").setSmallIcon(R.drawable.ic_notify)
                .setContentTitle(alert.title).setContentText(alert.text)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setStyle(Notification.BigTextStyle().bigText(alert.text))
                .setContentIntent(opens(context, alert.open)).setAutoCancel(true).build())
        }
    }
}
