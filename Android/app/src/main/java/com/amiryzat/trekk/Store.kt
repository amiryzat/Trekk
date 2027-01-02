package com.amiryzat.trekk

import android.content.ContentValues
import android.content.Context
import android.content.SharedPreferences
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.json.JSONObject
import java.security.MessageDigest
import java.util.UUID

/**
 * One person's data, or what was recorded without an account (possible until 0.10.0): a space, with its own file and [settings]. Screens read [books];
 * every change goes through [write], like Repository on iOS. One space is open at a time. Whoever starts a piece of work asks
 * for it once with [get] and keeps it, so work that is still running never lands in someone else's data.
 */
class Store internal constructor(context: Context, /** Null keeps it in memory, for tests. */ name: String? = "trekk.db",
    /** Empty for the one from before there were several. Its file and settings stay where they always were. */
    val id: String = "") : SQLiteOpenHelper(context, name, null, 3) {
    /** What belongs to this person and not to the phone: drafts, what was shown or tried already. */
    val settings: SharedPreferences = context.getSharedPreferences(if (id.isEmpty()) "trekk" else "trekk.$id", Context.MODE_PRIVATE)

    companion object {
        private const val openKey = "trekk.space"
        private const val listKey = "trekk.spaces"
        /** Kept while Trekk runs, so a file is never opened twice. */
        private val loaded = mutableMapOf<String, Store>()
        private val opened = MutableStateFlow<Store?>(null)
        private fun phone(context: Context) = context.getSharedPreferences("trekk", Context.MODE_PRIVATE)
        private fun ids(context: Context) = phone(context).getString(listKey, "")!!.split(',')

        /** The space that is open. */
        fun get(context: Context): Store = opened.value ?: synchronized(loaded) {
            opened.value ?: space(context, phone(context).getString(openKey, "")!!).also { opened.value = it; SpendingWidget.watch(context.applicationContext) }
        }
        /** Follows a switch. Never null. */
        fun current(context: Context): StateFlow<Store?> { get(context); return opened }

        fun space(context: Context, id: String): Store = synchronized(loaded) {
            loaded.getOrPut(id) { Store(context.applicationContext, if (id.isEmpty()) "trekk.db" else "trekk.$id.db", id) }
        }
        /** The one used last comes first. */
        fun all(context: Context): List<Store> = ids(context).map { space(context, it) }

        /** Not in the list before it is opened. It logs as the same phone as the others. */
        fun create(context: Context): Store = space(context, newId()).also { it.writableDatabase.setMeta("device", space(context, "").writableDatabase.deviceId()) }

        /** Only [Sync] calls this, on its one thread. One saved value decides, so stopping halfway can't mix two people. */
        fun open(context: Context, store: Store) {
            store.book() // before anyone looks
            check(phone(context).edit().putString(openKey, store.id).putString(listKey, (listOf(store.id) + (ids(context) - store.id)).joinToString(",")).commit())
            opened.value = store
        }

        /** The same text from the same app this close together is one alert being re-posted, not two payments. */
        const val repeatWindowMs = 10_000L
    }

    /** Null until [book] has loaded it once. */
    val books = MutableStateFlow<Book?>(null)

    /** Set by [Sync]: something is waiting to be uploaded. */
    @Volatile var onQueued: () -> Unit = {}

    // References between rows are checked in code, not by the database: synced rows can arrive in any order.
    override fun onCreate(db: SQLiteDatabase) {
        createRecords(db)
        createOutbox(db)
        db.execSQL("CREATE TABLE apps(package TEXT PRIMARY KEY, label TEXT NOT NULL, account_id TEXT NOT NULL, linked_at INTEGER NOT NULL, last_alert_at INTEGER)")
        // Which alerts were handled, as a hash: the text itself is only ever kept on review items.
        db.execSQL("CREATE TABLE seen(package TEXT NOT NULL, hash TEXT NOT NULL, at INTEGER NOT NULL)")
        db.execSQL("CREATE INDEX seen_key ON seen(package, hash)")
        val now = System.currentTimeMillis()
        for (name in CategoryRules.defaultCategories) db.insertRecord(Kinds.categories, Kinds.categories.encode(CategoryRules.starter(name, now)))
    }

    private fun createRecords(db: SQLiteDatabase) = db.execSQL("CREATE TABLE records(tbl TEXT NOT NULL, id TEXT NOT NULL, json TEXT NOT NULL, PRIMARY KEY(tbl, id))")

    private fun createOutbox(db: SQLiteDatabase) {
        // One row per changed record, written in the same database transaction as the change.
        db.execSQL("CREATE TABLE outbox(tbl TEXT NOT NULL, id TEXT NOT NULL, deletion INTEGER NOT NULL, edited_at INTEGER NOT NULL, mutation_id TEXT NOT NULL, PRIMARY KEY(tbl, id))")
        db.execSQL("CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)")
    }

    override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) {
        // 0.1 had neither sync nor these columns.
        if (old < 2) {
            createOutbox(db)
            db.execSQL("ALTER TABLE accounts ADD COLUMN baseline_at INTEGER")
            db.execSQL("ALTER TABLE categories ADD COLUMN created_at INTEGER")
            db.execSQL("ALTER TABLE transactions ADD COLUMN linked_id TEXT")
            db.execSQL("ALTER TABLE transactions ADD COLUMN logged_by TEXT")
        }
        if (old < 3) toRecords(db)
    }

    /**
     * 0.2 kept three tables with only the columns it understood. Its rows are copied without the others, so
     * [Edit.receive] can tell "not known here" from "empty", and everything is downloaded again to fill them.
     */
    private fun toRecords(db: SQLiteDatabase) {
        createRecords(db)
        val now = System.currentTimeMillis()
        fun Cursor.wire(column: String) = str(column)?.lowercase()?.split("_")?.reduce { all, part -> all + part.replaceFirstChar(Char::uppercase) }
        fun row(vararg pairs: Pair<String, Any?>) = JSONObject().apply { for ((key, value) in pairs) put(key, value ?: JSONObject.NULL) }
        db.all("SELECT * FROM accounts") {
            val created = time(long("created_at")!!)
            row("id" to str("id"), "name" to str("name"), "provider" to wire("provider"), "starting_balance_sen" to long("starting_sen"),
                "balance_baseline_at" to long("baseline_at")?.let(::time), "created_at" to created, "edited_at" to created)
        }.forEach { db.insertRecord(Kinds.accounts, it) }
        db.all("SELECT * FROM categories") {
            val created = time(long("created_at") ?: now)
            row("id" to str("id"), "name" to str("name"), "created_at" to created, "edited_at" to created)
        }.forEach { db.insertRecord(Kinds.categories, it) }
        db.all("SELECT * FROM transactions") {
            row("id" to str("id"), "type" to wire("type"), "amount_sen" to long("amount_sen"), "occurred_at" to time(long("occurred_at")!!),
                "account_id" to str("account_id")?.ifEmpty { null }, "destination_account_id" to str("destination_id"), "category_id" to str("category_id"),
                "merchant" to str("merchant"), "note" to str("note"), "source" to wire("source"), "status" to wire("status"), "payment_method" to wire("method"),
                "raw_notification_text" to str("raw_text"), "review_reason" to str("review_reason"),
                "category_is_automatic" to if (str("category_id") == null) null else long("auto_category") == 1L,
                "linked_transaction_id" to str("linked_id"), "logged_by" to str("logged_by"),
                "created_at" to time(long("created_at")!!), "edited_at" to time(long("updated_at")!!))
        }.forEach { db.insertRecord(Kinds.transactions, it) }
        for (table in listOf("accounts", "categories", "transactions", "plans")) db.execSQL("DROP TABLE IF EXISTS $table")
        db.execSQL("DELETE FROM meta WHERE key LIKE 'cursor.%'")
    }

    // ponytail: everything is loaded once and kept in memory. Fine for one person's data; add queries if it gets slow.
    @Synchronized fun book(): Book = books.value ?: readableDatabase.let { db ->
        val tables = Kinds.all.associateWith { mutableMapOf<String, Record>() }
        val kinds = Kinds.all.associateBy { it.table }
        db.rawQuery("SELECT tbl, id, json FROM records", null).use { c ->
            while (c.moveToNext()) kinds[c.getString(0)]?.let { tables.getValue(it)[c.getString(1)] = it.decode(JSONObject(c.getString(2))) }
        }
        Book(tables, db.apps()).also { books.value = it }
    }

    /** One change: all of it is saved, or none. [now] is only given by tests. */
    fun <T> write(now: Long = System.currentTimeMillis(), block: Edit.() -> T): T = change(now, block).also { onQueued() }

    /** For [SyncStore]: the same, without asking for another sync. */
    @Synchronized fun <T> change(now: Long = System.currentTimeMillis(), block: Edit.() -> T): T {
        val db = writableDatabase
        val edit = Edit(db, book(), now)
        db.beginTransaction()
        val result = try { edit.block().also { db.setTransactionSuccessful() } } finally { db.endTransaction() }
        books.value = edit.book
        return result
    }

    /**
     * Handles one notification from a linked app, all in one database transaction: it is logged and marked as seen
     * together or not at all. Returns the new transaction when there is something to tell the user.
     */
    fun handle(packageName: String, title: String, body: String, occurredAt: Long, postedAt: Long): Transaction? {
        val alert = Alert(title, body, occurredAt)
        if (AlertPipeline.isOtp(alert)) return null // before anything is read or written
        val app = book().apps.find { it.packageName == packageName } ?: return null
        if (postedAt < app.linkedAt) return null // history from before linking is the user's to enter
        return write {
            val hash = MessageDigest.getInstance("SHA-256").digest("$title\n$body".toByteArray()).joinToString("") { "%02x".format(it) }
            val seen = db.all("SELECT 1 AS x FROM seen WHERE package=? AND hash=? AND ABS(at-CAST(? AS INTEGER))<CAST(? AS INTEGER) LIMIT 1",
                packageName, hash, "$occurredAt", "$repeatWindowMs") { true }
            if (seen.isNotEmpty()) return@write null
            db.insertOrThrow("seen", null, ContentValues().apply { put("package", packageName); put("hash", hash); put("at", occurredAt) })
            db.execSQL("UPDATE apps SET last_alert_at=? WHERE package=?", arrayOf<Any>(postedAt, packageName))
            appsChanged()

            val account = book.account(app.accountId) ?: return@write null
            val device = db.deviceId()
            // Repeats are told apart by when an alert came, payments by when they were made.
            val paidAt = AlertReader.time("$title\n$body", occurredAt)
            val result = when (val outcome = AlertPipeline.decide(alert.copy(occurredAt = paidAt), app.label, account, book.transactions, book.categories)) {
                Outcome.Ignore -> null
                is Outcome.Review -> Transaction(newId(), null, null, paidAt, account.id, source = Source.NOTIFICATION,
                    status = if (outcome.reason.startsWith(AlertNoise.prefix)) Status.DISCARDED else Status.NEEDS_REVIEW, rawText = "$title\n$body".trim(), reviewReason = outcome.reason, createdAt = now, updatedAt = now, loggedBy = device).let {
                    // Filled in, so it can be confirmed by hand if the bank's alert never comes.
                    if (outcome.reason == FuelHold.waitingReason) it.copy(type = TransactionType.EXPENSE, amountSen = FuelHold.charged(it.rawText!!)).let { row -> book.named(row, "Setel") } else it
                }
                is Outcome.Log -> book.suggestCategory(outcome.merchant, outcome.type).let { pick -> Transaction(newId(), outcome.type, outcome.amountSen, paidAt, account.id, source = Source.NOTIFICATION, method = outcome.method,
                    autoCategory = pick?.let { true }, createdAt = now, updatedAt = now, loggedBy = device).let { book.named(it, outcome.merchant).with(pick) } }
                is Outcome.Pair -> book.takeName(outcome.transfer, outcome.transfer).copy(updatedAt = now)
            }
            if (result == null) return@write null
            put(Kinds.transactions, result)
            if (result.status == Status.DISCARDED) return@write null // an advert is nothing to tell the user about
            val pair = pairOwnTransfers().find { it.keep == result.id || it.remove == result.id }
            if (result.status == Status.NEEDS_REVIEW && pair == null) readReview(only = result.id)
            val fuel = settleFuelHolds().find { it.payment == result.id || it.alert == result.id }
            combinePlanPayments()
            matchPaybacks()
            book[Kinds.transactions][pair?.keep ?: fuel?.payment ?: result.id]
        }
    }
}

