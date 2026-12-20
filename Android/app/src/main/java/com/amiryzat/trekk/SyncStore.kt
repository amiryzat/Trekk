package com.amiryzat.trekk

import android.database.sqlite.SQLiteDatabase
import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.OffsetDateTime

/**
 * What sync reads from and writes to the store. No network here. Same rules as SyncRepository.swift; change both.
 * Only columns this app understands are sent, so the rest of a row (category icons, plan links) stays as the iPhone left it.
 */
class SyncStore(private val store: Store) {
    companion object {
        /** Upload order. Downloads go the other way, so what a row refers to is never older than the row. */
        val tables = listOf("accounts", "categories", "transactions")
        const val plans = "pay_later_purchases"
    }

    class Batch(val table: String, val rows: List<JSONObject>, val deletions: List<JSONObject>) {
        fun split(size: Int) = rows.chunked(size).map { Batch(table, it, emptyList()) } + deletions.chunked(size).map { Batch(table, emptyList(), it) }
        val keys get() = (rows + deletions).map { table to it.getString("id") }
        val size get() = rows.size + deletions.size
    }

    private fun <T> read(block: Store.(SQLiteDatabase) -> T): T = store.readableDatabase.let { store.block(it) }
    private fun <T> write(block: Store.(SQLiteDatabase) -> T): T = store.transaction { store.block(it) }

    val userId: String? get() = read { it.meta("user") }
    val email: String? get() = read { it.meta("email") }
    val lastSynced: Long? get() = read { it.meta("last") }?.toLong()
    val waiting: Int get() = read { db -> db.all("SELECT 1 AS x FROM outbox") { true }.size }
    fun cursor(table: String): String? = read { it.meta("cursor.$table") }
    fun finished(now: Long) = write { it.setMeta("last", now.toString()) }

    // MARK: Linking

    /** Ties this phone's data to an account and queues all of it. Only for data that belongs to that person. */
    fun link(user: String, email: String) = write { db ->
        val data = snapshot()
        // A phone with nothing on it yet takes the account's categories instead of adding the starter ones.
        if (db.meta("user") == null && data.accounts.isEmpty() && data.transactions.isEmpty()) db.setMeta("starter", "1")
        db.execSQL("DELETE FROM meta WHERE key LIKE 'cursor.%'")
        db.delete("outbox", null, null)
        db.setMeta("user", user)
        db.setMeta("email", email)
        db.execSQL("UPDATE transactions SET logged_by=? WHERE logged_by IS NULL AND source='NOTIFICATION'", arrayOf(db.deviceId()))
        for (a in data.accounts) db.queue("accounts", a.id, a.createdAt)
        for (c in data.categories) db.queue("categories", c.id, c.createdAt)
        for (t in data.transactions) db.queue("transactions", t.id, t.updatedAt)
    }

    /** Keeps the data but forgets the account, so this phone can be linked to any account later. */
    fun unlink() = write { db -> db.forget() }

    private fun SQLiteDatabase.forget() {
        delete("outbox", null, null)
        delete("meta", "key<>'device'", null)
    }

    /** Removes one person's data before another person's account is loaded. The user confirms this first. */
    fun eraseForSwitch() = write { db ->
        for (table in listOf("transactions", "accounts", "categories", "apps", "plans", "seen")) db.delete(table, null, null)
        db.forget()
    }

    fun restoreStarterCategories() = write { db -> if (snapshot().categories.isEmpty()) resetCategories(db) }

    // MARK: Upload

