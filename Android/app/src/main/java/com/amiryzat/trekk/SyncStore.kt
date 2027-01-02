package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.json.JSONObject

/** What sync reads from and writes to the store. No network here. Same rules as SyncRepository.swift; change both. */
class SyncStore(private val store: Store) {
    class Batch(val table: String, val rows: List<JSONObject>, val deletions: List<JSONObject>) {
        fun split(size: Int) = rows.chunked(size).map { Batch(table, it, emptyList()) } + deletions.chunked(size).map { Batch(table, emptyList(), it) }
        val keys get() = (rows + deletions).map { table to it.getString("id") }
        val size get() = rows.size + deletions.size
    }

    private fun meta(key: String) = store.readableDatabase.meta(key)
    val userId: String? get() = meta("user")
    /** The login's address, empty for one made with a username. */
    var email: String?
        get() = meta("email")
        set(address) { store.writableDatabase.setMeta("email", address.orEmpty()) }
    /** The login that answered "Not now" when it was asked for a username. */
    var usernameAsked: String?
        get() = meta("username.asked")
        set(user) { store.writableDatabase.setMeta("username.asked", user.orEmpty()) }
    /** This login still has to choose a username. Holds the name on this phone that is someone else's, or nothing. */
    var askingUsername: String?
        get() = meta("username.asking")
        set(taken) { store.writableDatabase.setMeta("username.asking", taken) }
    val lastSynced: Long? get() = meta("last")?.toLong()
    val waiting: Int get() = store.readableDatabase.all("SELECT 1 AS x FROM outbox") { true }.size
    /** Nothing recorded here and never tied to an account. A new space already has the starter categories. */
    val isNew: Boolean get() = userId == null && store.readableDatabase.all("SELECT 1 AS x FROM records WHERE tbl NOT IN ('categories','profiles') LIMIT 1") { true }.isEmpty()
    /** Belongs to nobody's account, and holds something. */
    val isGuest: Boolean get() = userId == null && !isNew
    fun cursor(table: String): String? = meta("cursor.$table")
    fun finished(now: Long) = store.writableDatabase.setMeta("last", now.toString())

    // MARK: Linking

    /** Ties this phone's data to an account and queues all of it. Only for data that belongs to that person. */
    fun link(user: String, email: String) = store.change {
        // A phone with nothing on it yet takes the account's categories instead of adding the starter ones.
        if (db.meta("user") == null && book.accounts.isEmpty() && book.transactions.isEmpty() && book.budgets.isEmpty()) db.setMeta("starter", "1")
        db.execSQL("DELETE FROM meta WHERE key LIKE 'cursor.%'")
        db.delete("outbox", null, null)
        db.setMeta("user", user)
        db.setMeta("email", email)
        val device = db.deviceId()
        for (t in book.transactions) if (t.loggedBy == null && (t.source == Source.NOTIFICATION || t.source == Source.WALLET)) put(Kinds.transactions, t.copy(loggedBy = device))
        // Edited when it says it was. Without a date, the account's copy goes first.
        for (kind in Kinds.all) for ((id, row) in rows(kind)) queue(kind, id, kind.full(row).text("edited_at")?.let(::millis) ?: 0)
    }

    private fun Edit.rows(kind: Kind<*>) = db.rows(kind)
    private fun android.database.sqlite.SQLiteDatabase.rows(kind: Kind<*>) = all("SELECT id, json FROM records WHERE tbl=?", kind.table) { str("id")!! to JSONObject(str("json")!!) }

    /** Keeps the data but forgets the account, so this phone can be linked to any account later. */
    fun unlink() = store.change { forget() }

    private fun Edit.forget() {
        db.delete("outbox", null, null)
        db.delete("meta", "key<>'device' AND key NOT LIKE 'apps.%'", null)
    }

