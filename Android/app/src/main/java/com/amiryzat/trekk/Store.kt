package com.amiryzat.trekk

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.amiryzat.trekk.domain.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.update
import java.security.MessageDigest
import java.util.UUID

data class Snapshot(
    val accounts: List<Account> = emptyList(),
    val categories: List<Category> = emptyList(),
    val transactions: List<Transaction> = emptyList(),
    val apps: List<LinkedApp> = emptyList(),
) {
    val confirmed get() = transactions.filter { it.status == Status.CONFIRMED }
    /** Accounts money can be paid from here. PayLater accounts only change through plans on the iPhone. */
    val payable get() = accounts.filter { it.provider != Provider.PAYLATER }
    val review get() = transactions.filter { it.status == Status.NEEDS_REVIEW }
}

/** The only place that writes, like Repository on iOS. Uses Android's own SQLite. */
class Store private constructor(context: Context) : SQLiteOpenHelper(context, "trekk.db", null, 2) {
    companion object {
        @Volatile private var instance: Store? = null
        fun get(context: Context): Store = instance ?: synchronized(this) {
            instance ?: Store(context.applicationContext).also { instance = it }
        }

        /** The same text from the same app this close together is one alert being re-posted, not two payments. */
        const val repeatWindowMs = 10_000L
    }

    /** Goes up after every write so screens reload. */
    val version = MutableStateFlow(0)

    /** Set by [Sync]: something is waiting to be uploaded. */
    @Volatile var onQueued: () -> Unit = {}