    fun outgoing(stuck: Set<Pair<String, String>>): List<Batch> = read { db ->
        val data = snapshot()
        val queue = db.all("SELECT * FROM outbox") {
            Triple(str("tbl")!! to str("id")!!, long("deletion") == 1L, stamp(str("id")!!, long("edited_at")!!, str("mutation_id")!!))
        }.filter { it.first !in stuck }
        fun of(table: String, deletion: Boolean) = queue.filter { it.first.first == table && it.second == deletion }.map { it.third }
        val saves = tables.map { table ->
            val rows: Map<String, JSONObject> = when (table) {
                "accounts" -> data.accounts.associate { it.id to it.row() }
                "categories" -> data.categories.associate { it.id to it.row() }
                else -> data.transactions.associate { it.id to it.row() }
            }
            Batch(table, of(table, false).mapNotNull { change -> rows[change.getString("id")]?.also { row -> change.keys().forEach { row.put(it, change.get(it)) } } }, emptyList())
        }
        (saves + tables.reversed().map { Batch(it, emptyList(), of(it, true)) }).filter { it.size > 0 }
    }

    private fun stamp(id: String, editedAt: Long, mutation: String) =
        JSONObject().put("id", id).put("edited_at", time(editedAt)).put("mutation_id", mutation)

    private fun Account.row() = JSONObject().put("name", name).put("provider", provider.wire).put("starting_balance_sen", startingSen)
        .put("created_at", time(createdAt)).put("deleted_at", JSONObject.NULL)
    private fun Category.row() = JSONObject().put("name", name).put("created_at", time(createdAt)).put("deleted_at", JSONObject.NULL)
    private fun Transaction.row() = JSONObject().nullable("type", type?.wire).nullable("amount_sen", amountSen)
        .put("occurred_at", time(occurredAt)).nullable("account_id", accountId.ifEmpty { null })
        .nullable("destination_account_id", destinationId).nullable("category_id", categoryId).nullable("merchant", merchant)
        .nullable("note", note).put("source", source.wire).put("status", status.wire).nullable("payment_method", method?.wire)
        .nullable("raw_notification_text", rawText).nullable("review_reason", reviewReason)
        .nullable("category_is_automatic", if (categoryId == null) null else autoCategory)
        .nullable("linked_transaction_id", linkedId.takeIf { type == TransactionType.REFUND }).nullable("logged_by", loggedBy)
        .put("created_at", time(createdAt)).put("deleted_at", JSONObject.NULL)

    /** A record edited again during the upload has a new mutation id and stays queued. */
    fun uploaded(batch: Batch) = write { db ->
        for (row in batch.rows + batch.deletions)
            db.delete("outbox", "tbl=? AND id=? AND mutation_id=?", arrayOf(batch.table, row.getString("id"), row.getString("mutation_id")))
    }

    // MARK: Download

    /**
     * Applies everything fetched, then tidies up, in one database transaction with the cursors. Returns false, with
     * nothing changed, when an account or category deleted elsewhere is still used here: fetch again, then
     * call with [keepUsed] to bring it back.
     */
    fun apply(remote: Map<String, JSONArray>, keepUsed: Boolean): Boolean {
        try {
            write { db ->
                val rows = { table: String -> remote[table]?.let { a -> (0 until a.length()).map(a::getJSONObject) }.orEmpty() }
                if (db.meta("starter") != null && rows("categories").isNotEmpty()) {
                    db.delete("categories", null, null)
                    db.delete("outbox", "tbl='categories'", null)
                }
                db.setMeta("starter", null)
                val before = snapshot().transactions.associateBy { it.id }
                val arrived = mutableSetOf<String>()
                for (row in rows(plans)) {
                    if (row.isNull("deleted_at")) db.insertWithOnConflict("plans", null, values("id" to row.id, "transaction_id" to row.text("down_payment_transaction_id")), SQLiteDatabase.CONFLICT_REPLACE)
                    else db.delete("plans", "id=?", arrayOf(row.id))
                }
                for (row in rows("transactions")) db.take("transactions", row) {
                    if (row.deleted) db.delete("transactions", "id=?", arrayOf(row.id))
                    else {
                        db.put(transaction(row), synced = true)
                        if (row.id !in before) arrived += row.id
                    }
                }
                val parents = listOf("accounts", "categories").flatMap { table -> rows(table).map { table to it } }
                // Live rows first, so a linked bank app can move to the account that replaced a deleted one.
                for ((table, row) in parents.sortedBy { it.second.deleted }) db.take(table, row) {
                    when {
                        !row.deleted -> db.putParent(table, row)
                        db.all("SELECT 1 AS x FROM $table WHERE id=?", row.id) { true }.isEmpty() -> {}
                        db.isUsed(table, row.id) -> {
                            if (!keepUsed) throw Held()
                            db.queue(table, row.id, System.currentTimeMillis())
                            return@take false
                        }
                        else -> {
                            if (table == "accounts") db.moveApps(row.id)
                            db.delete(table, "id=?", arrayOf(row.id))
                        }
                    }
                    true
                }
                for ((table, all) in remote) if (all.length() > 0) db.setMeta("cursor.$table", all.getJSONObject(all.length() - 1).getString("updated_at"))
                db.mergeCategories()
                db.mergeAccounts()
                db.resolveCrossPhone(arrived)
            }
        } catch (_: Held) { return false }
        return true
    }