    /**
     * Copies what was recorded in [guest] without an account, all of it or nothing. Records keep their ids, so one that is here
     * already is left alone and a second try changes nothing. Only then is the guest's space emptied.
     */
    fun add(guest: Store) = guest.change { // nothing can be logged there in between
        val from = db
        val apps = book.apps
        store.change {
            db.setMeta("starter", null)
            val device = db.deviceId()
            val copied = mutableSetOf<String>()
            for (kind in Kinds.all) for ((id, row) in from.rows(kind)) {
                if (db.record(kind, id) != null) continue
                if (kind == Kinds.transactions) {
                    val t = Kinds.transactions.decode(row)
                    if (t.loggedBy == null && (t.source == Source.NOTIFICATION || t.source == Source.WALLET)) row.put("logged_by", device)
                    copied += id
                }
                receive(kind, row)
                queue(kind, id, kind.full(row).text("edited_at")?.let(::millis) ?: 0)
            }
            // Its bank apps go on logging, and alerts it has read aren't read again.
            for (app in apps) if (book.apps.none { it.packageName == app.packageName }) linkApp(app.packageName, app.label, app.accountId, app.linkedAt)
            for (seen in from.all("SELECT * FROM seen") { values("package" to str("package"), "hash" to str("hash"), "at" to long("at")) }) db.insert("seen", null, seen)
            mergeDuplicateCategories(resolvingBudgets = true)
            mergeAccounts()
            tidyGoals()
            resolveCrossPhone(copied)
        }
        eraseEverything()
        for (name in CategoryRules.defaultCategories) put(Kinds.categories, CategoryRules.starter(name, now))
    }

    /** While someone is asked about their data from before, the starter categories wait. One they deleted there would come back. */
    fun holdStarterCategories() = store.change {
        for (c in book.categories) drop(Kinds.categories, c.id)
        db.delete("outbox", "tbl='categories'", null)
        db.setMeta("starter.held", "1")
    }
    fun addStarterCategories() {
        if (meta("starter.held") == null) return
        store.change {
            db.setMeta("starter.held", null)
            if (book.categories.isEmpty()) for (name in CategoryRules.defaultCategories) put(Kinds.categories, CategoryRules.starter(name, now))
        }
    }

    /** Until 0.9.20 one file served everybody, and a person's bank app links were set aside in it while someone else was signed in. */
    fun setAside(user: String): String? = meta("apps.$user")
    fun setAside(user: String, apps: String) = store.writableDatabase.setMeta("apps.$user", apps)

    /** After a download, when the accounts are back. Alerts from before now are left alone, like for any new link. */
    fun restoreApps() {
        val user = userId ?: return
        val kept = meta("apps.$user") ?: return
        store.change {
            val apps = JSONArray(kept)
            for (i in 0 until apps.length()) apps.getJSONObject(i).let { app ->
                val linked = book.apps.any { it.packageName == app.getString("package") }
                if (!linked && book.account(app.getString("account")) != null) linkApp(app.getString("package"), app.getString("label"), app.getString("account"))
            }
            db.delete("meta", "key=?", arrayOf("apps.$user"))
        }
    }

    // MARK: Upload

    fun outgoing(stuck: Set<Pair<String, String>>): List<Batch> {
        val db = store.readableDatabase
        val queue = db.all("SELECT * FROM outbox ORDER BY id") {
            Triple(str("tbl")!! to str("id")!!, long("deletion") == 1L,
                JSONObject().put("id", str("id")).put("edited_at", time(long("edited_at")!!)).put("mutation_id", str("mutation_id")))
        }.filter { it.first !in stuck }
        fun of(kind: Kind<*>, deletion: Boolean) = queue.filter { it.first.first == kind.table && it.second == deletion }.map { it.third }
        val saves = Kinds.all.map { kind ->
            Batch(kind.table, of(kind, false).mapNotNull { change ->
                db.record(kind, change.getString("id"))?.let { row -> kind.full(row).put("deleted_at", JSONObject.NULL).also { out ->
                    change.keys().forEach { out.put(it, change.get(it)) }
                    // An alert's text goes up only while it is of use to the other phone.
                    if (kind == Kinds.transactions && out.optString("status") == Status.CONFIRMED.wire) out.put(rawText, JSONObject.NULL)
                } }
            }, emptyList())
        }
        return (saves + Kinds.all.reversed().map { Batch(it.table, emptyList(), of(it, true)) }).filter { it.size > 0 }
    }

    /** A record edited again during the upload has a new mutation id and stays queued. */
    fun uploaded(batch: Batch) = store.writableDatabase.run {
        for (row in batch.rows + batch.deletions)
            delete("outbox", "tbl=? AND id=? AND mutation_id=?", arrayOf(batch.table, row.getString("id"), row.getString("mutation_id")))
    }

    // MARK: Download

