package com.amiryzat.trekk

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import com.amiryzat.trekk.domain.*
import kotlin.math.abs

/** What Trekk says after a payment alert. */
object Notices {
    const val openAutomation = "automation"

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java).apply {
        // Android keeps a channel's importance for good, so showing on top of the screen needed a new channel.
        deleteNotificationChannel("logged")
        createNotificationChannel(NotificationChannel("payments", "Logged payments", NotificationManager.IMPORTANCE_HIGH))
    }

    private fun build(context: Context, title: String, text: String, open: String? = null, channel: String = "payments") = Notification.Builder(context, channel).setSmallIcon(R.drawable.ic_notify)
        .setContentTitle(title).setContentText(text).setAutoCancel(true)
        .setContentIntent(PendingIntent.getActivity(context, open.hashCode(), Intent(context, MainActivity::class.java).putExtra("open", open), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))

    fun text(book: Book, t: Transaction): Pair<String, String> {
        fun name(id: String?) = book.account(id)?.name.orEmpty()
        val amount = t.amountSen?.let { "RM " + Money.format(it).drop(2) }
        return when {
            t.status == Status.NEEDS_REVIEW && t.reviewReason == FuelHold.waitingReason -> "Needs review" to "Setel charged $amount. Waiting for your bank's alert."
            t.status == Status.NEEDS_REVIEW -> "Needs review" to "A payment alert from ${name(t.accountId)} couldn't be read"
            t.type == TransactionType.TRANSFER -> "Saved as a transfer ✓ $amount" to "${name(t.accountId)} → ${name(t.destinationId)}"
            else -> "Logged $amount" to listOfNotNull(t.merchant, name(t.accountId), ticked(t), "added to Paybacks".takeIf { t.extra.personId != null && t.extra.linkedPerson == true }).joinToString(" · ")
        }
    }

    private fun ticked(t: Transaction): String? {
        val count = t.planParts.size.takeIf { it > 0 } ?: if (t.extra.matchedPayment != null && t.payLaterPurchaseId != null) 1 else return null
        return "$count instalment${if (count == 1) "" else "s"} marked paid"
    }

    fun logged(context: Context, book: Book, t: Transaction) {
        val manager = manager(context)
        // An alert that turned out to be the other half, or the final price of this payment, has nothing left to review.
        val used = if (t.type == TransactionType.TRANSFER) OwnTransfers.halfReason else FuelHold.doneReason
        book.transactions.filter { it.status == Status.DISCARDED && it.reviewReason == used }.forEach { manager.cancel(it.id.hashCode()) }
        val (title, text) = text(book, t)
        // Same id as the transaction, so a transfer replaces the notification of its first half.
        manager.notify(t.id.hashCode(), build(context, title, text).build())
    }

    /** The same id for each budget, so a higher level replaces the lower one. */
    fun budget(context: Context, id: String, text: Pair<String, String>) = manager(context).run {
        createNotificationChannel(NotificationChannel("budgets", "Budget alerts", NotificationManager.IMPORTANCE_DEFAULT))
        val notice = build(context, text.first, text.second, "budget:$id", "budgets")
            .setStyle(Notification.BigTextStyle().bigText(text.second))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
        cancel("budget $id".hashCode()) // A prior release used an untagged notification.
        notify("budget:$id", 0, notice.build())
    }

    /** Android tells Trekk when a new version has replaced it, also while Trekk is closed. */
    @Synchronized fun updated(context: Context) {
        val buildNumber = context.packageManager.getPackageInfo(context.packageName, 0).longVersionCode
        val prefs = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)
        ReleaseNotes.seedAcknowledgement(context, prefs)
        if (prefs.getLong("trekk.update.build", 0) >= buildNumber) return
        prefs.edit().putLong("trekk.update.build", buildNumber).apply()
        manager(context).run {
            createNotificationChannel(NotificationChannel("updates", "App updates", NotificationManager.IMPORTANCE_DEFAULT))
            notify("updated".hashCode(), build(context, "Trekk updated", "Build $buildNumber is ready to use.", channel = "updates").build())
        }
    }

    /** After a sync: a notification still showing one half of what another phone's alert turned into a transfer says so now. */
    fun refresh(context: Context, before: Book, after: Book) {
        val manager = manager(context)
        val shown = manager.activeNotifications.map { it.id }.toSet()
        for ((old, new) in changed(before, after, shown)) {
            manager.cancel(old.id.hashCode())
            if (new != null) logged(context, after, new)
        }
    }

    /** Payments with a notification in [shown] that are gone or became a transfer, with that transfer. */
    fun changed(before: Book, after: Book, shown: Set<Int>): List<Pair<Transaction, Transaction?>> = before.transactions.filter { it.id.hashCode() in shown && it.type != TransactionType.TRANSFER }.mapNotNull { old ->
        val now = after[Kinds.transactions][old.id]
        when {
            now?.type == TransactionType.TRANSFER -> old to now
            now != null && now.status != Status.DISCARDED -> null
            else -> old to after.transactions.filter { it.type == TransactionType.TRANSFER && before[Kinds.transactions][it.id]?.type != TransactionType.TRANSFER &&
                old.accountId in listOf(it.accountId, it.destinationId) && (old.amountSen == null || old.amountSen == it.amountSen) && abs(it.occurredAt - old.occurredAt) <= AlertPipeline.transferWindowMs }
                .minByOrNull { abs(it.occurredAt - old.occurredAt) }
        }
    }

    // MARK: A bank app that isn't linked

    /** An app the user has an account for is paying or receiving, and nothing is logged. Saying nothing would leave half a transfer. */
    fun askToLink(context: Context, store: Store, app: String, alert: String, posted: Long) {
        if (NotificationFilter.isOtp(alert) || !NotificationParser.mentionsMoney(alert) || Unlinked.since(context, app) == Unlinked.never) return
        val label = try { context.packageManager.run { getApplicationLabel(getApplicationInfo(app, 0)) }.toString() } catch (_: android.content.pm.PackageManager.NameNotFoundException) { return }
        val bank = Provider.fromAppName(label) ?: return
        val accounts = store.book().payable.filter { it.provider == bank }
        if (accounts.isEmpty()) return
        val manager = manager(context)
        if (manager.activeNotifications.any { it.id == app.hashCode() }) return // it already covers this one: see Unlinked
        Unlinked.missed(context, app, posted)
        fun button(text: String, account: Account?) = Notification.Action.Builder(null, text, PendingIntent.getBroadcast(context, 0,
            Intent(context, LinkApp::class.java).setData(Uri.fromParts(if (account == null) "never" else "link", app, null)).putExtra("label", label).putExtra("account", account?.id), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)).build()
        val notice = build(context, "$label isn't linked", "Its payments aren't being logged. Tap to link it.", openAutomation)
        accounts.singleOrNull()?.let { notice.addAction(button("Link to ${it.name}", it)) }
        manager.notify(app.hashCode(), notice.addAction(button("Don't ask again", null)).build())
    }
}

