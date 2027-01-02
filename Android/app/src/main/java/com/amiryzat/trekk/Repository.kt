package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.json.JSONObject
import java.text.Normalizer
import java.time.LocalDate
import kotlin.math.abs

// What can be changed, with the same rules as Repository.swift; change both. Call inside Store.write.
// A Problem's message is shown to the user as it is.

private const val gone = "That item no longer exists."
private const val missing = "A selected account or category no longer exists."

private fun checkName(name: String, existing: Collection<String> = emptyList()): String {
    NameRules.problem(name, existing)?.let { throw Problem(it) }
    return name.trim()
}
private fun checkBalance(sen: Long, ok: Boolean = true) { if (!ok || sen < -Money.maxSen || sen > Money.maxSen) throw Problem("Balance change is too large.") }
private fun checkAmount(sen: Long) {
    if (sen <= 0) throw Problem("Amount must be above RM0.00.")
    if (sen > Money.maxSen) throw Problem("Amount is too large.")
}

/** Everything about a transaction that must hold before it counts. */
fun Edit.check(t: Transaction) {
    Ledger.problem(t)?.let { throw Problem(it) }
    if (book.account(t.accountId) == null || (t.destinationId != null && book.account(t.destinationId) == null) ||
        (t.categoryId != null && book.category(t.categoryId) == null)) throw Problem(missing)
    if (t.linkedId != null) {
        if (t.linkedId == t.id || t.linkedId !in book[Kinds.transactions]) throw Problem(missing)
        if (t.type != TransactionType.REFUND) throw Problem("Only refunds can link to another transaction.")
    }
}

// MARK: Accounts

/** Transactions, recurring items and subscriptions that would have to move first. */
fun Book.uses(account: Account) = transactions.count { it.accountId == account.id || it.destinationId == account.id } +
    recurring.count { it.accountId == account.id } + subscriptions.count { it.accountId == account.id }

/** With [source], the opening balance is moved out of that account by a transfer, in the same write. */
fun Edit.createAccount(name: String, provider: Provider, startingSen: Long = 0, extra: AccountExtra = AccountExtra(), source: String? = null): Account {
    checkBalance(startingSen)
    val account = Account(newId(), checkName(name, book.accounts.map { it.name }), provider, if (source == null) startingSen else 0, now, extra = extra).also { put(Kinds.accounts, it) }
    if (source != null && startingSen != 0L) saveTransaction(Transaction(newId(), type = TransactionType.TRANSFER, amountSen = startingSen, occurredAt = now, accountId = source, destinationId = account.id, createdAt = now, updatedAt = now))
    return account
}

/** No [extra] keeps the details it has. */
fun Edit.updateAccount(id: String, name: String, provider: Provider, extra: AccountExtra? = null) {
    val account = book.account(id) ?: throw Problem(gone)
    put(Kinds.accounts, account.copy(name = checkName(name, book.accounts.filter { it.id != id }.map { it.name }), provider = provider, updatedAt = now, extra = extra ?: account.extra))
}

/** The order of the cards on Home and of every account list. */
fun Edit.arrangeAccounts(ids: List<String>) = ids.forEachIndexed { place, id ->
    book.account(id)?.takeIf { it.extra.order != place }?.let { put(Kinds.accounts, it.copy(updatedAt = now, extra = it.extra.copy(order = place))) }
}

/** Changes some of an account's details and leaves the rest as it is now. */
fun Edit.updateDetails(id: String, change: (AccountExtra) -> AccountExtra) {
    val account = book.account(id) ?: throw Problem(gone)
    put(Kinds.accounts, account.copy(updatedAt = now, extra = change(account.extra)))
}

/** The balance is exactly this from now on. History stays and no record is added. */
fun Edit.setOpeningBalance(id: String, sen: Long) {
    checkBalance(sen)
    val account = book.account(id) ?: throw Problem(gone)
    setBalance(account, sen)
}

/**
 * A payment from a phone whose clock is ahead can carry a later time than now. It would still count on top of the
 * balance the user just entered, so its effect comes off here.
 */
private fun Edit.setBalance(account: Account, sen: Long) {
    val ahead = Ledger.balanceSen(account.copy(startingSen = 0, baselineAt = now), book.confirmed)
    put(Kinds.accounts, account.copy(startingSen = sen - ahead, baselineAt = now, updatedAt = now))
}

/** The same, with the difference recorded in history. The record isn't applied again. */
fun Edit.adjustBalance(id: String, targetSen: Long, reason: String) {
    checkBalance(targetSen)
    val account = book.account(id) ?: throw Problem(gone)
    val difference = targetSen - Ledger.balanceSen(account, book.confirmed)
    checkBalance(difference)
    if (difference == 0L) throw Problem("Enter a balance different from the current balance.")
    setBalance(account, targetSen)
    put(Kinds.transactions, Transaction(newId(), if (difference > 0) TransactionType.BALANCE_INCREASE else TransactionType.BALANCE_DECREASE,
        kotlin.math.abs(difference), now, id, note = reason.clean(), createdAt = now, updatedAt = now))
}