    /**
     * Applies everything fetched, then tidies up, in one database transaction with the cursors. Returns false, with
     * nothing changed, when an account or category deleted elsewhere is still used here: fetch again, then
     * call with [keepUsed] to bring it back.
     */
    fun apply(remote: Map<String, JSONArray>, keepUsed: Boolean): Boolean {
        try {
            store.change {
                val rows = { kind: Kind<*> -> remote[kind.table]?.let { a -> (0 until a.length()).map(a::getJSONObject) }.orEmpty() }
                if (db.meta("starter") != null) {
                    // Only what came with Trekk and nobody used. What was added while this waited stays, and is merged by name.
                    if (rows(Kinds.categories).isNotEmpty()) for (c in book.categories)
                        if (c.name in CategoryRules.defaultCategories && !isUsed(Kinds.categories, c.id) && book[Kinds.items].values.none { c.id in it.data }) {
                            drop(Kinds.categories, c.id)
                            db.delete("outbox", "tbl='categories' AND id=?", arrayOf(c.id))
                        }
                    if (rows(Kinds.categories).isNotEmpty()) db.setMeta("starters.later", null)
                    // The account's own name and picture count, not what was typed here before.
                    if (rows(Kinds.profiles).isNotEmpty()) db.delete("outbox", "tbl='profiles'", null)
                }
                db.setMeta("starter", null)
                val before = book[Kinds.transactions].keys.toSet()
                val parents = listOf(Kinds.accounts, Kinds.categories)
                for (kind in Kinds.all - parents.toSet()) for (row in rows(kind)) take(kind, row) {
                    // Not uploaded any more once a payment is confirmed. That is no reason to lose it here.
                    if (kind == Kinds.transactions && row.isNull(rawText)) db.record(kind, row.id)?.text(rawText)?.let { row.put(rawText, it) }
                    if (row.deleted) drop(kind, row.id) else receive(kind, row)
                }
                // Live rows first, so a linked bank app can move to the account that replaced a deleted one.
                for ((kind, row) in parents.flatMap { kind -> rows(kind).map { kind to it } }.sortedBy { it.second.deleted }) take(kind, row) {
                    when {
                        !row.deleted -> receive(kind, row)
                        row.id !in book[kind] -> {}
                        isUsed(kind, row.id) -> {
                            if (!keepUsed) throw Held()
                            queue(kind, row.id, now)
                            return@take false
                        }
                        else -> {
                            if (kind == Kinds.accounts) moveApps(row.id)
                            drop(kind, row.id)
                        }
                    }
                    true
                }
                for ((table, all) in remote) if (all.length() > 0) db.setMeta("cursor.$table", all.getJSONObject(all.length() - 1).getString("updated_at"))
                rows(Kinds.items).lastOrNull { it.optString("kind") == "qrPhoto" }?.let { db.setMeta("cursor.qrPhoto", it.getString("updated_at")) }
                mergeDuplicateCategories(resolvingBudgets = true)
                mergeAccounts()
                tidyGoals()
                resolveCrossPhone(book[Kinds.transactions].keys - before)
                tidyNames()
            }
        } catch (_: Held) { return false }
        return true
    }

    private class Held : Exception()

    /** [change] returns false to keep the queue. */
    private fun Edit.take(kind: Kind<*>, row: JSONObject, change: () -> Any?) {
        val mine = db.all("SELECT edited_at, deletion FROM outbox WHERE tbl=? AND id=?", kind.table, row.id) { long("edited_at")!! to (long("deletion") == 1L) }.firstOrNull()
        if (mine != null && mine.first >= millis(row.getString("edited_at"))) {
            // This phone changed it later, and that is about to go up. Columns it never had come from the cloud, or they'd be wiped.
            val old = if (mine.second || row.deleted) null else db.record(kind, row.id)
            if (old != null) {
                val known = kind.full(old)
                known.keys().asSequence().toList().forEach { if (!old.has(it)) known.remove(it) }
                receive(kind, kind.patch(row, known))
            }
            return
        }
        if (change() != false) db.delete("outbox", "tbl=? AND id=?", arrayOf(kind.table, row.id))
    }

    private fun Edit.isUsed(kind: Kind<*>, id: String) =
        if (kind == Kinds.categories) book.uses(book.category(id)!!) > 0 || book.budgets.any { it.categoryId == id }
        else book.uses(book.account(id)!!) > 0 || book.purchases.any { it.accountId == id || it.downPaymentAccountId == id || it.paidFromAccountId == id }

    /** A bank app linked to an account that another phone merged away keeps logging, to the one that replaced it. */
    private fun Edit.moveApps(id: String, to: String? = null) {
        val old = book.account(id) ?: return
        val next = to ?: book.accounts.filter { it.id != id && it.provider != Provider.PAYLATER && (it.name.equals(old.name, ignoreCase = true) || it.provider == old.provider) }
            .minWithOrNull(compareBy({ !it.name.equals(old.name, ignoreCase = true) }, { it.createdAt }))?.id
        if (next == null) db.delete("apps", "account_id=?", arrayOf(id)) else db.update("apps", values("account_id" to next), "account_id=?", arrayOf(id))
        appsChanged()
    }