    // References between rows are checked here, not by the database: synced rows can arrive in any order.
    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE accounts$accountColumns")
        db.execSQL("CREATE TABLE categories$categoryColumns")
        db.execSQL("""CREATE TABLE transactions(id TEXT PRIMARY KEY, type TEXT, amount_sen INTEGER, occurred_at INTEGER NOT NULL,
            account_id TEXT NOT NULL, destination_id TEXT, category_id TEXT, merchant TEXT, note TEXT, source TEXT NOT NULL,
            status TEXT NOT NULL, method TEXT, raw_text TEXT, review_reason TEXT, auto_category INTEGER NOT NULL,
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, linked_id TEXT, locked INTEGER NOT NULL DEFAULT 0, logged_by TEXT)""")
        db.execSQL("CREATE TABLE apps(package TEXT PRIMARY KEY, label TEXT NOT NULL, account_id TEXT NOT NULL, linked_at INTEGER NOT NULL, last_alert_at INTEGER)")
        // Which alerts were handled, as a hash: the text itself is only ever kept on review items.
        db.execSQL("CREATE TABLE seen(package TEXT NOT NULL, hash TEXT NOT NULL, at INTEGER NOT NULL)")
        db.execSQL("CREATE INDEX seen_key ON seen(package, hash)")
        createSyncTables(db)
        seedCategories(db)
    }

    private val accountColumns = "(id TEXT PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE, provider TEXT NOT NULL, starting_sen INTEGER NOT NULL, created_at INTEGER NOT NULL, baseline_at INTEGER)"
    private val categoryColumns = "(id TEXT PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE, created_at INTEGER NOT NULL)"

    private fun createSyncTables(db: SQLiteDatabase) {
        // One row per changed record, written in the same database transaction as the change.
        db.execSQL("CREATE TABLE outbox(tbl TEXT NOT NULL, id TEXT NOT NULL, deletion INTEGER NOT NULL, edited_at INTEGER NOT NULL, mutation_id TEXT NOT NULL, PRIMARY KEY(tbl, id))")
        // Down payments of iPhone plans, which only the iPhone app may change.
        db.execSQL("CREATE TABLE plans(id TEXT PRIMARY KEY, transaction_id TEXT)")
        db.execSQL("CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)")
    }

    private fun seedCategories(db: SQLiteDatabase) {
        val now = System.currentTimeMillis()
        for (name in CategoryRules.defaultCategories) db.insertOrThrow("categories", null, values("id" to newId(), "name" to name, "created_at" to now))
    }

    override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) {
        // 0.1 to 0.2. Duplicate names can arrive from another phone and are merged then, so UNIQUE has to go.
        val now = System.currentTimeMillis()
        db.execSQL("CREATE TABLE accounts2$accountColumns")
        db.execSQL("INSERT INTO accounts2 SELECT id, name, provider, starting_sen, created_at, NULL FROM accounts")
        db.execSQL("DROP TABLE accounts")
        db.execSQL("ALTER TABLE accounts2 RENAME TO accounts")
        db.execSQL("CREATE TABLE categories2$categoryColumns")
        db.execSQL("INSERT INTO categories2 SELECT id, name, $now FROM categories")
        db.execSQL("DROP TABLE categories")
        db.execSQL("ALTER TABLE categories2 RENAME TO categories")
        db.execSQL("ALTER TABLE transactions ADD COLUMN linked_id TEXT")
        db.execSQL("ALTER TABLE transactions ADD COLUMN locked INTEGER NOT NULL DEFAULT 0")
        db.execSQL("ALTER TABLE transactions ADD COLUMN logged_by TEXT")
        createSyncTables(db)
    }

    // ponytail: every read loads everything. Fine for one person's data; add queries if lists get slow.
    fun snapshot(): Snapshot = readableDatabase.let { db ->
        Snapshot(
            db.all("SELECT * FROM accounts ORDER BY name") {
                Account(str("id")!!, str("name")!!, Provider.valueOf(str("provider")!!), long("starting_sen")!!, long("created_at")!!, long("baseline_at"))
            },
            db.all("SELECT * FROM categories ORDER BY name") { Category(str("id")!!, str("name")!!, long("created_at")!!) },
            db.all("SELECT *, locked OR id IN (SELECT transaction_id FROM plans) AS fixed FROM transactions ORDER BY occurred_at DESC, created_at DESC") {
                Transaction(str("id")!!, str("type")?.let(TransactionType::valueOf), long("amount_sen"), long("occurred_at")!!,
                    str("account_id")!!, str("destination_id"), str("category_id"), str("merchant"), str("note"),
                    Source.valueOf(str("source")!!), Status.valueOf(str("status")!!), str("method")?.let(PaymentMethod::valueOf),
                    str("raw_text"), str("review_reason"), long("auto_category") == 1L, long("created_at")!!, long("updated_at")!!,
                    str("linked_id"), str("logged_by"), long("fixed") == 1L)
            },
            db.all("SELECT * FROM apps ORDER BY label") {
                LinkedApp(str("package")!!, str("label")!!, str("account_id")!!, long("linked_at")!!, long("last_alert_at"))
            },
        )
    }

    /**
     * Handles one notification from a linked app, all in one database transaction: it is logged and marked as seen
     * together or not at all. Returns the new transaction when there is something to tell the user.
     */
    fun handle(packageName: String, title: String, body: String, occurredAt: Long, postedAt: Long): Transaction? {
        val alert = Alert(title, body, occurredAt)
        if (AlertPipeline.isOtp(alert)) return null // before anything is read or written
        return write { db ->
            val data = snapshot()
            val app = data.apps.find { it.packageName == packageName } ?: return@write null
            if (postedAt < app.linkedAt) return@write null // history from before linking is the user's to enter
            val hash = MessageDigest.getInstance("SHA-256").digest("$title\n$body".toByteArray())
                .joinToString("") { "%02x".format(it) }
            val seen = db.all("SELECT 1 AS x FROM seen WHERE package=? AND hash=? AND ABS(at-CAST(? AS INTEGER))<CAST(? AS INTEGER) LIMIT 1",
                packageName, hash, "$occurredAt", "$repeatWindowMs") { true }
            if (seen.isNotEmpty()) return@write null
            db.insertOrThrow("seen", null, ContentValues().apply { put("package", packageName); put("hash", hash); put("at", occurredAt) })
            db.execSQL("UPDATE apps SET last_alert_at=? WHERE package=?", arrayOf<Any>(postedAt, packageName))

            val account = data.accounts.find { it.id == app.accountId } ?: return@write null
            val device = db.deviceId()
            val now = System.currentTimeMillis()
            val result = when (val outcome = AlertPipeline.decide(alert, app.label, account, data.transactions, data.categories)) {
                Outcome.Ignore -> null
                is Outcome.Review -> Transaction(newId(), null, null, occurredAt, account.id, source = Source.NOTIFICATION,
                    status = Status.NEEDS_REVIEW, rawText = "$title\n$body".trim(), reviewReason = outcome.reason, createdAt = now, updatedAt = now, loggedBy = device)
                is Outcome.Log -> Transaction(newId(), outcome.type, outcome.amountSen, occurredAt, account.id, null,
                    outcome.categoryId, outcome.merchant, source = Source.NOTIFICATION, method = outcome.method,
                    autoCategory = outcome.categoryId != null, createdAt = now, updatedAt = now, loggedBy = device)
                is Outcome.Pair -> outcome.transfer.copy(updatedAt = now)
            }
            result?.also { db.put(it) }
        }
    }

    /** Adds or edits a transaction by hand, which confirms it. Returns what's wrong, or null when saved. */
    fun save(t: Transaction): String? {
        if (t.locked) return "Change this in Trekk on your iPhone."
        val clean = t.copy(merchant = t.merchant.clean(), note = t.note.clean(), status = Status.CONFIRMED,
            reviewReason = null, autoCategory = false, updatedAt = System.currentTimeMillis())
        Ledger.problem(clean)?.let { return it }
        return write { db ->
            for (id in listOfNotNull(clean.accountId, clean.destinationId)) {
                if (db.all("SELECT 1 AS x FROM accounts WHERE id=?", id) { true }.isEmpty()) return@write "This account no longer exists. Choose another."
            }
            db.put(clean)
            null
        }
    }

    /** Rows holding notification text are hidden instead of erased: the text is needed to write parsers. */
    fun delete(t: Transaction): String? = write { db ->
        if (t.locked) return@write "Change this in Trekk on your iPhone."
        if (db.all("SELECT 1 AS x FROM transactions WHERE linked_id=? LIMIT 1", t.id) { true }.isNotEmpty())
            return@write "A refund is linked to this. Delete the refund first."
        if (t.rawText != null) db.put(t.copy(status = Status.DISCARDED, updatedAt = System.currentTimeMillis()))
        else db.remove("transactions", t.id)
        null
    }

    fun saveAccount(id: String?, name: String, provider: Provider, startingSen: Long): String? {
        val clean = name.clean() ?: return "Enter a name."
        if (clean.length > 60) return "Use 60 characters or fewer."
        return write { db ->
            if (db.all("SELECT 1 AS x FROM accounts WHERE name=? COLLATE NOCASE AND id<>?", clean, id ?: "") { true }.isNotEmpty())
                return@write "You already have an account with this name."
            val values = ContentValues().apply { put("name", clean); put("provider", provider.name); put("starting_sen", startingSen) }
            val now = System.currentTimeMillis()
            val saved = id ?: newId()
            if (id != null) db.update("accounts", values, "id=?", arrayOf(id))
            else db.insertOrThrow("accounts", null, values.apply { put("id", saved); put("created_at", now) })
            db.queue("accounts", saved, now)
            null
        }
    }

    fun deleteAccount(id: String): String? = write { db ->
        val used = db.all("SELECT 1 AS x FROM transactions WHERE account_id=? OR destination_id=? LIMIT 1", id, id) { true }
        if (used.isNotEmpty()) return@write "This account has transactions. Move or delete them first."
        db.delete("apps", "account_id=?", arrayOf(id))
        db.remove("accounts", id)
        null
    }

    /** Links a bank app to an account. Moving it to another account keeps the original start date. */
    fun link(packageName: String, label: String, accountId: String) = write<Unit> { db ->
        val values = ContentValues().apply { put("label", label); put("account_id", accountId) }
        if (db.update("apps", values, "package=?", arrayOf(packageName)) == 0) {
            db.insertOrThrow("apps", null, values.apply { put("package", packageName); put("linked_at", System.currentTimeMillis()) })
        }
    }

    fun unlink(packageName: String) = write<Unit> { it.delete("apps", "package=?", arrayOf(packageName)) }

    private fun <T> write(block: (SQLiteDatabase) -> T): T {
        val db = writableDatabase
        db.beginTransaction()
        val result = try { block(db).also { db.setTransactionSuccessful() } } finally { db.endTransaction() }
        version.update { it + 1 }
        onQueued()
        return result
    }

    // MARK: Sync

    /** For [SyncStore]: several changes that belong together, without asking for another sync. */
    fun <T> transaction(block: (SQLiteDatabase) -> T): T {
        val db = writableDatabase
        db.beginTransaction()
        val result = try { block(db).also { db.setTransactionSuccessful() } } finally { db.endTransaction() }
        version.update { it + 1 }
        return result
    }

    fun SQLiteDatabase.meta(key: String): String? = all("SELECT value FROM meta WHERE key=?", key) { str("value") }.firstOrNull()
    fun SQLiteDatabase.setMeta(key: String, value: String?) {
        if (value == null) delete("meta", "key=?", arrayOf(key))
        else insertWithOnConflict("meta", null, values("key" to key, "value" to value), SQLiteDatabase.CONFLICT_REPLACE)
    }
    fun SQLiteDatabase.deviceId(): String = meta("device") ?: newId().also { setMeta("device", it) }

    /** Queues a record for upload. Only while this phone is linked to an account, which logging out doesn't change. */
    fun SQLiteDatabase.queue(table: String, id: String, editedAt: Long, deletion: Boolean = false) {
        if (meta("user") == null) return
        insertWithOnConflict("outbox", null, values("tbl" to table, "id" to id, "deletion" to if (deletion) 1L else 0L,
            "edited_at" to editedAt, "mutation_id" to newId()), SQLiteDatabase.CONFLICT_REPLACE).also { check(it != -1L) }
    }

    fun SQLiteDatabase.remove(table: String, id: String) {
        delete(table, "id=?", arrayOf(id))
        queue(table, id, System.currentTimeMillis(), deletion = true)
    }

    fun resetCategories(db: SQLiteDatabase) = seedCategories(db)

    /** [synced]: the row came from the cloud, so it isn't queued to go back there. */
    fun SQLiteDatabase.put(t: Transaction, synced: Boolean = false) {
        val values = ContentValues().apply {
            put("id", t.id); put("type", t.type?.name); put("amount_sen", t.amountSen); put("occurred_at", t.occurredAt)
            put("account_id", t.accountId); put("destination_id", t.destinationId); put("category_id", t.categoryId)
            put("merchant", t.merchant); put("note", t.note); put("source", t.source.name); put("status", t.status.name)
            put("method", t.method?.name); put("raw_text", t.rawText); put("review_reason", t.reviewReason)
            put("auto_category", if (t.autoCategory) 1 else 0); put("created_at", t.createdAt); put("updated_at", t.updatedAt)
            put("linked_id", t.linkedId); put("logged_by", t.loggedBy); put("locked", if (t.locked) 1 else 0)
        }
        insertWithOnConflict("transactions", null, values, SQLiteDatabase.CONFLICT_REPLACE).also { check(it != -1L) }
        if (!synced) queue("transactions", t.id, t.updatedAt)
    }
}

fun newId(): String = UUID.randomUUID().toString()
fun values(vararg pairs: Pair<String, Any?>) = ContentValues().apply {
    for ((key, value) in pairs) when (value) { null -> putNull(key); is Long -> put(key, value); else -> put(key, value.toString()) }
}
private fun String?.clean(): String? = this?.trim()?.takeIf { it.isNotEmpty() }
fun Cursor.str(column: String): String? = getColumnIndexOrThrow(column).let { if (isNull(it)) null else getString(it) }
fun Cursor.long(column: String): Long? = getColumnIndexOrThrow(column).let { if (isNull(it)) null else getLong(it) }
fun <T> SQLiteDatabase.all(sql: String, vararg args: String, read: Cursor.() -> T): List<T> =
    rawQuery(sql, args).use { c -> buildList { while (c.moveToNext()) add(c.read()) } }