fun Edit.deleteAccount(id: String, moveTo: String? = null) {
    val account = book.account(id) ?: throw Problem(gone)
    if (book.purchases.any { it.accountId == id || it.downPaymentAccountId == id }) throw Problem(PayLaterProblem.LINKED)
    val uses = book.uses(account)
    if (uses > 0) {
        if (moveTo == null) throw Problem("Still used by $uses transaction${if (uses == 1) "" else "s"}.")
        if (moveTo == id || book.account(moveTo) == null) throw Problem("Choose a different item to move the transactions to.")
        val mine = book.transactions.filter { it.accountId == id || it.destinationId == id }
            .map { it.copy(accountId = if (it.accountId == id) moveTo else it.accountId, destinationId = if (it.destinationId == id) moveTo else it.destinationId, updatedAt = now) }
        if (mine.any { it.accountId == it.destinationId }) throw Problem("That would make a transfer go from an account to itself. Edit or delete those transfers first.")
        mine.forEach { put(Kinds.transactions, it) }
        book.recurring.filter { it.accountId == id }.forEach { put(Kinds.recurring, it.copy(accountId = moveTo, updatedAt = now)) }
        book.subscriptions.filter { it.accountId == id }.forEach { put(Kinds.subscriptions, it.copy(accountId = moveTo)) }
    }
    // A plan can't be paid from an account that is gone.
    val payer = moveTo?.takeIf { book.account(it)?.provider != Provider.PAYLATER }
    book.purchases.filter { it.paidFromAccountId == id }.forEach { put(Kinds.purchases, it.copy(paidFromAccountId = payer, updatedAt = now)) }
    if (payer != null) db.execSQL("UPDATE apps SET account_id=? WHERE account_id=?", arrayOf(payer, id)) else db.delete("apps", "account_id=?", arrayOf(id))
    appsChanged()
    if (moveTo != null) replaceReferences(id, moveTo)
    if (id in book[Kinds.payLaterAccounts]) remove(Kinds.payLaterAccounts, id)
    remove(Kinds.accounts, id)
}

/** Links a bank app to an account. Moving it to another account keeps the original start date. */
/** Alerts posted before [since] are left alone. */
fun Edit.linkApp(packageName: String, label: String, accountId: String, since: Long = now) {
    val values = values("label" to label, "account_id" to accountId)
    if (db.update("apps", values, "package=?", arrayOf(packageName)) == 0)
        db.insertOrThrow("apps", null, values.apply { put("package", packageName); put("linked_at", since) })
    appsChanged()
}

fun Edit.unlinkApp(packageName: String) { db.delete("apps", "package=?", arrayOf(packageName)); appsChanged() }

fun Edit.setMoney(name: String, sen: Long) { checkBalance(sen, sen >= 0); put(Kinds.settings, MoneySetting(MoneySetting.id(name), name, sen, now)) }

// MARK: Categories

private fun Edit.categoryName(name: String, except: String? = null): String = checkName(name).also { clean ->
    if (book.categories.any { it.id != except && CategoryRules.categoryKey(it.name) == CategoryRules.categoryKey(clean) }) throw Problem("That name is already used.")
}

/** No [extra] keeps the details it has. [newId]: for a new one, because the ids of its subcategories come from it. What uses a subcategory that got another name follows. */
fun Edit.saveCategory(id: String?, name: String, symbol: String, color: Int, extra: CategoryExtra? = null, newId: String = newId()) {
    val clean = categoryName(name, id)
    val old = if (id == null) Category(newId, clean, now) else book.category(id) ?: throw Problem(gone)
    val saved = old.copy(name = clean, symbolName = symbol, colorHex = color, updatedAt = now, extra = extra ?: old.extra)
    put(Kinds.categories, saved)
    if (id == null) return
    val names = old.subcategories.associate { it.id to it.name }
    val renamed = saved.subcategories.filter { it.id in names && names[it.id] != it.name }.associateBy { it.id }
    if (renamed.isEmpty()) return
    fun follow(entry: Subcategorised) = renamed[old.subcategory(entry)?.id]?.let { CategoryPick(old, it) }
    for (t in book.transactions) if (t.categoryId == id) follow(t.extra)?.let { put(Kinds.transactions, t.with(it).copy(updatedAt = now)) }
    for (item in book.recurring) if (item.categoryId == id) follow(item.extra)?.let { put(Kinds.recurring, item.copy(extra = item.extra.with(it), updatedAt = now)) }
    for (item in book.subscriptions) if (item.categoryId == id) follow(item.extra)?.let { put(Kinds.subscriptions, item.copy(extra = item.extra.with(it))) }
    for (plan in book.purchases) if (plan.categoryId == id) follow(plan)?.let { put(Kinds.purchases, plan.with(it).copy(updatedAt = now)) }
    for (t in book.items(TemplateType)) if (t.categoryId == id) follow(t)?.let { saveItem(TemplateType, t.copy(detail = it.detail, subcategoryId = it.subcategoryId)) }
    for (bill in book.items(SharedBillType)) if (bill.categoryId == id) follow(bill)?.let { saveItem(SharedBillType, bill.copy(detail = it.detail, subcategoryId = it.subcategoryId)) }
}

/** What refers to a category, besides its budget. */
fun Book.uses(category: Category) = transactions.count { it.categoryId == category.id } + recurring.count { it.categoryId == category.id } +
    subscriptions.count { it.categoryId == category.id } + purchases.count { it.categoryId == category.id }

