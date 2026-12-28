package com.amiryzat.trekk

import android.database.sqlite.SQLiteDatabase
import androidx.test.platform.app.InstrumentationRegistry
import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

/** Own databases, never the app's. Every name and amount is synthetic. Mostly ported from PayLaterTests and SyncTests. */
class StoreTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext
    private fun day(y: Int, m: Int, d: Int) = LocalDate.of(y, m, d)
    private fun phone() = Store(context, null)
    private fun assertProblem(message: String, block: () -> Unit) = assertEquals(message, assertThrows(Problem::class.java) { block() }.message)
    private fun Store.account(name: String, provider: Provider = Provider.RYT, sen: Long = 0, now: Long = System.currentTimeMillis()) = write(now) { createAccount(name, provider, sen) }
    private fun expense(account: String, sen: Long, category: String? = null, at: Long = System.currentTimeMillis()) =
        Transaction(newId(), TransactionType.EXPENSE, sen, at, account, categoryId = category, merchant = "Synthetic shop", createdAt = at, updatedAt = at)

    // MARK: Upgrade

    @Test fun upgradeFrom02KeepsEverything() {
        context.deleteDatabase("upgrade-test.db")
        val old = context.openOrCreateDatabase("upgrade-test.db", 0, null)
        for (sql in listOf("CREATE TABLE accounts(id TEXT PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE, provider TEXT NOT NULL, starting_sen INTEGER NOT NULL, created_at INTEGER NOT NULL, baseline_at INTEGER)",
            "CREATE TABLE categories(id TEXT PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE, created_at INTEGER NOT NULL)",
            "CREATE TABLE transactions(id TEXT PRIMARY KEY, type TEXT, amount_sen INTEGER, occurred_at INTEGER NOT NULL, account_id TEXT NOT NULL, destination_id TEXT, category_id TEXT, merchant TEXT, note TEXT, source TEXT NOT NULL, status TEXT NOT NULL, method TEXT, raw_text TEXT, review_reason TEXT, auto_category INTEGER NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, linked_id TEXT, locked INTEGER NOT NULL DEFAULT 0, logged_by TEXT)",
            "CREATE TABLE apps(package TEXT PRIMARY KEY, label TEXT NOT NULL, account_id TEXT NOT NULL, linked_at INTEGER NOT NULL, last_alert_at INTEGER)",
            "CREATE TABLE seen(package TEXT NOT NULL, hash TEXT NOT NULL, at INTEGER NOT NULL)",
            "CREATE TABLE outbox(tbl TEXT NOT NULL, id TEXT NOT NULL, deletion INTEGER NOT NULL, edited_at INTEGER NOT NULL, mutation_id TEXT NOT NULL, PRIMARY KEY(tbl, id))",
            "CREATE TABLE plans(id TEXT PRIMARY KEY, transaction_id TEXT)", "CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)",
            "INSERT INTO accounts VALUES('a','Synthetic','CREDIT_CARD',5000,1000,2000)", "INSERT INTO categories VALUES('c','Food',1000)",
            "INSERT INTO transactions VALUES('t','EXPENSE',1250,3000,'a',NULL,'c','Kedai ☕️','n','NOTIFICATION','CONFIRMED','BANK_TRANSFER',NULL,NULL,1,3000,3000,NULL,0,'d')",
            "INSERT INTO transactions VALUES('r',NULL,NULL,4000,'a',NULL,NULL,NULL,NULL,'NOTIFICATION','NEEDS_REVIEW',NULL,'raw','why',0,4000,4000,NULL,0,'d')",
            "INSERT INTO apps VALUES('com.test','Test','a',1,2)", "INSERT INTO meta VALUES('user','u')", "INSERT INTO meta VALUES('cursor.accounts','x')",
            "INSERT INTO outbox VALUES('transactions','t',0,3000,'m')")) old.execSQL(sql)
        old.version = 2
        old.close()
        val store = Store(context, "upgrade-test.db")
        val book = store.book()
        assertEquals(Account("a", "Synthetic", Provider.CREDIT_CARD, 5_000, 1_000, 2_000), book.accounts.single())
        assertEquals(Category("c", "Food", 1_000), book.categories.single())
        assertEquals(Transaction("t", TransactionType.EXPENSE, 1_250, 3_000, "a", null, "c", "Kedai ☕️", "n", Source.NOTIFICATION, Status.CONFIRMED, PaymentMethod.BANK_TRANSFER,
            autoCategory = true, createdAt = 3_000, updatedAt = 3_000, loggedBy = "d"), book.confirmed.single())
        assertEquals("raw", book.review.single().rawText)
        assertEquals(3_750L, book.balances["a"])
        assertEquals("a", book.apps.single().accountId)
        val sync = SyncStore(store)
        assertEquals("u", sync.userId); assertNull("downloads everything again", sync.cursor("accounts")); assertEquals(1, sync.waiting)
        // An edit still waiting to go up must not wipe what only the cloud row has.
        val cloud = Kinds.transactions.encode(book.confirmed.single()).put("csv_metadata", "{}").put("subscription_id", "s").put("subscription_billing_date", "2026-12-01T16:00:00+00:00")
            .put("edited_at", "1970-01-01T00:00:01+00:00").put("merchant", "Old name").put("created_at", "1970-01-01T00:00:03.000400+00:00").put("deleted_at", JSONObject.NULL).put("updated_at", "2026-12-23T00:00:00+00:00")
        assertTrue(sync.apply(mapOf("transactions" to JSONArray(listOf(cloud))), false))
        val sent = sync.outgoing(emptySet()).single().rows.single()
        assertEquals(listOf("Kedai ☕️", "{}", "s", "1970-01-01T00:00:03.000400+00:00"), listOf("merchant", "csv_metadata", "subscription_id", "created_at").map(sent::getString))
        store.close()
        context.deleteDatabase("upgrade-test.db")
    }

    // MARK: Rules

    @Test fun accountsAndBalances() {
        val store = phone()
        val a = store.account("Synthetic A", sen = 10_000)
        assertProblem("That name is already used.") { store.account("synthetic a") }
        val t = expense(a.id, 1_500, store.book().categories[0].id)
        store.write { saveTransaction(t) }
        Thread.sleep(5) // what is recorded in the same millisecond counts after the change
        store.write { adjustBalance(a.id, 20_000, " count ") }
        assertEquals(20_000L, store.book().balances[a.id])
        assertEquals(11_500L, store.book().confirmed.first { it.type == TransactionType.BALANCE_INCREASE }.amountSen)
        assertProblem("Enter a balance different from the current balance.") { store.write { adjustBalance(a.id, 20_000, "") } }
        Thread.sleep(5)
        store.write { saveTransaction(expense(a.id, 500)) }
        assertEquals(19_500L, store.book().balances[a.id])
        assertProblem("Still used by 3 transactions.") { store.write { deleteAccount(a.id) } }
        val b = store.account("Synthetic B")
        store.write { deleteAccount(a.id, b.id) }
        assertTrue(store.book().transactions.all { it.accountId == b.id })
    }

    @Test fun deletingACategoryMovesEverythingAndItsBudget() {
        val store = phone()
        val (food, groceries) = listOf("Food", "Groceries").map { name -> store.book().categories.first { it.name == name } }
        val a = store.account("Synthetic A")
        store.write { saveTransaction(expense(a.id, 100, food.id)); setBudget(food.id, 5_000); setBudget(food.id, 6_000) }
        assertProblem("Choose a category to move the budget to.") { store.write { deleteCategory(food.id, move = true) } }
        store.write { deleteCategory(food.id, move = true, to = groceries.id) }
        assertEquals(groceries.id to 6_000L, store.book().budgets.single().let { it.categoryId to it.limitSen })
        assertEquals(groceries.id, store.book().confirmed.single().categoryId)
    }

    @Test fun recurringRecordsEachMonthOnceAndKeepsTheDay() {
        val store = phone()
        val a = store.account("Synthetic A")
        store.write { createRecurring(TransactionType.INCOME, 100_000, a.id, null, "Synthetic pay", null, day(2027, 1, 31)) }
        repeat(2) { store.write(day(2027, 3, 5).startMs) { generateDueRecurring() } }
        assertEquals(listOf(day(2027, 2, 28), day(2027, 1, 31)), store.book().confirmed.map { Ledger.day(it.occurredAt) })
        assertEquals(day(2027, 3, 31), store.book().recurring.single().nextDue)
    }

    @Test fun automaticBillsPayOnceAndUndoReopens() {
        val store = phone()
        val a = store.account("Synthetic A", sen = 100_000)
        val s = Subscription(newId(), "Synthetic music", 1_500, scheduled = day(2027, 1, 10), showsInBills = true, payment = BillPayment.AUTOMATIC, accountId = a.id)
        store.write(day(2027, 1, 5).startMs) { saveSubscription(s, s.scheduled, null) }
        repeat(2) { store.write(day(2027, 2, 12).startMs) { payDueSubscriptions() } }
        val paid = store.book().confirmed
        assertEquals(listOf(day(2027, 2, 10), day(2027, 1, 10)), paid.map { it.subscription!!.date })
        assertEquals(day(2027, 3, 10), store.book().subscriptions.single().nextDate)
        store.write { deleteTransaction(paid[0].id) }
        assertEquals(day(2027, 2, 10), store.book().subscriptions.single().nextDate)
        store.write(day(2027, 2, 13).startMs) { payDueSubscriptions() }
        assertEquals("a reopened bill waits for a tick", 1, store.book().confirmed.size)
        store.write(day(2027, 2, 13).startMs) { tickBill(s.id, day(2027, 2, 10)); tickBill(s.id, day(2027, 2, 10)) }
        assertEquals(2, store.book().confirmed.size)
        // An edit that leaves the date alone keeps the schedule.
        val now = store.book().subscriptions.single()
        store.write(day(2027, 2, 13).startMs) { saveSubscription(now.copy(amountSen = 2_000), now.nextDate, now.nextDate) }
        assertEquals(day(2027, 3, 10) to 2_000L, store.book().subscriptions.single().let { it.nextDate to it.amountSen })
    }

    private class Plan(val store: Store, val bank: Account, val account: String, val purchase: Purchase)
    private fun plan(mode: BillPayment = BillPayment.ON_CHECK, paidBefore: Int = 0, down: Long = 0): Plan {
        val store = phone()
        val now = day(2027, 1, 5).startMs
        val bank = store.account("Synthetic bank", sen = 100_000, now = now)
        return store.write(now) {
            val account = payLaterAccountId(PayLaterProvider.SPAYLATER, day(2027, 1, 10))
            assertEquals(account, payLaterAccountId(PayLaterProvider.SPAYLATER, day(2027, 1, 10)))
            Plan(store, bank, account, savePurchase(Purchase(accountId = account, item = "Synthetic phone", purchasedAt = day(2027, 1, 2).startMs, originalPriceSen = 30_000 + down, downPaymentSen = down,
                downPaymentAccountId = bank.id, schedule = PayLaterMath.schedule(30_000, 3, day(2027, 1, 10)), paidFromAccountId = bank.id, paidBeforeCount = paidBefore, tracksInBills = true,
                paymentMode = mode, createdAt = now, updatedAt = now)))
        }
    }

    /** The down payment and every payment carry the plan's subcategory. One the user gave a single payment stays until the plan's own changes. */
    @Test fun paymentsCarryTheSubcategoryOfThePlan() = plan(down = 2_000).run {
        val transport = store.book().categories.first { it.name == "Transport" }
        val (one, other) = CategoryPick(transport, transport.choices.first()) to CategoryPick(transport, transport.choices.last())
        fun saved() = store.book().purchases.single()
        fun picks() = store.book().confirmed.map { it.pick }.toSet()
        store.write { savePurchase(saved().with(one)) }
        assertEquals(one, saved().pick); assertEquals(setOf(one), picks())
        store.write { tickInstalment(purchase.id, 1) }
        assertEquals(setOf(one), picks())
        val payment = store.book().confirmed.first { it.id != purchase.downPaymentTransactionId }
        store.write { saveTransaction(payment.copy(extra = payment.extra.copy(subcategoryId = other.subcategoryId, detail = other.detail))) }
        store.write { savePurchase(saved()) }
        assertEquals(setOf(one, other), picks())
        store.write { savePurchase(saved().with(CategoryPick(transport.id))) }
        assertEquals(setOf(CategoryPick(transport.id)), picks())
    }

    @Test fun onlyPaidInstalmentsAndTheDownPaymentAreSpending() = plan(down = 2_000).run {
        assertEquals(98_000L, store.book().balances[bank.id])
        assertEquals(-30_000L, store.book().balances[account])
        val at = day(2027, 1, 9).startMs
        store.write(at) { recordPayment(account, bank.id, 12_000, at, null) }
        assertProblem(PayLaterProblem.DUPLICATE) { store.write(at + 1) { recordPayment(account, bank.id, 12_000, at, null) } }
        assertEquals(18_000L, store.book().ledger.outstandingSen)
        assertProblem(PayLaterProblem.LINKED) { store.write { deleteTransaction(purchase.downPaymentTransactionId!!) } }
        store.write { addAdjustment(purchase.id, Adjustment(kind = AdjustmentKind.REFUND, at = at, principalDeltaSen = -5_000, feeDeltaSen = 0)) }
        assertEquals(13_000L, store.book().ledger.outstandingSen)
        store.write { settlePurchase(purchase.id, 12_500, at, bank.id) }
        assertEquals(0L, store.book().ledger.outstandingSen)
        assertEquals(100_000L - 2_000 - 12_000 - 12_500, store.book().balances[bank.id])
        store.write { deletePurchase(purchase.id) }
        assertEquals("money that left stays", 3, store.book().confirmed.size)
    }

    @Test fun ticksAndAutomaticPlans() {
        plan(paidBefore = 1).run {
            store.write { tickInstalment(purchase.id, 3) }
            assertEquals(listOf(0L, 10_000L, 0L), store.book().ledger.lines(purchase.id).map { it.remainingSen })
            store.write { untickInstalment(purchase.id, 3) }
            assertEquals(20_000L, store.book().ledger.outstandingSen)
            assertProblem(PayLaterProblem.PAID_BEFORE_TRACKING) { store.write { untickInstalment(purchase.id, 1) } }
        }
        plan(BillPayment.AUTOMATIC).run {
            repeat(2) { store.write(day(2027, 2, 11).startMs) { payDueInstalments() } }
            assertEquals(2, store.book().confirmed.size)
            store.write { deleteTransaction(store.book().confirmed[0].id) }
            store.write(day(2027, 2, 12).startMs) { payDueInstalments() }
            assertEquals("a removed payment doesn't come back", 1, store.book().confirmed.size)
        }
        plan(BillPayment.REMINDER).run {
            store.write { tickInstalment(purchase.id, 1) }
            assertEquals(0 to 1, store.book().confirmed.size to store.book().ledger.paidCount(purchase.id))
        }
    }

    @Test fun csvImportIsAllOrNothing() {
        val store = phone()
        val text = "account;category;currency;amount;type;payment_type;note;date;payee;labels\nTest account;Test custom;MYR;-12.34;Expenses;DEBIT_CARD;n;2026-10-04 13:14:15;Test payee;x/y"
        val rows = WalletCsv.parse(text)
        assertEquals(1, store.write { importCsv(rows + rows) }.rows.size)
        assertEquals(0, store.write { importCsv(rows) }.rows.size)
        val t = store.book().confirmed.single()
        assertEquals(rows[0].key, WalletCsv.parse(store.book().exportCsv()).single().key)
        store.write { saveTransaction(t.copy(method = null)) }
        assertEquals(listOf("", "x/y"), WalletCsv.parse(store.book().exportCsv()).single().fields.let { listOf(it["payment_type"], it["labels"]) })
        assertThrows(Problem::class.java) { store.write { importCsv(listOf(rows[0].copy(fields = rows[0].fields + ("account" to "Another"), amountSen = 0))) } }
        assertEquals(1 to 1, store.book().accounts.size to store.book().confirmed.size)
    }

    @Test fun accountOrderKeepsThePaymentAccountAndBalance() {
        val store = Store(context, null)
        try {
            val first = store.account("Synthetic Alpha", sen = 1_000)
            val second = store.account("Synthetic Beta", sen = 2_000)
            val stamp = System.currentTimeMillis()
            val payment = Transaction(newId(), TransactionType.EXPENSE, 100, stamp, first.id, createdAt = stamp, updatedAt = stamp)
            store.write { saveTransaction(payment); arrangeAccounts(listOf(second.id, first.id)) }
            val extra = store.account("Another synthetic account")
            store.write { updateAccount(second.id, "Synthetic Z", second.provider) }
            val book = store.book()
            assertEquals(listOf(second.id, first.id, extra.id), book.payable.map { it.id })
            assertEquals(first.id, book.confirmed.single().accountId)
            assertEquals(900L, book.balances[first.id])
        } finally { store.close() }
    }

    /** "Ryt Bank" in a file once made a second account beside "RYT", and November's payments moved the total. */
    @Test fun aBanksNameInAFileGoesToTheAccountAtThatBank() {
        val store = phone()
        val set = day(2026, 11, 1).startMs
        store.write(set) { createAccount("RYT", Provider.RYT) }
        val mine = store.book().accounts.single().id
        store.write(set) { setOpeningBalance(mine, 50_000) }
        fun rows(name: String, date: String = "2026-10-04 13:14:15") =
            WalletCsv.parse("account;category;currency;amount;type;payment_type;note;date;payee;labels\n$name;Test custom;MYR;-12.34;Expenses;DEBIT_CARD;n;$date;Test payee;x")
        fun balance() = store.book().let { Ledger.balanceSen(it.accounts.first { a -> a.id == mine }, it.transactions) }
        val preview = store.book().previewCsv(rows("Ryt Bank"))
        assertEquals(emptyList<String>() to listOf("Ryt Bank → RYT"), preview.newAccounts to preview.matchedAccounts)
        store.write(set) { importCsv(rows("Ryt Bank")) }
        assertEquals(mine to 50_000L, store.book().confirmed.single().accountId to balance())
        assertEquals(0 to 0, store.book().previewCsv(rows("Ryt Bank")).rows.size to store.book().previewCsv(rows("RYT")).rows.size)
        store.write(set) { importCsv(rows("ryt bank", "2026-11-02 10:00:00")) }
        assertEquals(50_000L - 1234, balance())
        assertEquals(listOf("Ryt Savings"), store.book().previewCsv(rows("Ryt Savings")).newAccounts)
        store.write(set) { createAccount("RYT joint", Provider.RYT) }
        assertEquals("two accounts at the bank: no guess", listOf("Ryt Bank"), store.book().previewCsv(rows("Ryt Bank", "2026-10-05 10:00:00")).newAccounts)
    }

    // MARK: Sync, with a server in memory

    private class Server {
        val tables = mutableMapOf<String, MutableMap<String, JSONObject>>()
        var clock = 0
        fun rows(table: String, cursor: String?) = JSONArray(tables[table].orEmpty().values.filter { cursor == null || it.getString("updated_at") > cursor }.sortedBy { it.getString("updated_at") }.map { JSONObject(it.toString()) })
        fun put(table: String, row: JSONObject) {
            val saved = JSONObject((tables.getOrPut(table) { mutableMapOf() }[row.getString("id")] ?: JSONObject()).toString())
            if (saved.has("edited_at") && millis(saved.getString("edited_at")) > millis(row.getString("edited_at"))) return
            row.keys().forEach { saved.put(it, row.get(it)) }
            tables.getValue(table)[row.getString("id")] = saved.put("updated_at", "2026-12-23T00:00:00.%06d+00:00".format(++clock))
        }
        fun pass(phone: Store) {
            val sync = SyncStore(phone)
            var keep = false
            while (!sync.apply(Kinds.all.reversed().associate { it.table to rows(it.table, sync.cursor(it.table)) }, keep)) keep = true
            for (batch in sync.outgoing(emptySet())) {
                assertEquals("one batch, one set of columns", 1, batch.rows.map { it.keys().asSequence().toSet() }.toSet().size.coerceAtLeast(1))
                batch.rows.forEach { put(batch.table, it) }
                batch.deletions.forEach { put(batch.table, JSONObject(it.toString()).put("deleted_at", it.get("edited_at"))) }
                sync.uploaded(batch)
            }
            assertEquals(0, sync.waiting)
        }
    }
    private fun Store.link() = SyncStore(this).link("user", "test@example.com")
    private fun contents(store: Store) = Kinds.all.associate { kind -> kind.table to store.book()[kind].values.map { kind.table to it }.toSet() }

    @Test fun learnedNamesTravelWithoutNeedlessUploads() {
        val server = Server()
        val a = phone(); val b = phone()
        val shop = "KEDAI SYNTHETIC SDN BHD"
        val account = a.account("Synthetic Ryt").id
        a.link(); b.link()
        fun log(store: Store, sen: Long, at: Long) = store.write { linkApp("com.test.ryt$at", "Ryt Bank", account, at - 1); }.let { store.handle("com.test.ryt$at", "Synthetic", "RM$sen.00 paid at $shop using your Main Account.", at, at)!! }
        fun sync(vararg phones: Store) = phones.forEach(server::pass)
        val now = System.currentTimeMillis()
        val row = log(a, 5, now)
        sync(a, b)
        fun name(store: Store) = store.book()[Kinds.transactions].getValue(row.id).merchant
        assertEquals("Kedai Synthetic", name(b))
        a.write { tidyNames() }
        assertEquals("nobody uploads what every phone works out", 0, SyncStore(a).waiting)
        a.write { saveTransaction(book[Kinds.transactions].getValue(row.id).copy(merchant = "Uncle")) }
        sync(a, b)
        assertEquals("Uncle", log(b, 7, now + 3_600_000).merchant)
        // Forgotten on one, learned again on the other.
        b.write { forgetLearnedNames(book.learnedNames.map { it.id }) }
        sync(b, a)
        assertEquals(emptyList<Any>(), a.book().learnedNames)
        a.write { saveTransaction(book[Kinds.transactions].getValue(row.id).copy(merchant = "Uncle Two")) }
        sync(a, b)
        assertEquals("Uncle Two", b.book().learnedNames.single().name)
        assertEquals(listOf("Uncle Two", "Uncle Two"), b.book().confirmed.map { it.merchant })
    }

    /** The same text is in the iPhone's ItemsTests: both apps must read and write it alike. */
    @Test fun extrasAndItemsUseTheIPhonesJson() {
        val wire = """{"debtID":"11111111-2222-4333-8444-55555555AAAA","detail":"Fuel","items":[{"amountSen":1250,"name":"Synthetic A","quantity":2},{"amountSen":-100,"name":"Discount"}],"leftOut":true}"""
        val goalWire = """{"autoCycle":"fortnightly","autoNext":819820800,"autoSen":5000,"deadline":851356800}"""
        fun same(a: String, b: String) = assertEquals(JSONObject(a).let { o -> o.keys().asSequence().associateWith { o.get(it).toString() } }, JSONObject(b).let { o -> o.keys().asSequence().associateWith { o.get(it).toString() } })
        val extra = TransactionExtra(true, "Fuel", "11111111-2222-4333-8444-55555555aaaa", null, listOf(ReceiptLine("Synthetic A", 1250, 2), ReceiptLine("Discount", -100)))
        val t = expense("a", 100).copy(extra = extra)
        val row = Kinds.transactions.encode(t)
        assertEquals(extra, Kinds.transactions.decode(row.put("extra", JSONObject(wire))).extra)
        assertEquals(extra, Kinds.transactions.decode(JSONObject(Kinds.transactions.encode(t).toString())).extra)
        assertEquals("nothing filled in is null", JSONObject.NULL, Kinds.transactions.encode(expense("a", 100)).get("extra"))
        val goal = Kinds.goals.decode(JSONObject(Kinds.goals.encode(SavingsGoal("g", "G", 1, 0, 0, 0)).toString()).put("extra", JSONObject(goalWire)))
        assertEquals(GoalExtra(day(2027, 12, 25), 5_000, RepeatCycle.FORTNIGHTLY, day(2026, 12, 25)), goal.extra)
        same(goalWire, Kinds.goals.encode(goal).getJSONObject("extra").toString())

        // A small record of its own, and a moved account inside it.
        val type = ItemType<Item>("sample", { put("name", it.data); putId("accountID", it.kind) }, { id -> Item(id, id("accountID").orEmpty(), getString("name"), 0, 0) })
        val store = phone()
        val old = store.account("Synthetic A"); val new = store.account("Synthetic B")
        store.write { saveTransaction(expense(old.id, 100)); saveItem(type, Item("i", old.id, "One", 0, 0)) }
        assertEquals(old.id, store.book().items(type).single().kind)
        store.write { deleteAccount(old.id, new.id) }
        assertEquals(new.id, store.book().items(type).single().kind)
        assertEquals("another kind isn't read", 0, store.book().items(ItemType<Item>("other", {}, { Item(it, "", "", 0, 0) })).size)
        store.write { deleteItem("i") }
        assertTrue(store.book().items(type).isEmpty())
    }

    @Test fun leftOutRowsMoveTheBalanceOnly() {
        val store = phone()
        val a = store.account("Synthetic", sen = 10_000)
        store.write { saveTransaction(expense(a.id, 1_000).copy(extra = TransactionExtra(leftOut = true))); saveTransaction(expense(a.id, 1_000)) }
        assertEquals(1_000L, Ledger.totals(store.book().transactions, java.time.YearMonth.from(Ledger.today())).spendingSen)
        assertEquals(8_000L, store.book().balances[a.id])
    }

    @Test fun separateRepaymentsSurviveOfflineSync() {
        val a = phone()
        val b = phone()
        val server = Server()
        val bank = a.account("Synthetic", sen = 10000).id
        val me = BillPerson(name = "Me", isMe = true, paidSen = 3000)
        val friend = BillPerson(name = "Friend")
        val bill = SharedBill(totalSen = 3000, accountId = bank, people = listOf(me, friend, BillPerson(name = "Other")))
        a.write { saveSharedBill(bill) }
        a.link(); server.pass(a)
        b.link(); server.pass(b)
        for (store in listOf(a, b)) {
            val start = store.book().sharedBill(bill.id)!!
            store.write { settleBill(start, BillSettlement(billId = bill.id, from = friend.id, to = me.id, amountSen = if (store === a) 300 else 700), bank) }
        }
        repeat(2) { server.pass(a); server.pass(b) }
        for (store in listOf(a, b)) {
            val saved = store.book().sharedBill(bill.id)!!
            assertTrue(store.book().hasLinks(saved))
            assertEquals(2, saved.payments.size)
            assertEquals(8000L, store.book().availableSen)
            assertEquals(1000L, store.book().confirmed.sumOf(Ledger::spendingSen))
            assertEquals(1000L, saved.calculate().net[me.id])
        }
    }

    @Test fun everythingRoundTripsToAnotherPhone() {
        val one = plan(BillPayment.REMINDER, down = 1_000)
        one.store.write {
            setMoney(MoneySetting.buffer, 20_000); saveGoal(null, "Synthetic goal", 50_000, 100); setBudget(null, 90_000)
            createRecurring(TransactionType.EXPENSE, 100, one.bank.id, null, null, "n", day(2099, 1, 31))
            val s = Subscription(newId(), "Synthetic", 100, "bG9nbw==", BillingCycle.QUARTERLY, day(2099, 1, 31), showsInBills = true, method = PaymentMethod.QR)
            saveSubscription(s, s.scheduled, null); tickBill(s.id, s.scheduled)
            tickInstalment(one.purchase.id, 1)
            addAdjustment(one.purchase.id, Adjustment(kind = AdjustmentKind.FEE_CORRECTION, at = 1_800_000_000_500, principalDeltaSen = 0, feeDeltaSen = 7, note = "n"))
            saveProfile(" Synthetic ", "cGljdHVyZQ==")
            saveCategory(null, "Synthetic hobby", "gift", 0x123456)
        }
        val server = Server()
        one.store.link(); server.pass(one.store)
        val two = phone()
        two.link(); server.pass(two)
        for (kind in Kinds.all) assertEquals(kind.table, contents(one.store)[kind.table], contents(two)[kind.table])
        assertEquals(20_000L, two.book().setting(MoneySetting.buffer))
        // Back and forth changes nothing more.
        val clock = server.clock
        server.pass(two); server.pass(one.store)
        assertEquals(clock, server.clock)
    }

    /** The iPhone logs one bank, this phone gets an alert it can't read from another: one transfer on both, whichever arrives last. */
    @Test fun anUnreadAlertPairsWithTheOtherPhonesBank() {
        for (alertFirst in listOf(true, false)) {
            val server = Server()
            val (iphone, android) = phone() to phone()
            val ryt = iphone.account("Synthetic Ryt", sen = 50_000, now = 1_000)
            val bank = iphone.account("Synthetic Maybank", Provider.MAYBANK, now = 1_000)
            iphone.link(); server.pass(iphone); android.link(); server.pass(android)
            android.write(1_500) { linkApp("com.test.bank", "Maybank2u", bank.id) }
            val at = 1_800_000_000_000L
            val pay = { iphone.write(at) { put(Kinds.transactions, Transaction(newId(), TransactionType.EXPENSE, 10_000, at, ryt.id, merchant = "UJIAN", source = Source.NOTIFICATION, method = PaymentMethod.BANK_TRANSFER, createdAt = at, updatedAt = at, loggedBy = "iphone")) }; server.pass(iphone) }
            val alert = { android.handle("com.test.bank", "Synthetic", "RM100.00 has been credited to your account", at + 60_000, at + 60_000); server.pass(android) }
            if (alertFirst) { alert(); pay() } else { pay(); alert() }
            repeat(2) { server.pass(iphone); server.pass(android) }
            assertEquals(contents(iphone), contents(android))
            for (book in listOf(iphone.book(), android.book())) {
                val t = book.confirmed.single()
                assertEquals(listOf(TransactionType.TRANSFER, ryt.id, bank.id), listOf(t.type, t.accountId, t.destinationId))
                assertEquals(0L, Ledger.totals(book.confirmed, java.time.YearMonth.from(Ledger.day(at))).spendingSen)
                assertEquals(0, book.review.size)
                assertEquals("alert text is kept for the parsers", OwnTransfers.halfReason, book.transactions.single { it.rawText != null }.reviewReason)
                assertEquals(40_000L to 10_000L, book.balances[ryt.id] to book.balances[bank.id])
            }
        }
    }

    /** What the notifications say, also when the other half comes from another phone after this one's was shown. */
    @Test fun noticesSayTransfer() {
        val server = Server()
        val (iphone, android) = phone() to phone()
        val at = 1_800_000_000_000L
        val ryt = iphone.account("Synthetic Ryt", now = 1_000)
        val mae = iphone.account("Synthetic Maybank", Provider.MAYBANK, now = 1_000)
        val tng = iphone.account("Synthetic TNG", Provider.TNG, now = 1_000)
        iphone.link(); server.pass(iphone); android.link(); server.pass(android)
        android.write(1_500) { linkApp("com.test.mae", "MAE", mae.id); linkApp("com.test.tng", "TNG eWallet", tng.id, since = 1_200) }
        assertEquals(1_200L, android.book().apps.single { it.packageName == "com.test.tng" }.linkedAt)
        fun received(at: Long) = android.handle("com.test.mae", "Maybank2u: Funds Received", "You\u2019ve just received RM 1.00 in your account ending ***0000. REF: 20260101TEST$at", at, at)!!
        val half = received(at)
        assertEquals("Logged RM 1.00" to "Synthetic Maybank", Notices.text(android.book(), half))
        val before = android.book()
        iphone.write(at) { put(Kinds.transactions, Transaction(newId(), TransactionType.EXPENSE, 100, at - 1000, ryt.id, merchant = "UJIAN", source = Source.NOTIFICATION, method = PaymentMethod.BANK_TRANSFER, createdAt = at - 1000, updatedAt = at, loggedBy = "iphone")) }
        server.pass(iphone); repeat(2) { server.pass(android); server.pass(iphone) }
        val after = android.book()
        assertEquals("nothing on screen", emptyList<Any>(), Notices.changed(before, after, emptySet()))
        val (old, transfer) = Notices.changed(before, after, setOf(half.id.hashCode())).single()
        assertEquals(half.id, old.id)
        assertEquals("Saved as a transfer ✓ RM 1.00" to "Synthetic Ryt → Synthetic Maybank", Notices.text(after, transfer!!))
        // Both on this phone: the second alert is the transfer.
        android.handle("com.test.tng", "DuitNow Transfer is successful!", "You have successfully transferred RM 1.00 to UJIAN.", at + 3_600_000, at + 3_600_000)
        assertEquals("Synthetic TNG → Synthetic Maybank", Notices.text(android.book(), received(at + 3_601_000)).second)
        assertEquals(emptyList<Any>(), Notices.changed(after, after, after.transactions.map { it.id.hashCode() }.toSet()))
    }

    /** Setel's alert has the final price of a payment the bank reported as the amount on hold, whichever comes first. */
    @Test fun setelsFinalPriceReplacesTheHold() {
        val at = 1_800_000_000_000L
        for (holdFirst in listOf(true, false)) {
            val store = phone()
            val ryt = store.account("Synthetic Ryt", sen = 10_000, now = 1_000)
            store.write(1_500) { linkApp("com.test.ryt", "Ryt Bank", ryt.id); linkApp("com.test.setel", "Setel", ryt.id) }
            fun bank(at: Long) = store.handle("com.test.ryt", "Synthetic", "RM8.00 paid at SETEL using your Main Account.", at, at)!!
            fun setel(at: Long) = store.handle("com.test.setel", "Fuelling completed!", "You\u2019ve paid RM7.1 using your bank card and earned 6 Mesra Rewards points.", at, at)!!
            assertNull(store.handle("com.test.setel", "RM8 is temporarily on hold", "You'll only be charged for the actual fuel you pump.", at, at))
            val first = if (holdFirst) bank(at) else setel(at)
            val before = store.book()
            assertEquals(if (holdFirst) "Logged RM 8.00" to "Setel \u00B7 Synthetic Ryt" else "Needs review" to "Setel charged RM 7.10. Waiting for your bank's alert.", Notices.text(before, first))
            if (!holdFirst) assertEquals(listOf(TransactionType.EXPENSE, 710L, "Setel"), before.review.single().let { listOf(it.type, it.amountSen, it.merchant) })
            val last = if (holdFirst) setel(at + 300_000) else bank(at + 300_000)
            val book = store.book()
            assertEquals(last, book.confirmed.single())
            assertEquals(710L to 9_290L, last.amountSen to book.balances[ryt.id])
            assertEquals("Logged RM 7.10" to "Setel \u00B7 Synthetic Ryt", Notices.text(book, last))
            val alert = book.transactions.single { it.id != last.id }
            assertEquals(Status.DISCARDED to FuelHold.doneReason, alert.status to alert.reviewReason)
            if (!holdFirst) assertEquals("its notice goes", listOf(alert.id to null), Notices.changed(before, book, setOf(alert.id.hashCode())).map { it.first.id to it.second })
        }
    }

    /** The first phone's clock is two minutes ahead, so its rows look newer than this phone's corrections. */
    @Test fun aClockAheadDoesNotUndoACorrection() {
        val server = Server()
        val (ahead, other) = phone() to phone()
        val now = System.currentTimeMillis()
        val (a, b) = ahead.account("Synthetic A", now = 1_000) to ahead.account("Synthetic B", Provider.TNG, now = 2_000)
        ahead.link(); server.pass(ahead); other.link(); server.pass(other)
        fun leg(type: TransactionType, account: String, at: Long, by: String) = Transaction(newId(), type, 10_000, now, account, merchant = "UJIAN", source = Source.NOTIFICATION, method = PaymentMethod.BANK_TRANSFER, createdAt = at, updatedAt = at, loggedBy = by)
        ahead.write(now + 120_000) { put(Kinds.transactions, leg(TransactionType.EXPENSE, a.id, now + 120_000, "ahead")) }
        other.write(now) { put(Kinds.transactions, leg(TransactionType.INCOME, b.id, now, "other")) }
        server.pass(ahead)
        repeat(3) { server.pass(other); server.pass(ahead) }
        for (book in listOf(ahead.book(), other.book())) assertEquals(TransactionType.TRANSFER, book.confirmed.single().type)
        assertEquals(contents(ahead), contents(other))
    }

    /** Merging the same bank from two phones moves the payments too, whichever clock is ahead. */
    @Test fun aClockAheadDoesNotUndoAMerge() {
        val server = Server()
        val (ahead, other) = phone() to phone()
        val later = System.currentTimeMillis() + 120_000
        val mine = other.account("Synthetic bank", now = 1_000)
        val theirs = ahead.account("Synthetic bank", now = 2_000)
        val hobby = listOf(other, ahead).map { p -> p.write(if (p === ahead) later else 3_000) { saveCategory(null, "Synthetic hobby", "gift", 1) }; p.book().categories.first { it.name == "Synthetic hobby" }.id }
        ahead.write(later) { saveTransaction(expense(theirs.id, 100, hobby[1]).copy(createdAt = later, updatedAt = later)) }
        ahead.link(); server.pass(ahead); other.link()
        repeat(3) { server.pass(other); server.pass(ahead) }
        for (book in listOf(ahead.book(), other.book())) {
            val t = book.confirmed.single()
            assertEquals(mine.id to book.categories.single { it.name == "Synthetic hobby" }.id, t.accountId to t.categoryId)
        }
        assertEquals(contents(ahead), contents(other))
    }

    /** An iPhone row edited here goes back with its own exact times, unknown columns and schedule. */
    @Test fun editsKeepTheIPhonesExactTimes() {
        val server = Server()
        val exact = "2026-12-20T11:56:08.123456+00:00"
        server.put("accounts", JSONObject("""{"id":"a","name":"Synthetic","provider":"ryt","starting_balance_sen":100,"balance_baseline_at":"$exact","created_at":"$exact","edited_at":"$exact","deleted_at":null,"from_the_future":1}"""))
        val store = phone()
        store.link(); server.pass(store)
        store.write { updateAccount("a", "Renamed", Provider.RYT) }
        server.pass(store)
        val row = server.tables.getValue("accounts").getValue("a")
        assertEquals(listOf("Renamed", exact, exact), listOf("name", "balance_baseline_at", "created_at").map(row::getString))
        assertEquals(1, row.getInt("from_the_future"))
    }

    /** As in the iPhone's SubcategoryTests. */
    @Test fun twoPhonesAgreeOnSubcategories() {
        val server = Server()
        val (a, b) = phone() to phone()
        a.link(); b.link(); repeat(2) { server.pass(a); server.pass(b) }
        val account = a.account("Synthetic", Provider.CASH)
        val transport = a.book().categories.first { it.name == "Transport" }
        val fuel = transport.choices[0]
        val row = expense(account.id, 500).with(CategoryPick(transport, fuel))
        a.write { saveTransaction(row); saveCategory(transport.id, "Transport", transport.symbolName, transport.color) }
        server.pass(a); server.pass(b)
        fun label(p: Store) = p.book()[Kinds.transactions][row.id]!!.let { p.book().category(it.categoryId)!!.label(it.extra) }
        assertEquals(fuel.name, label(b))
        // The other phone renames it with an icon of its own, and removes another one.
        val there = b.book().category(transport.id)!!
        val lines = there.choices.dropLast(1).map { SubcategoryLine(it.id, if (it.id == fuel.id) "Petrol" else it.name, "drop.fill".takeIf { _ -> it.id == fuel.id }) }
        b.write { saveCategory(there.id, there.name, there.symbolName, there.color, there.extra.keep(there.subcategories(lines))) }
        repeat(2) { server.pass(b); server.pass(a) }
        assertEquals("Petrol", label(a))
        assertEquals(transport.choices.size - 1 to "drop.fill", a.book().category(transport.id)!!.choices.let { it.size to it[0].symbol })
        assertEquals("Petrol", a.book()[Kinds.transactions][row.id]!!.extra.detail)
        assertEquals(contents(a), contents(b))
    }

    @Test fun whatWasChosenIsRememberedAndPassedOn() {
        val store = phone()
        val account = store.account("Synthetic", Provider.CASH)
        val (food, home) = listOf("Food", "Home").map { name -> store.book().categories.first { it.name == name } }
        val (cafe, rent) = CategoryPick(food, food.choices[1]) to CategoryPick(home, home.choices[0])
        store.write { saveTransaction(expense(account.id, 900).with(cafe).copy(merchant = "MAWAR CAFE UJIAN")) }
        assertEquals(cafe, store.book().let { AlertPipeline.suggestCategory("MAWAR CAFE UJIAN", it.transactions, it.categories) })
        val today = Ledger.today()
        store.write {
            saveRecurring(RecurringItem(newId(), TransactionType.EXPENSE, 700, account.id, home.id, null, "Synthetic rent", today.dayOfMonth, today, true, 0, 0, RecurringExtra().with(rent)), true)
            generateDueRecurring()
        }
        val row = store.book().transactions.single { it.note == "Synthetic rent" }
        assertEquals(rent, row.pick)
        // Leaving the category leaves the subcategory behind; so does turning it into a transfer.
        val other = store.account("Synthetic two", Provider.CASH)
        store.write { saveTransaction(row.copy(type = TransactionType.TRANSFER, destinationId = other.id)) }
        assertEquals(CategoryPick(), store.book()[Kinds.transactions][row.id]!!.pick)

        // A file keeps them, and finds those another app calls categories.
        val file = WalletCsv.parse(store.book().exportCsv())
        val copy = phone()
        copy.write { importCsv(file) }
        val there = copy.book().categories.first { it.name == "Food" }
        assertEquals(cafe.detail, there.label(copy.book().transactions.single { it.categoryId == there.id }.extra))
        val foreign = file.first { it.category == "Food" }.let { it.copy(fields = it.fields + ("category" to cafe.detail!!) - "subcategory") }
        assertEquals(emptyList<String>(), copy.book().previewCsv(listOf(foreign)).newCategories)
        assertEquals(there.id, foreign.pick(copy.book().categories)?.categoryId)
    }

    @Test fun existingDataGetsTheNewCategoriesOnce() {
        val server = Server()
        val phones = listOf(phone(), phone())
        for (p in phones) p.write(5_000L) { for (c in book.categories) if (c.name in CategoryRules.laterStarters || c.name == "Shopping") drop(Kinds.categories, c.id) else put(Kinds.categories, c.copy(extra = CategoryExtra())) }
        phones[0].write(5_001L) { put(Kinds.categories, Category("e", "Shopping", 5_001L)) }
        for (p in phones) { p.write(6_000L) { addLaterStarters() }; p.link() }
        repeat(3) { phones.forEach(server::pass) }
        assertEquals(contents(phones[0]), contents(phones[1]))
        val all = phones[1].book().categories
        assertEquals(CategoryRules.defaultCategories.size, all.size)
        assertEquals(CategoryExtra(CategoryRules.starters["Transport"]), all.first { it.name == "Transport" }.extra)
        assertEquals(stableId("category|family"), all.first { it.name == "Family" }.id)
        // Once: deleted ones stay away, also on a phone that signs in later.
        phones[1].write(7_000L) { drop(Kinds.categories, all.first { it.name == "Home" }.id); addLaterStarters(); db.setMeta("starters.later", null); addLaterStarters() }
        assertEquals(all.size - 1, phones[1].book().categories.size)
    }

    /** Data from before 0.15.0. The iPhone's LifeTests have the same cases. */
    @Test fun oldCategoriesBecomeLifeAndEntertainment() {
        val server = Server()
        val phones = listOf(phone(), phone())
        val (a, b) = phones
        val account = a.account("Synthetic", now = 1_000L)
        fun Store.named(name: String) = book().categories.first { it.name == name }.id
        a.write(5_000L) {
            drop(Kinds.categories, book.categories.first { it.name == CategoryRules.life }.id)
            for ((name, details) in listOf("Education, development" to listOf("Fees", "Books", "Own one"), "Personal Care" to listOf("Haircut", "Skincare"), "Health" to listOf("Clinic", "Fitness"), "Entertainment" to listOf("Movies")))
                saveCategory(null, name, "tag", Category.defaultColor, CategoryExtra(details))
        }
        b.write(5_000L) { for (c in book.categories) drop(Kinds.categories, c.id) }
        val rows = listOf(Triple("Health", "Clinic", "Health care, doctor"), Triple("Personal Care", null, "Wellness, beauty"), Triple("Personal Care", "Haircut", "Wellness, beauty"),
            Triple("Education, development", null, "Education, development"), Triple("Education, development", "Books", "Books, audio"),
            Triple("Education, development", "Own one", "Own one"), Triple("Entertainment", null, null))
        a.write(6_000L) {
            for ((i, row) in rows.withIndex()) saveTransaction(expense(account.id, 100L + i, a.named(row.first)).let { it.copy(extra = it.extra.copy(detail = row.second)) })
            for ((name, sen) in listOf("Education, development" to 1_000L, "Personal Care" to 200L, "Health" to 30L, "Food" to 4L)) setBudget(a.named(name), sen)
            setBudget(a.named("Entertainment"), 7, BudgetExtra(cycle = RepeatCycle.WEEKLY))
        }
        phones.forEach { it.link() }
        repeat(3) { phones.forEach(server::pass) }
        assertEquals(contents(a), contents(b))
        // Both do it by themselves before they hear of each other. Another period's budget keeps its category.
        for (p in phones) p.write(9_000L) { db.setMeta("life.grouped", null); groupLife(); groupLife() }
        repeat(3) { phones.forEach(server::pass) }
        assertEquals(contents(a), contents(b))
        for (book in phones.map { it.book() }) {
            val life = book.categories.first { it.name == CategoryRules.life }
            assertEquals(stableId("category|life entertainment"), life.id)
            assertEquals(CategoryRules.lifeDetails + "Own one", life.choices.map { it.name })
            assertTrue(book.categories.none { it.name in listOf("Education, development", "Personal Care", "Health") } && book.categories.any { it.name == "Entertainment" })
            for ((i, row) in rows.withIndex()) book.transactions.first { it.amountSen == 100L + i }.let {
                assertEquals(row.third, book.category(it.categoryId)!!.subcategory(it.extra)?.name)
                assertEquals(if (row.first == "Entertainment") "Entertainment" else CategoryRules.life, book.category(it.categoryId)!!.name)
            }
            assertEquals(listOf(4L, 7L, 1_230L), book.budgets.map { it.limitSen }.sorted())
        }
        // What the user calls Health later is left alone, also on a phone that signs in later.
        a.write(10_000L) { saveCategory(null, "Travel", "tag", Category.defaultColor); db.setMeta("life.grouped", null); groupLife() }
        assertTrue(a.book().categories.any { it.name == "Travel" })
    }

    @Test fun phonesMergeDuplicatesTheSameWay() {
        val server = Server()
        val phones = listOf(phone(), phone())
        val accounts = phones.mapIndexed { i, p -> p.account("Synthetic bank", sen = 1_000L * (i + 1), now = 1_000L * (i + 1)) }
        phones.forEachIndexed { i, p ->
            val food = p.book().categories.first { it.name == "Food" }.id
            p.write(5_000L + i) { saveTransaction(expense(accounts[i].id, 100L + i, food)); setBudget(food, 7_000L + i); saveGoal(null, "Synthetic goal", 100, 0); linkApp("com.test", "Test", accounts[i].id) }
            p.link()
        }
        repeat(3) { phones.forEach(server::pass) }
        assertEquals(contents(phones[0]), contents(phones[1]))
        val book = phones[1].book()
        assertEquals(accounts[0].id, book.accounts.single().id)
        assertEquals("the linked bank app follows", accounts[0].id, book.apps.single().accountId)
        assertEquals(CategoryRules.defaultCategories.size, book.categories.size); assertEquals(7_001L, book.budgets.single().limitSen); assertEquals(2, book.confirmed.size)
        assertEquals(setOf("Synthetic goal", "Synthetic goal 2"), book.goals.map { it.name }.toSet())
    }

    @Test fun anAccountStillUsedElsewhereComesBack() {
        val server = Server()
        val (one, two) = phone() to phone()
        val a = one.account("Synthetic bank")
        one.link(); server.pass(one); two.link(); server.pass(two)
        one.write { deleteAccount(a.id) }
        two.write { saveTransaction(expense(a.id, 100)) }
        repeat(2) { server.pass(one); server.pass(two) }
        assertEquals(a.id, one.book().accounts.single().id)
        assertEquals(contents(one), contents(two))
    }

    @Test fun onlyAnUntouchedPhoneIsNew() {
        fun isNew(change: (Store) -> Unit) = SyncStore(phone().also(change)).isNew
        assertTrue(isNew {})
        assertFalse(isNew { it.account("Synthetic bank") })
        assertFalse(isNew { it.write { saveGoal(null, "Synthetic goal", 100, 0) } })
        assertFalse("signed in, nothing recorded yet", isNew { it.link() })
    }
}