    // MARK: Tidying after a merge
    // Every rule picks the same survivor on every phone, so phones that merge at the same time agree.

    /** The same bank added on two phones is one account. The older one stays, with its opening balance. */
    private fun Edit.mergeAccounts() {
        for (group in book.accounts.groupBy { it.name.lowercase() }.values) {
            val sorted = group.sortedWith(compareBy({ it.createdAt }, { it.id }))
            val keep = sorted[0]
            for (extra in sorted.drop(1)) {
                if (extra.provider != keep.provider || book.transactions.any { setOf(it.accountId, it.destinationId) == setOf(keep.id, extra.id) }) {
                    val names = book.accounts.map { it.name.lowercase() }.toSet()
                    put(Kinds.accounts, extra.copy(name = free(extra.name, names), updatedAt = now))
                    continue
                }
                fun moved(id: String?) = if (id == extra.id) keep.id else id
                for (t in book.transactions) if (t.accountId == extra.id || t.destinationId == extra.id)
                    put(Kinds.transactions, t.copy(accountId = moved(t.accountId)!!, destinationId = moved(t.destinationId), updatedAt = now))
                for (item in book.recurring) if (item.accountId == extra.id) put(Kinds.recurring, item.copy(accountId = keep.id, updatedAt = now))
                for (item in book.subscriptions) if (item.accountId == extra.id) put(Kinds.subscriptions, item.copy(accountId = keep.id))
                for (plan in book.purchases) if (extra.id in listOf(plan.accountId, plan.downPaymentAccountId, plan.paidFromAccountId)) put(Kinds.purchases,
                    plan.copy(accountId = moved(plan.accountId)!!, downPaymentAccountId = moved(plan.downPaymentAccountId), paidFromAccountId = moved(plan.paidFromAccountId), updatedAt = now))
                book[Kinds.payLaterAccounts][extra.id]?.let { profile ->
                    if (keep.id !in book[Kinds.payLaterAccounts]) put(Kinds.payLaterAccounts, profile.copy(id = keep.id))
                    remove(Kinds.payLaterAccounts, extra.id)
                }
                moveApps(extra.id, keep.id)
                replaceReferences(extra.id, keep.id)
                remove(Kinds.accounts, extra.id)
            }
        }
    }

    private fun free(name: String, taken: Set<String>) = generateSequence(2) { it + 1 }.map { "$name $it" }.first { it.lowercase() !in taken }

    private fun Edit.tidyGoals() {
        for (group in book.budgets.groupBy { it.categoryId }.values) group.sortedWith(compareBy({ it.updatedAt }, { it.id })).dropLast(1).forEach { remove(Kinds.budgets, it.id) }
        val names = mutableSetOf<String>()
        for (goal in book.goals.sortedWith(compareBy({ it.createdAt }, { it.id }))) if (!names.add(goal.name.lowercase())) {
            val name = free(goal.name, names)
            put(Kinds.goals, goal.copy(name = name, updatedAt = now))
            names += name.lowercase()
        }
    }

    private fun Edit.resolveCrossPhone(arrived: Set<String>) {
        if (arrived.isEmpty()) return
        val (new, old) = book.transactions.partition { it.id in arrived }
        val all = book[Kinds.transactions]
        val result = CrossPhone.resolve(new, old)
        for (id in result.discard) put(Kinds.transactions, all.getValue(id).copy(status = Status.DISCARDED, reviewReason = CrossPhone.duplicateReason, updatedAt = now))
        for (id in result.review) put(Kinds.transactions, all.getValue(id).copy(status = Status.NEEDS_REVIEW, reviewReason = CrossPhone.possibleReason, updatedAt = now))
        for (pair in result.pairs) {
            put(Kinds.transactions, book.takeName(pair.outgoing, all.getValue(pair.keep)).copy(type = TransactionType.TRANSFER, occurredAt = pair.outgoing.occurredAt, accountId = pair.outgoing.accountId,
                destinationId = pair.incoming.accountId, autoCategory = null, method = PaymentMethod.BANK_TRANSFER, updatedAt = now).with(null))
            remove(Kinds.transactions, pair.remove)
        }
        pairOwnTransfers()
        settleFuelHolds()
        combinePlanPayments()
        matchPaybacks()
    }
}

private const val rawText = "raw_notification_text"
private val JSONObject.id: String get() = getString("id")
private val JSONObject.deleted: Boolean get() = !isNull("deleted_at")