/** One database transaction. [book] always shows what has been changed so far. */
class Edit(val db: SQLiteDatabase, private val before: Book, val now: Long) {
    private val changed = mutableMapOf<Kind<*>, MutableMap<String, Record>>()
    var book = before; private set
    /** The user's answer to [LoggedPaymentFound]: the row that is the payment, or [ANOTHER_PAYMENT]. Null asks. */
    var loggedPayment: String? = null

    private fun change(kind: Kind<*>, action: MutableMap<String, Record>.() -> Unit) {
        changed.getOrPut(kind) { before.tables[kind].orEmpty().toMutableMap() }.action()
        book = Book(before.tables + changed, book.apps)
    }

    /**
     * Saves and queues a record. When the row's last edit came from a phone whose clock is ahead, this one is stamped just
     * after it: with plain [now] it would look older, and the cloud would drop it.
     */
    fun <T : Record> put(kind: Kind<T>, record: T) {
        val old = db.record(kind, record.id)
        val before = old?.text("edited_at")?.let(::millis) ?: 0
        val mine = kind.encode(record)
        val row = old?.let { kind.patch(it, mine) } ?: mine
        var saved = record
        var edited = mine.text("edited_at")?.let(::millis) ?: now
        if (edited == now && before > now) {
            edited = before + 1
            row.put("edited_at", time(edited))
            saved = kind.decode(row)
        }
        db.insertRecord(kind, row)
        change(kind) { put(record.id, saved) }
        queue(kind, record.id, edited)
    }

