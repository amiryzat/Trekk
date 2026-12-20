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
    val review get() = transactions.filter { it.status == Status.NEEDS_REVIEW }
}

/** The only place that writes, like Repository on iOS. Uses Android's own SQLite. */
class Store private constructor(context: Context) : SQLiteOpenHelper(context, "trekk.db", null, 1) {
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

    override fun onConfigure(db: SQLiteDatabase) = db.setForeignKeyConstraintsEnabled(true)

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE accounts(id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE, provider TEXT NOT NULL, starting_sen INTEGER NOT NULL, created_at INTEGER NOT NULL)")
        db.execSQL("CREATE TABLE categories(id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE)")
        db.execSQL("""CREATE TABLE transactions(id TEXT PRIMARY KEY, type TEXT, amount_sen INTEGER, occurred_at INTEGER NOT NULL,
            account_id TEXT NOT NULL REFERENCES accounts(id), destination_id TEXT REFERENCES accounts(id),
            category_id TEXT REFERENCES categories(id), merchant TEXT, note TEXT, source TEXT NOT NULL, status TEXT NOT NULL,
            method TEXT, raw_text TEXT, review_reason TEXT, auto_category INTEGER NOT NULL,
            created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)""")
        db.execSQL("CREATE TABLE apps(package TEXT PRIMARY KEY, label TEXT NOT NULL, account_id TEXT NOT NULL REFERENCES accounts(id), linked_at INTEGER NOT NULL, last_alert_at INTEGER)")
        // Which alerts were handled, as a hash: the text itself is only ever kept on review items.
        db.execSQL("CREATE TABLE seen(package TEXT NOT NULL, hash TEXT NOT NULL, at INTEGER NOT NULL)")
        db.execSQL("CREATE INDEX seen_key ON seen(package, hash)")
        for (name in CategoryRules.defaultCategories) {
            db.insertOrThrow("categories", null, ContentValues().apply { put("id", newId()); put("name", name) })
        }
    }

    override fun onUpgrade(db: SQLiteDatabase, old: Int, new: Int) = error("No migration from $old to $new")

    // ponytail: every read loads everything. Fine for one person's data; add queries if lists get slow.
    fun snapshot(): Snapshot = readableDatabase.let { db ->
        Snapshot(
            db.all("SELECT * FROM accounts ORDER BY name") {
                Account(str("id")!!, str("name")!!, Provider.valueOf(str("provider")!!), long("starting_sen")!!, long("created_at")!!)
            },
            db.all("SELECT * FROM categories ORDER BY name") { Category(str("id")!!, str("name")!!) },
            db.all("SELECT * FROM transactions ORDER BY occurred_at DESC, created_at DESC") {
                Transaction(str("id")!!, str("type")?.let(TransactionType::valueOf), long("amount_sen"), long("occurred_at")!!,
                    str("account_id")!!, str("destination_id"), str("category_id"), str("merchant"), str("note"),
                    Source.valueOf(str("source")!!), Status.valueOf(str("status")!!), str("method")?.let(PaymentMethod::valueOf),
                    str("raw_text"), str("review_reason"), long("auto_category") == 1L, long("created_at")!!, long("updated_at")!!)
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

            val account = data.accounts.first { it.id == app.accountId }
            val now = System.currentTimeMillis()
            val result = when (val outcome = AlertPipeline.decide(alert, app.label, account, data.transactions, data.categories)) {
                Outcome.Ignore -> null
                is Outcome.Review -> Transaction(newId(), null, null, occurredAt, account.id, source = Source.NOTIFICATION,
                    status = Status.NEEDS_REVIEW, rawText = "$title\n$body".trim(), reviewReason = outcome.reason, createdAt = now, updatedAt = now)
                is Outcome.Log -> Transaction(newId(), outcome.type, outcome.amountSen, occurredAt, account.id, null,
                    outcome.categoryId, outcome.merchant, source = Source.NOTIFICATION, method = outcome.method,
                    autoCategory = outcome.categoryId != null, createdAt = now, updatedAt = now)
                is Outcome.Pair -> outcome.transfer.copy(updatedAt = now)
            }
            result?.also { db.put(it) }
        }
    }

    /** Adds or edits a transaction by hand, which confirms it. Returns what's wrong, or null when saved. */
    fun save(t: Transaction): String? {
        val clean = t.copy(merchant = t.merchant.clean(), note = t.note.clean(), status = Status.CONFIRMED,
            reviewReason = null, autoCategory = false, updatedAt = System.currentTimeMillis())
        Ledger.problem(clean)?.let { return it }
        write { it.put(clean) }
        return null
    }

    /** Rows holding notification text are hidden instead of erased: the text is needed to write parsers. */
    fun delete(t: Transaction) = write<Unit> { db ->
        if (t.rawText != null) db.put(t.copy(status = Status.DISCARDED, updatedAt = System.currentTimeMillis()))
        else db.delete("transactions", "id=?", arrayOf(t.id))
    }

    fun saveAccount(id: String?, name: String, provider: Provider, startingSen: Long): String? {
        val clean = name.clean() ?: return "Enter a name."
        if (clean.length > 60) return "Use 60 characters or fewer."
        return write { db ->
            if (db.all("SELECT 1 AS x FROM accounts WHERE name=? COLLATE NOCASE AND id<>?", clean, id ?: "") { true }.isNotEmpty())
                return@write "You already have an account with this name."
            val values = ContentValues().apply { put("name", clean); put("provider", provider.name); put("starting_sen", startingSen) }
            if (id != null) db.update("accounts", values, "id=?", arrayOf(id))
            else db.insertOrThrow("accounts", null, values.apply { put("id", newId()); put("created_at", System.currentTimeMillis()) })
            null
        }
    }

    fun deleteAccount(id: String): String? = write { db ->
        val used = db.all("SELECT 1 AS x FROM transactions WHERE account_id=? OR destination_id=? LIMIT 1", id, id) { true }
        if (used.isNotEmpty()) return@write "This account has transactions. Move or delete them first."
        db.delete("apps", "account_id=?", arrayOf(id))
        db.delete("accounts", "id=?", arrayOf(id))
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
        return result
    }

    private fun SQLiteDatabase.put(t: Transaction) {
        val values = ContentValues().apply {
            put("id", t.id); put("type", t.type?.name); put("amount_sen", t.amountSen); put("occurred_at", t.occurredAt)
            put("account_id", t.accountId); put("destination_id", t.destinationId); put("category_id", t.categoryId)
            put("merchant", t.merchant); put("note", t.note); put("source", t.source.name); put("status", t.status.name)
            put("method", t.method?.name); put("raw_text", t.rawText); put("review_reason", t.reviewReason)
            put("auto_category", if (t.autoCategory) 1 else 0); put("created_at", t.createdAt); put("updated_at", t.updatedAt)
        }
        insertWithOnConflict("transactions", null, values, SQLiteDatabase.CONFLICT_REPLACE).also { check(it != -1L) }
    }
}

fun newId(): String = UUID.randomUUID().toString()
private fun String?.clean(): String? = this?.trim()?.takeIf { it.isNotEmpty() }
private fun Cursor.str(column: String): String? = getColumnIndexOrThrow(column).let { if (isNull(it)) null else getString(it) }
private fun Cursor.long(column: String): Long? = getColumnIndexOrThrow(column).let { if (isNull(it)) null else getLong(it) }
private fun <T> SQLiteDatabase.all(sql: String, vararg args: String, read: Cursor.() -> T): List<T> =
    rawQuery(sql, args).use { c -> buildList { while (c.moveToNext()) add(c.read()) } }