/** Points everything from [id] to [to], in the same save. Its subcategories go along. */
private fun Edit.moveCategory(id: String, to: String?) {
    val old = book.category(id)
    val target = book.category(to)
    if (old != null && target != null) {
        val before = target.subcategories
        val all = old.ownSubcategories.fold(before) { all, one ->
            val same = all.find { CategoryRules.normalized(it.name) == CategoryRules.normalized(one.name) }
            if (same == null) all + one else if (one.isOffered && !same.isOffered) all.map { if (it.id == same.id) it.copy(archived = null) else it } else all
        }
        if (all != before) put(Kinds.categories, target.copy(extra = target.extra.keep(all), updatedAt = now))
    }
    for (t in book.transactions) if (t.categoryId == id) put(Kinds.transactions, (if (to == null) t.with(null) else t.copy(categoryId = to)).copy(autoCategory = t.autoCategory.takeIf { to != null }, updatedAt = now))
    for (item in book.recurring) if (item.categoryId == id) put(Kinds.recurring, item.copy(categoryId = to, extra = if (to == null) item.extra.with(null) else item.extra, updatedAt = now))
    for (item in book.subscriptions) if (item.categoryId == id) put(Kinds.subscriptions, item.copy(categoryId = to, extra = if (to == null) item.extra.with(null) else item.extra))
    for (plan in book.purchases) if (plan.categoryId == id) put(Kinds.purchases, plan.copy(categoryId = to, updatedAt = now))
    if (to != null) replaceReferences(id, to)
}

// MARK: Items

/** Adds it, or replaces the one with its id. */
fun <T : Record> Edit.saveItem(type: ItemType<T>, value: T) {
    val data = JSONObject().put("id", value.id.uppercase()).also { type.write(it, value) }.toString()
    put(Kinds.items, book[Kinds.items][value.id]?.copy(data = data, updatedAt = now) ?: Item(value.id, type.kind, data, now, now))
}

fun Edit.deleteItem(id: String) { if (id !in book[Kinds.items]) throw Problem(gone); remove(Kinds.items, id) }

/** Points items and details at the account or category that takes another's place. */
fun Edit.replaceReferences(old: String, new: String) {
    for (item in book[Kinds.items].values) if (item.data.contains(old, ignoreCase = true)) put(Kinds.items, item.copy(data = item.data.replace(old, new.uppercase(), ignoreCase = true), updatedAt = now))
    for (item in book.recurring) if (item.extra.destinationId == old) put(Kinds.recurring, item.copy(extra = item.extra.copy(destinationId = new), updatedAt = now))
}

/** [move]: the user has chosen where linked records go. A null [to] leaves them without a category. */
fun Edit.deleteCategory(id: String, move: Boolean = false, to: String? = null) {
    val category = book.category(id) ?: throw Problem(gone)
    val budget = book.budgets.filter { it.categoryId == id }
    if (book.uses(category) > 0 || budget.isNotEmpty()) {
        if (!move) throw Problem("Still used by ${book.uses(category)} transactions.")
        if (to == id || (to != null && book.category(to) == null)) throw Problem("Choose a different item to move the transactions to.")
        if (budget.isNotEmpty() && to == null) throw Problem("Choose a category to move the budget to.")
        if (budget.isNotEmpty() && book.budgets.any { it.categoryId == to }) throw Problem("Both categories have a budget. Choose another category or resolve the two budgets in Goals.")
        moveCategory(id, to)
        budget.forEach { put(Kinds.budgets, it.copy(categoryId = to, updatedAt = now)) }
    }
    remove(Kinds.categories, id)
}

/** [resolvingBudgets]: sync can't stop to ask, so the budget changed last wins later on. */
fun Edit.mergeDuplicateCategories(resolvingBudgets: Boolean = false) {
    for (group in book.categories.groupBy { CategoryRules.categoryKey(it.name) }.values) {
        if (group.size < 2) continue
        val ids = group.map { it.id }.toSet()
        if (!resolvingBudgets && book.budgets.count { it.categoryId in ids } > 1) continue // two limits need the user's decision
        val sorted = group.sortedWith(CategoryRules.preferred)
        for (extra in sorted.drop(1)) {
            moveCategory(extra.id, sorted[0].id)
            // Keeps its own date when two budgets meet, so the newer limit can be told apart.
            book.budgets.filter { it.categoryId == extra.id }.forEach { put(Kinds.budgets, it.copy(categoryId = sorted[0].id, updatedAt = if (resolvingBudgets) it.updatedAt else now)) }
            remove(Kinds.categories, extra.id)
        }
    }
}

/**
 * Once for data from before 0.11.7: the newer categories, and subcategories for Trekk's own ones that have none.
 * The ids are the same on every phone, so two phones that both do this add one set.
 */
fun Edit.addLaterStarters() {
    // None: they wait for a download, or the user wants none.
    if (db.meta("starters.later") != null || book.categories.isEmpty()) return
    // Another phone did it before this one signed in: what the user deleted since then stays away.
    val isDone = book.categories.any { it.name in CategoryRules.laterStarters && (it.extra.starters != null || it.extra.details == CategoryRules.starters[it.name]) }
    if (!isDone) for ((name, details) in CategoryRules.starters) {
        val key = CategoryRules.categoryKey(name)
        val old = book.categories.find { CategoryRules.categoryKey(it.name) == key }
        if (old == null) { if (name in CategoryRules.laterStarters) put(Kinds.categories, CategoryRules.starter(name, now, stableId("category|$key"))) }
        else if (details.isNotEmpty() && old.extra.details == null && old.extra.starters == null) put(Kinds.categories, old.copy(updatedAt = now, extra = old.extra.copy(details = details)))
    }
    db.setMeta("starters.later", "1")
}

/**
 * Once for data from before 0.15.0: Health, Personal Care, Entertainment, Travel, Education and Gifts & Donations become
 * Life & Entertainment. Their payments keep their subcategory, or get the one named after their old category. Budgets add
 * up; a category whose budget covers another period stays as it is. Every phone comes to the same result by itself.
 */