    /** Saves what every phone works out by itself, without an upload. */
    fun <T : Record> putQuietly(kind: Kind<T>, record: T) = receive(kind, kind.patch(db.record(kind, record.id)!!, kind.encode(record)))

    fun remove(kind: Kind<*>, id: String) {
        // Newer than the row it removes, also when that came from a phone whose clock is ahead.
        val edited = db.record(kind, id)?.text("edited_at")?.let(::millis) ?: 0
        drop(kind, id)
        queue(kind, id, maxOf(now, edited + 1), deletion = true)
    }

    /** Removes without telling the cloud. */
    fun drop(kind: Kind<*>, id: String) {
        db.delete("records", "tbl=? AND id=?", arrayOf(kind.table, id))
        change(kind) { remove(id) }
    }

    /** A row from the cloud, kept as it was written. */
    fun receive(kind: Kind<*>, row: JSONObject) {
        val id = row.getString("id")
        db.insertRecord(kind, row)
        val record = kind.decode(row)
        change(kind) { put(id, record) }
    }

    /** Queues a record for upload. Only while this phone is linked to an account, which logging out doesn't change. */
    fun queue(kind: Kind<*>, id: String, editedAt: Long, deletion: Boolean = false) {
        if (db.meta("user") == null) return
        db.insertWithOnConflict("outbox", null, values("tbl" to kind.table, "id" to id, "deletion" to if (deletion) 1L else 0L,
            "edited_at" to editedAt, "mutation_id" to newId()), SQLiteDatabase.CONFLICT_REPLACE).also { check(it != -1L) }
    }