    private class Held : Exception()

    /** Skips a row this phone changed later; that change is about to go up. [change] returns false to keep the queue. */
    private fun SQLiteDatabase.take(table: String, row: JSONObject, change: () -> Any?) {
        val mine = all("SELECT edited_at FROM outbox WHERE tbl=? AND id=?", table, row.id) { long("edited_at")!! }.firstOrNull()
        if (mine != null && mine >= millis(row.getString("edited_at"))) return
        if (change() != false) delete("outbox", "tbl=? AND id=?", arrayOf(table, row.id))
    }

    private fun SQLiteDatabase.putParent(table: String, row: JSONObject) {
        val created = millis(row.getString("created_at"))
        insertWithOnConflict(table, null, if (table == "categories") values("id" to row.id, "name" to row.getString("name"), "created_at" to created)
            else values("id" to row.id, "name" to row.getString("name"), "provider" to (fromWire<Provider>(row.text("provider")) ?: Provider.OTHER).name,
                "starting_sen" to row.getLong("starting_balance_sen"), "created_at" to created, "baseline_at" to row.text("balance_baseline_at")?.let(::millis)),
            SQLiteDatabase.CONFLICT_REPLACE)
    }

    private fun SQLiteDatabase.isUsed(table: String, id: String) = all(
        if (table == "accounts") "SELECT 1 AS x FROM transactions WHERE account_id=?1 OR destination_id=?1 LIMIT 1"
        else "SELECT 1 AS x FROM transactions WHERE category_id=?1 LIMIT 1", id) { true }.isNotEmpty()

    /** A bank app linked to an account that another phone merged away keeps logging, to the one that replaced it. */
    private fun SQLiteDatabase.moveApps(id: String) {
        val next = all("""SELECT b.id FROM accounts a JOIN accounts b ON b.id<>a.id AND (b.name=a.name OR b.provider=a.provider)
            WHERE a.id=? ORDER BY b.name=a.name DESC, b.created_at LIMIT 1""", id) { str("id")!! }.firstOrNull()
        if (next == null) delete("apps", "account_id=?", arrayOf(id)) else update("apps", values("account_id" to next), "account_id=?", arrayOf(id))
    }

    private fun transaction(row: JSONObject): Transaction {
        val type = fromWire<TransactionType>(row.text("type"))
        val created = millis(row.getString("created_at"))
        return Transaction(row.id, type, row.text("amount_sen")?.toLong(), row.text("occurred_at")?.let(::millis) ?: created,
            row.text("account_id").orEmpty(), row.text("destination_account_id"), row.text("category_id"), row.text("merchant"),
            row.text("note"), fromWire<Source>(row.text("source")) ?: Source.MANUAL, fromWire<Status>(row.text("status")) ?: Status.NEEDS_REVIEW,
            fromWire<PaymentMethod>(row.text("payment_method")), row.text("raw_notification_text"), row.text("review_reason"),
            row.optBoolean("category_is_automatic"), created, millis(row.getString("edited_at")), row.text("linked_transaction_id"),
            row.text("logged_by"), locked = type?.isAdjustment == true || row.text("subscription_id") != null || row.text("pay_later_purchase_id") != null)
    }