fun Edit.groupLife() {
    if (db.meta("life.grouped") != null || book.categories.isEmpty()) return
    db.setMeta("life.grouped", "1")
    val lifeKey = CategoryRules.categoryKey(CategoryRules.life)
    val newId = stableId("category|$lifeKey")
    // Another phone did it before: what is called Health now is the user's own.
    if (book.category(newId) != null) return
    val target = book.categories.find { CategoryRules.categoryKey(it.name) == lifeKey }
    val budgets = book.budgets.filter { target != null && it.categoryId == target.id }.toMutableList()
    val old = CategoryRules.grouped.flatMap { (key, home) -> book.categories.filter { CategoryRules.categoryKey(it.name) == key }.sortedWith(CategoryRules.preferred).map { it to home } }
        .filter { (category, _) ->
            val own = book.budgets.filter { it.categoryId == category.id }
            (own.isEmpty() || budgets.isEmpty() || own[0].extra == budgets[0].extra).also { if (it) budgets += own }
        }
    if (old.isEmpty()) return
    val start = target ?: Category(newId, CategoryRules.life, now)
    val own = start.subcategories
    val missing = CategoryRules.lifeDetails.filter { name -> own.none { CategoryRules.normalized(it.name) == CategoryRules.normalized(name) } }
    val life = old.fold(start.copy(extra = start.extra.keep(own + missing.map { Subcategory(Subcategory.id(CategoryRules.normalized(it), start.id), it) }), updatedAt = now)) { all, (category, _) -> all.takeIn(category) }
    put(Kinds.categories, life)
    val moved = old.associateBy { it.first.id }
    fun pick(id: String?, entry: Subcategorised) = moved[id]?.let { (category, home) -> life.pick(entry, category, home) }
    // Just newer, so that the last category of a merchant is still the one the user gave last.
    for (t in book.transactions) pick(t.categoryId, t.extra)?.let { put(Kinds.transactions, t.with(it).copy(updatedAt = t.updatedAt + 1)) }
    for (item in book.recurring) pick(item.categoryId, item.extra)?.let { put(Kinds.recurring, item.copy(categoryId = life.id, extra = item.extra.with(it), updatedAt = now)) }
    for (item in book.subscriptions) pick(item.categoryId, item.extra)?.let { put(Kinds.subscriptions, item.copy(categoryId = life.id, extra = item.extra.with(it))) }
    for (plan in book.purchases) if (plan.categoryId in moved) put(Kinds.purchases, plan.copy(categoryId = life.id, updatedAt = now))
    for (t in book.items(TemplateType)) pick(t.categoryId, t)?.let { saveItem(TemplateType, t.copy(categoryId = life.id, detail = it.detail, subcategoryId = it.subcategoryId)) }
    for (bill in book.items(SharedBillType)) pick(bill.categoryId, bill)?.let { saveItem(SharedBillType, bill.copy(categoryId = life.id, detail = it.detail, subcategoryId = it.subcategoryId)) }
    // ponytail: a saved filter for Health now finds all of Life & Entertainment.
    for (id in moved.keys) replaceReferences(id, life.id)
    budgets.minByOrNull { it.id }?.let { keep ->
        put(Kinds.budgets, keep.copy(categoryId = life.id, limitSen = minOf(budgets.sumOf { it.limitSen }, Money.maxSen), updatedAt = now))
        for (budget in budgets) if (budget.id != keep.id) remove(Kinds.budgets, budget.id)
    }
    for (id in moved.keys) remove(Kinds.categories, id)
}

// MARK: Budgets and goals

val BudgetOrderType = ItemType<BudgetOrder>("budgetOrder", {
    put("ids", JSONArray(it.ids.map { id -> id.uppercase() }))
}, { BudgetOrder(texts("ids").orEmpty().map { it.lowercase() }) })

fun Book.orderedBudgets(): List<Budget> {
    val positions = item(BudgetOrderType, BudgetOrder.id)?.ids.orEmpty().distinct().withIndex().associate { it.value to it.index }
    return budgets.sortedWith(compareBy({ positions[it.id] ?: Int.MAX_VALUE }, { it.categoryId != null },
        { Normalizer.normalize(category(it.categoryId)?.name.orEmpty().lowercase(), Normalizer.Form.NFC) }, { it.id }))
}

fun Edit.moveBudget(id: String, target: String) {
    val ids = book.orderedBudgets().map { it.id }.toMutableList()
    val index = ids.indexOf(target)
    if (id == target || index < 0 || !ids.remove(id)) return
    ids.add(index, id)
    saveItem(BudgetOrderType, BudgetOrder(ids))
}

fun Edit.setBudget(categoryId: String?, limitSen: Long, extra: BudgetExtra? = null) {
    checkAmount(limitSen)
    if (categoryId != null && book.category(categoryId) == null) throw Problem(missing)
    val old = book.budgets.find { it.categoryId == categoryId } ?: Budget(newId(), categoryId, limitSen, now, now)
    put(Kinds.budgets, old.copy(limitSen = limitSen, updatedAt = now, extra = extra ?: old.extra))
}

fun Edit.saveGoal(id: String?, name: String, targetSen: Long, savedSen: Long, extra: GoalExtra? = null) {
    checkAmount(targetSen)
    if (savedSen < 0 || savedSen > Money.maxSen) throw Problem("Amount is too large.")
    val clean = checkName(name, book.goals.filter { it.id != id }.map { it.name })
    val old = if (id == null) SavingsGoal(newId(), clean, 0, 0, now, now) else book[Kinds.goals][id] ?: throw Problem(gone)
    val goal = old.copy(name = clean, targetSen = targetSen, savedSen = savedSen, updatedAt = now, extra = extra ?: old.extra)
    put(Kinds.goals, GoalPlan.saved(goal, Ledger.today(now)) ?: goal)
}