/** When each unlinked bank app's first missed alert came, so linking it can still log that one. */
object Unlinked {
    const val never = -1L
    private const val dayMs = 24 * 60 * 60_000L
    private fun prefs(context: Context) = Store.get(context).settings
    private fun key(app: String) = "trekk.unlinked.$app"

    fun since(context: Context, app: String): Long? = prefs(context).getLong(key(app), 0).takeIf { it == never || it > System.currentTimeMillis() - dayMs }
    fun missed(context: Context, app: String, posted: Long) { if (since(context, app) == null) prefs(context).edit().putLong(key(app), posted).apply() }
    fun neverAsk(context: Context, app: String) = prefs(context).edit().putLong(key(app), never).apply()

    /** After the app was linked with [since]: its missed alerts that are still on screen are logged now. */
    fun linked(context: Context, app: String) {
        prefs(context).edit().remove(key(app)).apply()
        context.getSystemService(NotificationManager::class.java).cancel(app.hashCode())
        BankListener.reread()
    }
}

/** The buttons on "… isn't linked". */
class LinkApp : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = intent.data?.schemeSpecificPart ?: return
        if (intent.data?.scheme == "never") {
            Unlinked.neverAsk(context, app)
            return context.getSystemService(NotificationManager::class.java).cancel(app.hashCode())
        }
        val pending = goAsync()
        Thread {
            try {
                val since = Unlinked.since(context, app)?.takeIf { it != Unlinked.never }
                Store.get(context).write { if (book.account(intent.getStringExtra("account")) != null) linkApp(app, intent.getStringExtra("label").orEmpty(), intent.getStringExtra("account")!!, since ?: now) }
                Unlinked.linked(context, app)
            } finally { pending.finish() }
        }.start()
    }
}