    /** Call after changing the apps table. */
    fun appsChanged() { book = Book(book.tables, db.apps()) }

    fun eraseEverything() {
        for (table in listOf("records", "apps", "seen", "outbox")) db.delete(table, null, null)
        changed.clear()
        for (kind in Kinds.all) changed[kind] = mutableMapOf()
        book = Book(changed.toMap(), emptyList())
    }
}

fun SQLiteDatabase.insertRecord(kind: Kind<*>, row: JSONObject) {
    insertWithOnConflict("records", null, values("tbl" to kind.table, "id" to row.getString("id"), "json" to row.toString()), SQLiteDatabase.CONFLICT_REPLACE)
        .also { check(it != -1L) }
}
fun SQLiteDatabase.record(kind: Kind<*>, id: String): JSONObject? = all("SELECT json FROM records WHERE tbl=? AND id=?", kind.table, id) { JSONObject(str("json")!!) }.firstOrNull()
private fun SQLiteDatabase.apps() = all("SELECT * FROM apps ORDER BY label") {
    LinkedApp(str("package")!!, str("label")!!, str("account_id")!!, long("linked_at")!!, long("last_alert_at"))
}
fun SQLiteDatabase.meta(key: String): String? = all("SELECT value FROM meta WHERE key=?", key) { str("value") }.firstOrNull()
fun SQLiteDatabase.setMeta(key: String, value: String?) {
    if (value == null) delete("meta", "key=?", arrayOf(key))
    else insertWithOnConflict("meta", null, values("key" to key, "value" to value), SQLiteDatabase.CONFLICT_REPLACE)
}
fun SQLiteDatabase.deviceId(): String = meta("device") ?: newId().also { setMeta("device", it) }

fun newId(): String = UUID.randomUUID().toString()
fun values(vararg pairs: Pair<String, Any?>) = ContentValues().apply {
    for ((key, value) in pairs) when (value) { null -> putNull(key); is Long -> put(key, value); else -> put(key, value.toString()) }
}
fun String?.clean(): String? = this?.trim()?.takeIf { it.isNotEmpty() }
fun Cursor.str(column: String): String? = getColumnIndexOrThrow(column).let { if (isNull(it)) null else getString(it) }
fun Cursor.long(column: String): Long? = getColumnIndexOrThrow(column).let { if (isNull(it)) null else getLong(it) }
fun <T> SQLiteDatabase.all(sql: String, vararg args: String, read: Cursor.() -> T): List<T> =
    rawQuery(sql, args).use { c -> buildList { while (c.moveToNext()) add(c.read()) } }