/**
 * Adds what savings goals add by themselves. The amount and the next date are in one row, so two phones that both do this
 * still add it once. Run it on synced data (see Sync), or an older copy could undo the other phone's change.
 */
fun Edit.saveDueGoals() = book.goals.forEach { goal -> GoalPlan.saved(goal, Ledger.today(now))?.let { put(Kinds.goals, it.copy(updatedAt = now)) } }

fun Edit.addToGoal(id: String, sen: Long) {
    checkAmount(sen)
    val goal = book[Kinds.goals][id] ?: throw Problem(gone)
    if (goal.savedSen + sen > Money.maxSen) throw Problem("Amount is too large.")
    put(Kinds.goals, goal.copy(savedSen = goal.savedSen + sen, updatedAt = now))
}

// MARK: Recurring

fun Edit.createRecurring(type: TransactionType, sen: Long, accountId: String, categoryId: String?, merchant: String?, note: String?, first: LocalDate) {
    saveRecurring(RecurringItem(newId(), type, sen, accountId, categoryId, merchant, note, first.dayOfMonth, first, true, now, now))
}

/** Adds it, or replaces the one with its id. What fell due before an edit, or while it was paused, is never recorded afterwards. */
fun Edit.saveRecurring(input: RecurringItem, running: Boolean = true) {
    val transfer = input.type == TransactionType.TRANSFER
    checkAmount(input.amountSen)
    if (transfer && input.extra.destinationId == null) throw Problem("Choose the account the money goes to.")
    if (transfer && input.extra.destinationId == input.accountId) throw Problem("A transfer needs two different accounts.")
    val category = input.categoryId.takeIf { !transfer }
    if (book.account(input.accountId) == null || (category != null && book.category(category) == null) || (transfer && book.account(input.extra.destinationId) == null)) throw Problem(missing)
    val cycle = input.extra.cycle.takeIf { it != RepeatCycle.MONTHLY }
    val skipped = input.extra.skipDays.orEmpty().filter { it in 1..7 }.distinct().sorted().takeIf { cycle == RepeatCycle.DAILY && it.isNotEmpty() }
    if (skipped?.size == 7) throw Problem("Choose a date.")
    val old = book[Kinds.recurring][input.id]
    // The 31st stays chosen while a short month has moved the date.
    var item = input.copy(categoryId = category, merchant = input.merchant.clean(), note = input.note.clean(), updatedAt = now, createdAt = old?.createdAt ?: now,
        dayOfMonth = old?.takeIf { it.nextDue == input.nextDue }?.dayOfMonth ?: input.nextDue.dayOfMonth,
        extra = RecurringExtra(cycle, skipped, input.extra.destinationId.takeIf { transfer }).with(CategoryPick.of(category, input.extra)))
    val today = Ledger.today(now)
    while (item.skips(item.nextDue) || (old != null && item.nextDue < today)) item = item.copy(nextDue = item.nextDate(item.nextDue))
    put(Kinds.recurring, item.running(running))
}

/** Records everything that fell due, once each. The same id on every phone, so two phones don't record it twice. */
fun Edit.generateDueRecurring() {
    val today = Ledger.today(now)
    for (item in book.recurring) if (item.isRunning && item.nextDue <= today) {
        // One item without its account must not hold up the others.
        if (book.account(item.accountId) == null) continue
        // Without its second account a transfer waits until the user chooses one.
        val to = item.extra.destinationId
        if (item.type == TransactionType.TRANSFER && (to == item.accountId || book.account(to) == null)) continue
        var due = item.nextDue
        while (due <= today) {
            val id = stableId("recurring|${item.id.uppercase()}|${due.epochSecond}")
            val t = Transaction(id, item.type, item.amountSen, due.startMs, item.accountId, to, categoryId = item.categoryId, merchant = item.merchant, note = item.note,
                createdAt = now, updatedAt = now, extra = TransactionExtra().with(CategoryPick.of(item.categoryId, item.extra)))
            check(t)
            if (id !in book[Kinds.transactions]) put(Kinds.transactions, t)
            due = item.nextDate(due)
        }
        put(Kinds.recurring, item.copy(nextDue = due, updatedAt = now))
    }
}

// MARK: Transactions

/** Written for a plan, so it can only change with the plan. Instalment payments are ordinary expenses. */
fun Book.isPlanRecord(id: String) = purchases.any { p -> p.expenseTransactionId == id || p.downPaymentTransactionId == id || p.adjustments.any { it.transactionId == id } }