    // MARK: Tidying after a merge

    private fun SQLiteDatabase.mergeCategories() {
        for (group in store.snapshot().categories.groupBy { CategoryRules.categoryKey(it.name) }.values) {
            val sorted = group.sortedWith(CategoryRules.preferred)
            for (extra in sorted.drop(1)) {
                for (t in store.snapshot().transactions) if (t.categoryId == extra.id)
                    store.run { put(t.copy(categoryId = sorted[0].id, updatedAt = System.currentTimeMillis())) }
                store.run { remove("categories", extra.id) }
            }
        }
    }

    /** The same bank added on two phones is one account. The older one stays, with its opening balance. */
    private fun SQLiteDatabase.mergeAccounts() {
        for (group in store.snapshot().accounts.groupBy { it.name.lowercase() }.values) {
            val sorted = group.sortedWith(compareBy({ it.createdAt }, { it.id }))
            val keep = sorted[0]
            for (extra in sorted.drop(1)) {
                val now = System.currentTimeMillis()
                val rows = store.snapshot().transactions
                if (extra.provider != keep.provider || rows.any { setOf(it.accountId, it.destinationId) == setOf(keep.id, extra.id) }) {
                    val names = store.snapshot().accounts.map { it.name.lowercase() }.toSet()
                    val name = generateSequence(2) { it + 1 }.map { "${extra.name} $it" }.first { it.lowercase() !in names }
                    update("accounts", values("name" to name), "id=?", arrayOf(extra.id))
                    store.run { queue("accounts", extra.id, now) }
                    continue
                }
                for (t in rows) if (t.accountId == extra.id || t.destinationId == extra.id) store.run {
                    put(t.copy(accountId = if (t.accountId == extra.id) keep.id else t.accountId,
                        destinationId = if (t.destinationId == extra.id) keep.id else t.destinationId, updatedAt = now))
                }
                update("apps", values("account_id" to keep.id), "account_id=?", arrayOf(extra.id))
                store.run { remove("accounts", extra.id) }
            }
        }
    }

    private fun SQLiteDatabase.resolveCrossPhone(arrived: Set<String>) {
        if (arrived.isEmpty()) return
        val (new, old) = store.snapshot().transactions.partition { it.id in arrived }
        val all = (new + old).associateBy { it.id }
        val result = CrossPhone.resolve(new, old)
        val now = System.currentTimeMillis()
        store.run {
            for (id in result.discard) put(all.getValue(id).copy(status = Status.DISCARDED, reviewReason = CrossPhone.duplicateReason, updatedAt = now))
            for (id in result.review) put(all.getValue(id).copy(status = Status.NEEDS_REVIEW, reviewReason = CrossPhone.possibleReason, updatedAt = now))
            for (pair in result.pairs) {
                put(all.getValue(pair.keep).copy(type = TransactionType.TRANSFER, occurredAt = pair.outgoing.occurredAt, accountId = pair.outgoing.accountId,
                    destinationId = pair.incoming.accountId, categoryId = null, autoCategory = false, merchant = pair.outgoing.merchant, updatedAt = now))
                remove("transactions", pair.remove)
            }
        }
    }
}

private fun time(ms: Long): String = Instant.ofEpochMilli(ms).toString()
private fun millis(text: String): Long = OffsetDateTime.parse(text).toInstant().toEpochMilli()
private val JSONObject.id: String get() = getString("id")
private val JSONObject.deleted: Boolean get() = !isNull("deleted_at")
private fun JSONObject.text(key: String): String? = if (isNull(key)) null else get(key).toString()
private fun JSONObject.nullable(key: String, value: Any?): JSONObject = put(key, value ?: JSONObject.NULL)
