package com.amiryzat.trekk

import androidx.compose.ui.graphics.toArgb
import com.amiryzat.trekk.ui.Accent
import com.amiryzat.trekk.ui.Palette
import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import com.amiryzat.trekk.domain.Ledger
import com.amiryzat.trekk.domain.Money
import com.amiryzat.trekk.domain.RepeatCycle
import com.amiryzat.trekk.domain.startMs
import com.amiryzat.trekk.ui.show
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import java.time.YearMonth

/** This month's spending on the home screen. Drawn again after every change and at midnight. App Lock and signing out hide the amounts. */
class SpendingWidget : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == null) refresh(context) // the midnight alarm
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = refresh(context)

    private fun refresh(context: Context) {
        val pending = goAsync()
        scope.launch { try { draw(context, Store.get(context).book()) } finally { pending.finish() } }
    }

    companion object {
        const val openAdd = "add"
        private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

        fun watch(context: Context) { scope.launch { Store.current(context).filterNotNull().collectLatest { store -> store.books.filterNotNull().conflate().collect { draw(context, it) } } } }
        fun update(context: Context) { val app = context.applicationContext; scope.launch { draw(app, Store.get(app).book()) } }

        /** What is written on it: the title, the amount and the line below. */
        fun words(book: Book, month: YearMonth, hidden: Boolean): Triple<String, String, String> {
            val title = "Spent in ${month.show("MMMM")}"
            if (hidden) return Triple(title, "RM••••", "Open Trekk to see it")
            val spent = Ledger.totals(book.confirmed, month).spendingSen
            val limit = book.budgets.find { it.categoryId == null && (it.extra.cycle ?: RepeatCycle.MONTHLY) == RepeatCycle.MONTHLY && it.extra.perDay != true }?.limitSen
            return Triple(title, Money.format(spent), when { limit == null -> ""; spent > limit -> "${Money.format(spent - limit)} over budget"; else -> "${Money.format(limit - spent)} left in budget" })
        }

        private fun draw(context: Context, book: Book) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, SpendingWidget::class.java))
            if (ids.isEmpty()) return
            val dark = context.getSharedPreferences("trekk", Context.MODE_PRIVATE).getString("trekk.appearance", "dark") != "light"
            val (title, amount, note) = words(book, YearMonth.from(Ledger.today()), AppLock.isOn(context) || Sync.isSignedOut(context))
            val ink = if (dark) 0xFFF5F5F5.toInt() else 0xFF171717.toInt()
            val muted = if (dark) 0xFFA6A6A6.toInt() else 0xFF606060.toInt()
            fun open(code: Int, page: String?) = PendingIntent.getActivity(context, code, Intent(context, MainActivity::class.java).putExtra("open", page), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            manager.updateAppWidget(ids, RemoteViews(context.packageName, R.layout.widget).apply {
                setInt(android.R.id.background, "setBackgroundResource", if (dark) R.drawable.widget_dark else R.drawable.widget_light)
                setTextViewText(R.id.title, title); setTextColor(R.id.title, muted)
                setTextViewText(R.id.amount, amount); setTextColor(R.id.amount, ink)
                setTextViewText(R.id.note, note); setTextColor(R.id.note, muted)
                setViewVisibility(R.id.note, if (note.isEmpty()) android.view.View.GONE else android.view.View.VISIBLE)
                if (android.os.Build.VERSION.SDK_INT >= 31) {
                    val palette = Palette(dark, accent = Accent.read(context))
                    setColorStateList(R.id.add, "setBackgroundTintList", android.content.res.ColorStateList.valueOf(palette.actionFill.toArgb()))
                }
                setInt(R.id.add, "setColorFilter", 0xFF171717.toInt())
                setContentDescription(R.id.add, "Add transaction")
                setOnClickPendingIntent(android.R.id.background, open(10, null))
                setOnClickPendingIntent(R.id.add, open(11, openAdd))
            })
            // Not a wake-up alarm: nobody sees the widget while the phone sleeps.
            context.getSystemService(AlarmManager::class.java).set(AlarmManager.RTC, Ledger.today().plusDays(1).startMs,
                PendingIntent.getBroadcast(context, 0, Intent(context, SpendingWidget::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
        }
    }
}