/** Adds a transaction, or saves an edit, which confirms it. */
fun Edit.saveTransaction(t: Transaction) {
    val old = book[Kinds.transactions][t.id]
    if (old?.extra?.groupId != null || t.extra.groupId != null || t.extra.personalSen != null) throw Problem(editSplitInstead)
    if (t.type?.isAdjustment == true || old?.type?.isAdjustment == true) throw Problem("Change the balance from the account screen.")
    if (book.isPlanRecord(t.id)) throw Problem(PayLaterProblem.LINKED)
    val transfer = t.type == TransactionType.TRANSFER
    var csv = t.csvMetadata
    if (old != null && old.method != t.method && csv != null) csv = JSONObject(csv).put("payment_type", "").put("payment_type_local", "").toString()
    val base = if (old == null) t.copy(merchant = t.merchant.clean()) else t.copy(merchant = old.merchant, extra = t.extra.copy(detected = old.extra.detected, renamed = old.extra.renamed))
    val (named, hasLearned) = if (old == null) base to false else renamed(base, t.merchant)
    val cleared = old?.subscription?.takeIf {
        old.extra.matchedSubscription == true &&
            (t.type != TransactionType.EXPENSE || t.amountSen != old.amountSen || t.accountId != old.accountId || t.occurredAt != old.occurredAt)
    }
    val saved = named.copy(subscription = if (old != null && cleared == null) old.subscription else null,
        note = t.note.clean(), destinationId = t.destinationId.takeIf { transfer }, categoryId = t.categoryId.takeIf { !transfer },
        // The expense a refund was for can have been deleted on another phone.
        linkedId = t.linkedId.takeIf { t.type == TransactionType.REFUND && (it != old?.linkedId || it in book[Kinds.transactions]) }, autoCategory = false.takeIf { !transfer && t.categoryId != null },
        extra = named.extra.with(CategoryPick.of(t.categoryId.takeIf { !transfer }, t.extra))
            .copy(matchedSubscription = old?.extra?.matchedSubscription.takeIf { cleared == null },
                // When it no longer covers what it paid, those instalments open again.
                plans = old?.extra?.plans?.let { parts -> parts.takeIf { t.type == TransactionType.EXPENSE && parts.sumOf { it.amountSen } <= (t.amountSen ?: 0) } ?: emptyList() }),
        csvMetadata = csv, status = Status.CONFIRMED, reviewReason = null, updatedAt = now, createdAt = old?.createdAt ?: now)
    check(saved)
    if (old != null) checkPeople(old, saved)
    if (cleared != null) reopenSubscription(cleared, t.id)
    put(Kinds.transactions, saved)
    if (hasLearned) tidyNames()
}

/** Rows holding notification text are hidden instead of erased: the text is needed to write parsers. */
fun Edit.deleteTransaction(id: String) {
    val t = book[Kinds.transactions][id] ?: throw Problem(gone)
    if (t.extra.groupId != null) throw Problem(editSplitInstead)
    book.transactions.find { it.linkedId == id }?.let { throw Problem(book.refundProblem(it)) }
    if (book.isPlanRecord(id)) throw Problem(PayLaterProblem.LINKED)
    releasePeople(t)
    // The bill it paid opens again.
    t.subscription?.let { reopenSubscription(it, id) }
    if (t.rawText != null) put(Kinds.transactions, t.copy(status = Status.DISCARDED, linkedId = null, updatedAt = now)) else remove(Kinds.transactions, id)
}

internal fun Edit.reopenSubscription(link: SubscriptionLink, id: String) {
    val s = book[Kinds.subscriptions][link.subscriptionId] ?: return
    val previous = book[Kinds.transactions][link.previousPaymentId]?.takeIf { it.subscription?.subscriptionId == s.id && it.status == Status.CONFIRMED }?.id
    put(Kinds.subscriptions, s.copy(reopenedDates = (s.reopenedDates + link.date).distinct(),
        latestPaymentId = if (s.latestPaymentId == id) previous else s.latestPaymentId))
}

fun Edit.dismissReview(id: String) {
    val t = book[Kinds.transactions][id] ?: throw Problem(gone)
    put(Kinds.transactions, t.copy(status = Status.DISCARDED, updatedAt = now))
    filterReview() // the ones like it go too
}

/** The user says an alert that was put away by itself is a payment after all. Ones like it stay in Review from now on. */
fun Edit.keepAlert(id: String) {
    val t = book[Kinds.transactions][id] ?: throw Problem(gone)
    put(Kinds.transactions, t.copy(status = Status.NEEDS_REVIEW, reviewReason = AlertNoise.kept, updatedAt = now))
}

/** Puts adverts and notices in Review away. Also those from before Trekk could tell. */
fun Edit.filterReview() {
    for (t in book.review) if (AlertNoise.isUnread(t.reviewReason) && t.reviewReason != AlertNoise.kept) t.rawText?.let { AlertNoise.reason(it, book.transactions) }
        ?.let { put(Kinds.transactions, t.copy(status = Status.DISCARDED, reviewReason = it, updatedAt = now)) }
}

/**
 * Reads alerts again that are waiting in Review or were put away as adverts, and records the payments in them. Runs for a new
 * alert, when Trekk opens and right after an update, so each wording an update teaches also reaches the older alerts. Runs after
 * [pairOwnTransfers], which takes halves of a transfer first. One that may be recorded already, by hand for example, stays
 * where it is. Returns the ids of what was recorded.
 */
fun Edit.readReview(only: String? = null): List<String> {
    val past = book.transactions
    val recorded = book.confirmed
    return past.filter { only == null || it.id == only }.mapNotNull { t ->
        val waits = t.status == Status.NEEDS_REVIEW && AlertNoise.isUnread(t.reviewReason)
        if (!waits && !AlertNoise.isFiltered(t)) return@mapNotNull null
        val provider = book.account(t.accountId)?.provider ?: return@mapNotNull null
        val text = t.rawText ?: return@mapNotNull null
        // What was put away counts only in a wording that is known for sure.
        val read = NotificationParser.parse(provider, text) as? ParseResult.Parsed
            ?: (if (waits && !AlertNoise.isRejected(text, past)) AlertReader.read(text) else null) ?: return@mapNotNull null
        val isKnown = recorded.any {
            it.amountSen == read.amountSen && abs(it.occurredAt - t.occurredAt) < 86_400_000 &&
                (if (read.type == TransactionType.EXPENSE) it.accountId == t.accountId && it.type in setOf(TransactionType.EXPENSE, TransactionType.TRANSFER)
                else it.destinationId == t.accountId || (it.accountId == t.accountId && it.type in setOf(TransactionType.INCOME, TransactionType.REFUND)))
        }
        if (isKnown) return@mapNotNull null
        val pick = book.suggestCategory(read.merchant, read.type)
        put(Kinds.transactions, book.named(t.copy(extra = t.extra.copy(detected = null, renamed = null)), read.merchant).copy(type = read.type, amountSen = read.amountSen,
            method = read.method, status = Status.CONFIRMED, reviewReason = null, autoCategory = pick?.let { true }, updatedAt = now).with(pick))
        t.id
    }
}

/** Automatic logs without a real category that nobody has edited. */
fun Book.unsorted(): List<Transaction> = confirmed.filter {
    it.type == TransactionType.EXPENSE && (it.source == Source.NOTIFICATION || it.source == Source.WALLET) && it.merchant != null &&
        !it.extra.isBetweenPeople && !it.paysPlan && it.subscription == null && it.updatedAt == it.createdAt && isOther(it.categoryId) && (it.categoryId == null || it.autoCategory == true)
}
fun Book.isOther(id: String?) = CategoryRules.isOther(category(id))

/** [AlertPipeline.suggestCategory], also by the name that the user gave this merchant. */
fun Book.suggestCategory(merchant: String?, type: TransactionType = TransactionType.EXPENSE, note: String? = null): CategoryPick? {
    val pick = AlertPipeline.suggestCategory(merchant, transactions, categories, type, note)
    if (merchant.isNullOrBlank() || type == TransactionType.INCOME || !isOther(pick?.categoryId)) return pick
    val shown = displayName(merchant).takeIf { it != merchant } ?: return pick
    return AlertPipeline.suggestCategory(shown, transactions, categories, type)?.takeIf { !isOther(it.categoryId) } ?: pick
}

/** Tries history and the shop list again, which may know more by now. [LocalAi] takes the rest. */
fun Edit.categorizeLogged() {
    for (t in book.unsorted()) sortLogged(t.id, book.suggestCategory(t.detectedName) ?: continue)
}

/** Marked automatic, so it never teaches the shop's history. Does nothing if the row has changed meanwhile. */
fun Edit.sortLogged(id: String, pick: CategoryPick) {
    val t = book.unsorted().find { it.id == id } ?: return
    if (book.category(pick.categoryId) != null && !book.isOther(pick.categoryId)) put(Kinds.transactions, t.with(pick).copy(autoCategory = true, updatedAt = now))
}

/** Alerts no parser knew, still as they arrived. */
fun Book.unread(): List<Transaction> = review.filter {
    it.type == null && it.amountSen == null && it.reviewReason?.startsWith("Unrecognised") == true && it.rawText?.let(AiReading::mayHoldPayment) == true
}

/** Fills in a review item. It stays in Review until the user confirms it. */
fun Edit.fillReview(id: String, read: AiRead) {
    val t = book.unread().find { it.id == id } ?: return
    put(Kinds.transactions, book.named(t, read.who).copy(type = read.type, amountSen = read.amountSen, reviewReason = AiReading.reason, updatedAt = now))
}

/**
 * Turns two alerts about one move between the user's own accounts into a transfer. Runs after every alert and sync, and
 * when Trekk opens, because either half can arrive last. Returns what was paired.
 */
fun Edit.pairOwnTransfers(): List<OwnTransfers.Pair> = OwnTransfers.find(book.transactions).onEach { pair ->
    val all = book[Kinds.transactions]
    put(Kinds.transactions, book.takeName(pair.outgoing, all.getValue(pair.keep)).copy(type = TransactionType.TRANSFER, status = Status.CONFIRMED, amountSen = pair.outgoing.amountSen, occurredAt = pair.outgoing.occurredAt,
        accountId = pair.outgoing.accountId, destinationId = pair.incoming.accountId, categoryId = null, autoCategory = null,
        method = PaymentMethod.BANK_TRANSFER, reviewReason = null, updatedAt = now))
    put(Kinds.transactions, all.getValue(pair.remove).copy(status = Status.DISCARDED, reviewReason = OwnTransfers.halfReason, updatedAt = now))
}

/** Corrects fuel payments the bank reported as the amount on hold. Runs whenever [pairOwnTransfers] does, for the same reason. Returns what was corrected. */
fun Edit.settleFuelHolds(): List<FuelHold.Match> = FuelHold.find(book.transactions).onEach { match ->
    val all = book[Kinds.transactions]
    val payment = all.getValue(match.payment)
    if (payment.amountSen != match.amountSen || payment.reviewReason != FuelHold.doneReason) put(Kinds.transactions, payment.copy(amountSen = match.amountSen, reviewReason = FuelHold.doneReason, updatedAt = now))
    // Discarded, not deleted: its text is kept for the parsers.
    put(Kinds.transactions, all.getValue(match.alert).copy(status = Status.DISCARDED, reviewReason = FuelHold.doneReason, updatedAt = now))
}

// MARK: Profile

/** Both are optional. An empty name is no name. */
fun Edit.saveProfile(username: String?, picture: String?) {
    val name = username?.trim()?.ifEmpty { null }
    if (name != null && name.length > 60) throw Problem("Names can be at most 60 characters.")
    put(Kinds.profiles, Profile(name, picture, book.profile?.createdAt ?: now, now))
}

// MARK: CSV

/** [matchedAccounts]: accounts in the file that go into one with another name, as "Ryt Bank → RYT". */
class CsvPreview(val rows: List<CsvRow>, val skipped: Int, val newAccounts: List<String>, val matchedAccounts: List<String>, val newCategories: List<String>) {
    val expensesSen get() = rows.filter { it.type == TransactionType.EXPENSE }.sumOf { it.amountSen }
    val incomeSen get() = rows.filter { it.type == TransactionType.INCOME }.sumOf { it.amountSen }
}

/** The account with this name, or else the only one at the bank the name stands for. */
private fun Book.csvAccount(name: String): Account? = accounts.find { NameRules.fold(it.name) == NameRules.fold(name) }
    ?: Provider.named(name)?.let { bank -> accounts.filter { it.provider == bank }.singleOrNull() }

fun Book.previewCsv(rows: List<CsvRow>): CsvPreview {
    val known = mutableSetOf<String>()
    for (t in transactions) {
        t.csvImportKey?.let(known::add)
        val account = account(t.accountId)
        if (t.status == Status.CONFIRMED && t.type != null && t.amountSen != null && account != null)
            // Also as the bank wrote it: a file from before Trekk changed how it shows names has that.
            for (payee in setOf(t.merchant) + listOfNotNull(t.extra.detected, t.extra.detected?.let(CategoryRules::shortName))) known += WalletCsv.key(account.name, t.occurredAt, t.amountSen, t.type, t.note, payee)
    }
    val fresh = rows.filter { row ->
        val here = csvAccount(row.account)?.let { row.copy(fields = row.fields + ("account" to it.name)) } ?: row
        here.key !in known && known.add(row.key)
    }
    fun missing(names: List<String>, existing: List<String>, key: (String) -> String): List<String> {
        val seen = existing.map(key).toMutableSet()
        return names.filter { it.isNotEmpty() && seen.add(key(it)) }.sorted()
    }
    val unknown = missing(fresh.flatMap { listOf(it.account, it.destination) }, accounts.map { it.name }, NameRules::fold)
    return CsvPreview(fresh, rows.size - fresh.size, unknown.filter { csvAccount(it) == null }, unknown.mapNotNull { name -> csvAccount(name)?.let { "$name → ${it.name}" } },
        missing(fresh.filter { it.type != TransactionType.TRANSFER && it.pick(categories) == null }.map { it.category }, categories.map { it.name }, CategoryRules::categoryKey))
}

/** Checks for duplicates again, then saves the whole file or nothing. */
fun Edit.importCsv(rows: List<CsvRow>): CsvPreview {
    val preview = book.previewCsv(rows)
    for (name in preview.newAccounts) createAccount(name, Provider.named(name) ?: Provider.OTHER)
    for (name in preview.newCategories) put(Kinds.categories, Category(newId(), categoryName(name), now))
    // The subcategories that only the file knows.
    for (row in preview.rows.filter { it.subcategory.isNotEmpty() }.distinctBy { Triple(it.type, it.category, it.subcategory) }) {
        val pick = row.pick(book.categories) ?: continue
        val main = book.category(pick.categoryId) ?: continue
        val new = main.subcategory(pick) ?: continue
        if (main.subcategories.none { it.id == new.id }) put(Kinds.categories, main.copy(extra = main.extra.keep(main.subcategories + new.copy(archived = null)), updatedAt = now))
    }
    val categories = book.categories
    val picks = mutableMapOf<List<String>, CategoryPick?>()
    val transfer = TransactionType.TRANSFER
    for (row in preview.rows) {
        val account = book.csvAccount(row.account)
        val destination = if (row.type == transfer) book.csvAccount(row.destination) else null
        val t = Transaction(newId(), row.type, row.amountSen, row.at, account?.id.orEmpty(), destination?.id, null,
            row.fields["payee"], row.fields["note"], Source.CSV, method = row.method, createdAt = recordedAt(row.at, account, destination), updatedAt = now,
            csvMetadata = JSONObject(row.fields).toString(), csvImportKey = row.key).let { if (SmartName.looksDetected(it.merchant.orEmpty())) book.named(it, it.merchant) else it }
            .with(picks.getOrPut(listOf(row.type.wire, row.category, row.subcategory)) { row.pick(categories) })
        check(t)
        put(Kinds.transactions, t)
    }
    return preview
}

/** `createdAt` for an imported payment. One from before the user set the balance is already part of it. */
private fun Edit.recordedAt(at: Long, vararg accounts: Account?): Long = minOf(now, accounts.mapNotNull { it?.baselineAt }.filter { it > at }.minOrNull()?.minus(1) ?: now)

/** Saves the chosen statement rows: all of them, or none. */
fun Edit.importStatement(rows: List<StatementRow>, accountId: String) {
    val account = book.account(accountId) ?: throw Problem(missing)
    val history = book.transactions
    val categories = mutableMapOf<String, CategoryPick?>()
    for (row in rows) {
        val category = categories.getOrPut(row.text) { AlertPipeline.suggestCategory(row.text, history, book.categories) }
        val t = Transaction(newId(), if (row.incoming) TransactionType.INCOME else TransactionType.EXPENSE, row.amountSen, row.day.startMs, accountId,
            source = Source.CSV, autoCategory = true.takeIf { category != null },
            createdAt = recordedAt(row.day.startMs, account), updatedAt = now).let { book.named(it, row.text).with(category) }
        check(t)
        put(Kinds.transactions, t)
    }
}

fun csvFields(metadata: String): Map<String, String> = JSONObject(metadata).let { row -> row.keys().asSequence().associateWith(row::getString) }
fun Book.exportCsv() = WalletCsv.export(transactions, accounts, categories, ::csvFields)
