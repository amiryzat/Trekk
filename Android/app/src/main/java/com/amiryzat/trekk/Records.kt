package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime

/**
 * How one kind of record is written, on this phone and in the cloud: the same JSON row for both, as listed in
 * SyncModels.swift. The stored row keeps the cloud's own text and any column this version doesn't know.
 */
class Kind<T : Record>(val table: String, private val write: JSONObject.(T) -> Unit, private val read: JSONObject.() -> T) {
    fun encode(record: T): JSONObject = JSONObject().put("id", record.id).also { it.write(record) }
    fun decode(row: JSONObject): T = row.read()

    /**
     * [base] with the fields of [mine] that say something else. Equal ones keep their text: times here are whole
     * milliseconds and the cloud's aren't, and a rounded balance date would count a change twice on the iPhone.
     */
    fun patch(base: JSONObject, mine: JSONObject): JSONObject {
        val was = encode(decode(base))
        val out = JSONObject()
        for (key in base.keys()) out.put(key, base.get(key))
        for (key in mine.keys()) if (mine.get(key).toString() != was.opt(key)?.toString()) out.put(key, mine.get(key))
        return out
    }

    /** Every column this kind has and no others, because rows sent together must have the same ones. */
    fun full(row: JSONObject): JSONObject = encode(decode(row)).also { all -> for (key in all.keys().asSequence().toList()) if (row.has(key)) all.put(key, row.get(key)) }

    override fun toString() = table
}

fun time(ms: Long): String = Instant.ofEpochMilli(ms).toString()
fun millis(text: String): Long = OffsetDateTime.parse(text).toInstant().toEpochMilli()
fun JSONObject.text(key: String): String? = if (isNull(key)) null else get(key).toString()
private fun JSONObject.sen(key: String): Long = optLong(key)
private fun JSONObject.long(key: String): Long? = if (isNull(key)) null else getLong(key)
private fun JSONObject.int(key: String): Int? = if (isNull(key)) null else getInt(key)
private fun JSONObject.bool(key: String): Boolean? = if (isNull(key)) null else getBoolean(key)
private fun JSONObject.ms(key: String): Long? = text(key)?.let(::millis)
private fun JSONObject.day(key: String): LocalDate? = ms(key)?.let(Ledger::day)
private fun JSONObject.set(key: String, value: Any?) { put(key, value ?: JSONObject.NULL) }
private fun JSONArray?.list(): List<Any> = this?.let { a -> (0 until a.length()).map(a::get) }.orEmpty()
private val LocalDate.wire get() = time(startMs)
private inline fun <reified T : Enum<T>> JSONObject.case(key: String, other: T): T = fromWire<T>(text(key)) ?: other

/** Dates inside a plan's schedule are Swift's own: seconds since 2001. */
private const val appleEpoch = 978_307_200L
private fun apple(ms: Long): Any = if (ms % 1000 == 0L) ms / 1000 - appleEpoch else ms / 1000.0 - appleEpoch
private fun JSONObject.appleMs(key: String) = Math.round((getDouble(key) + appleEpoch) * 1000)

object Kinds {
    val accounts = Kind<Account>("accounts", {
        set("name", it.name); set("provider", it.provider.wire); set("starting_balance_sen", it.startingSen)
        set("balance_baseline_at", it.baselineAt?.let(::time)); set("created_at", time(it.createdAt)); set("edited_at", time(it.updatedAt))
    }, {
        val created = ms("created_at") ?: 0
        Account(getString("id"), text("name").orEmpty(), case("provider", Provider.OTHER), sen("starting_balance_sen"), created, ms("balance_baseline_at"), ms("edited_at") ?: created)
    })

    val categories = Kind<Category>("categories", {
        set("name", it.name); set("symbol_name", it.symbolName); set("color_hex", it.colorHex)
        set("created_at", time(it.createdAt)); set("edited_at", time(it.updatedAt))
    }, {
        val created = ms("created_at") ?: 0
        Category(getString("id"), text("name").orEmpty(), created, text("symbol_name") ?: "tag", int("color_hex") ?: Category.defaultColor, ms("edited_at") ?: created)
    })

    val payLaterAccounts = Kind<PayLaterAccount>("pay_later_accounts", {
        set("provider", it.provider.wire); set("credit_limit_sen", it.creditLimitSen); set("available_limit_sen", it.availableLimitSen)
        set("limits_updated_at", it.limitsUpdatedAt?.let(::time)); set("billing_day", it.billingDay); set("due_day", it.dueDay)
        set("reminders_on", it.remindersOn); set("reminder_days_before", it.reminderDaysBefore)
        set("is_running_balance", it.isRunningBalance); set("logo", it.logo)
    }, {
        PayLaterAccount(getString("id"), case("provider", PayLaterProvider.CUSTOM), long("credit_limit_sen"), long("available_limit_sen"), ms("limits_updated_at"),
            int("billing_day") ?: 1, int("due_day") ?: 10, bool("reminders_on") ?: true, int("reminder_days_before") ?: 3, bool("is_running_balance") ?: false, text("logo"))
    })

    val purchases = Kind<Purchase>("pay_later_purchases", {
        set("account_id", it.accountId); set("item", it.item); set("merchant", it.merchant); set("purchase_date", time(it.purchasedAt))
        set("original_price_sen", it.originalPriceSen); set("discount_sen", it.discountSen); set("down_payment_sen", it.downPaymentSen)
        set("down_payment_account_id", it.downPaymentAccountId); set("tenure", it.tenure); set("fees_sen", it.feesSen); set("tax_sen", it.taxSen)
        set("method", it.method.wire); set("rule_id", it.ruleId); set("monthly_rate_basis_points", it.monthlyRateBasisPoints); set("tax_basis_points", it.taxBasisPoints)
        set("schedule", JSONArray(it.schedule.map { line -> JSONObject().put("number", line.number).put("dueDate", apple(line.due.startMs)).put("amountSen", line.amountSen) }))
        set("adjustments", JSONArray(it.adjustments.map { a ->
            JSONObject().put("id", a.id.uppercase()).put("kind", a.kind.wire).put("date", apple(a.at)).put("principalDeltaSen", a.principalDeltaSen)
                .put("feeDeltaSen", a.feeDeltaSen).putOpt("note", a.note).putOpt("transactionID", a.transactionId?.uppercase())
        }))
        set("category_id", it.categoryId); set("expense_transaction_id", it.expenseTransactionId); set("down_payment_transaction_id", it.downPaymentTransactionId)
        set("is_charge", it.isCharge); set("charge_mode", it.chargeMode.wire); set("paid_from_account_id", it.paidFromAccountId); set("paid_before_count", it.paidBeforeCount)
        set("tracks_in_bills", it.tracksInBills); set("payment_mode", it.paymentMode.wire); set("reminder_paid_numbers", JSONArray(it.reminderPaidNumbers))
        set("auto_processed_through", it.autoProcessedThrough?.wire); set("logo", it.logo); set("created_at", time(it.createdAt)); set("edited_at", time(it.updatedAt))
    }, {
        val created = ms("created_at") ?: 0
        val schedule = optJSONArray("schedule").list().map { it as JSONObject; Instalment(it.getInt("number"), Ledger.day(it.appleMs("dueDate")), it.getLong("amountSen")) }
        val adjustments = optJSONArray("adjustments").list().map { it as JSONObject
            Adjustment(it.getString("id").lowercase(), it.case("kind", AdjustmentKind.FEE_CORRECTION), it.appleMs("date"), it.getLong("principalDeltaSen"),
                it.getLong("feeDeltaSen"), it.text("note"), it.text("transactionID")?.lowercase()) }
        Purchase(getString("id"), text("account_id").orEmpty(), text("item").orEmpty(), text("merchant"), ms("purchase_date") ?: created, sen("original_price_sen"),
            sen("discount_sen"), sen("down_payment_sen"), text("down_payment_account_id"), int("tenure") ?: 1, sen("fees_sen"), sen("tax_sen"),
            case("method", AmountMethod.CONFIRMED_TOTAL), text("rule_id"), int("monthly_rate_basis_points"), int("tax_basis_points"), schedule, adjustments,
            text("category_id"), text("expense_transaction_id"), text("down_payment_transaction_id"), bool("is_charge") ?: false, case("charge_mode", ChargeMode.PER_MONTH),
            text("paid_from_account_id"), int("paid_before_count") ?: 0, bool("tracks_in_bills") ?: false, case("payment_mode", BillPayment.ON_CHECK),
            optJSONArray("reminder_paid_numbers").list().map { (it as Number).toInt() }, day("auto_processed_through"), text("logo"), created, ms("edited_at") ?: created)
    })

    val subscriptions = Kind<Subscription>("subscriptions", {
        set("name", it.name); set("amount_sen", it.amountSen); set("logo", it.logo); set("cycle", it.cycle.wire); set("next_billing_date", it.scheduled.wire)
        set("billing_day", it.billingDay); set("shows_in_bills", it.showsInBills); set("payment", it.payment.wire); set("account_id", it.accountId)
        set("payment_method", it.method?.wire); set("category_id", it.categoryId); set("latest_payment_id", it.latestPaymentId)
        set("reminder_dates", it.reminderDates.takeIf { d -> d.isNotEmpty() }?.let { d -> JSONArray(d.map { day -> day.wire }) })
        set("reopened_dates", it.reopenedDates.takeIf { d -> d.isNotEmpty() }?.let { d -> JSONArray(d.map { day -> day.wire }) })
    }, {
        val next = day("next_billing_date") ?: LocalDate.of(9999, 1, 1)
        fun days(key: String) = optJSONArray(key).list().map { Ledger.day(millis(it as String)) }
        Subscription(getString("id"), text("name").orEmpty(), sen("amount_sen"), text("logo"), case("cycle", BillingCycle.MONTHLY), next, int("billing_day") ?: next.dayOfMonth,
            bool("shows_in_bills") ?: false, case("payment", BillPayment.REMINDER), text("account_id"), fromWire<PaymentMethod>(text("payment_method")), text("category_id"),
            text("latest_payment_id"), days("reminder_dates"), days("reopened_dates"))
    })

    val recurring = Kind<RecurringItem>("recurring_items", {
        set("type", it.type.wire); set("amount_sen", it.amountSen); set("account_id", it.accountId); set("category_id", it.categoryId); set("merchant", it.merchant)
        set("note", it.note); set("day_of_month", it.dayOfMonth); set("next_due_date", it.nextDue.wire); set("is_active", it.isActive)
        set("created_at", time(it.createdAt)); set("edited_at", time(it.updatedAt))
    }, {
        val created = ms("created_at") ?: 0
        RecurringItem(getString("id"), case("type", TransactionType.EXPENSE), sen("amount_sen"), text("account_id").orEmpty(), text("category_id"), text("merchant"), text("note"),
            int("day_of_month") ?: 1, day("next_due_date") ?: LocalDate.of(9999, 1, 1), bool("is_active") ?: false, created, ms("edited_at") ?: created)
    })

    val budgets = Kind<Budget>("budgets", {
        set("category_id", it.categoryId); set("limit_sen", it.limitSen); set("created_at", time(it.createdAt)); set("edited_at", time(it.updatedAt))
    }, { val created = ms("created_at") ?: 0; Budget(getString("id"), text("category_id"), sen("limit_sen"), created, ms("edited_at") ?: created) })

    val goals = Kind<SavingsGoal>("savings_goals", {
        set("name", it.name); set("target_sen", it.targetSen); set("saved_sen", it.savedSen); set("created_at", time(it.createdAt)); set("edited_at", time(it.updatedAt))
    }, { val created = ms("created_at") ?: 0; SavingsGoal(getString("id"), text("name").orEmpty(), sen("target_sen"), sen("saved_sen"), created, ms("edited_at") ?: created) })

    val transactions = Kind<Transaction>("transactions", {
        set("type", it.type?.wire); set("amount_sen", it.amountSen); set("occurred_at", time(it.occurredAt)); set("account_id", it.accountId.ifEmpty { null })
        set("destination_account_id", it.destinationId); set("category_id", it.categoryId); set("merchant", it.merchant); set("note", it.note)
        set("source", it.source.wire); set("status", it.status.wire); set("payment_method", it.method?.wire); set("raw_notification_text", it.rawText)
        set("review_reason", it.reviewReason); set("provider_reference", it.providerReference); set("linked_transaction_id", it.linkedId)
        set("csv_metadata", it.csvMetadata); set("csv_import_key", it.csvImportKey); set("category_is_automatic", it.autoCategory)
        set("subscription_id", it.subscription?.subscriptionId); set("subscription_billing_date", it.subscription?.date?.wire)
        set("previous_subscription_payment_id", it.subscription?.previousPaymentId); set("automatic_subscription_payment", it.subscription?.automatic)
        set("pay_later_purchase_id", it.payLaterPurchaseId); set("pay_later_instalment", it.payLaterInstalment)
        set("logged_by", it.loggedBy); set("created_at", time(it.createdAt)); set("edited_at", time(it.updatedAt))
    }, {
        val created = ms("created_at") ?: 0
        val billed = day("subscription_billing_date")
        Transaction(getString("id"), fromWire<TransactionType>(text("type")), long("amount_sen"), ms("occurred_at") ?: created, text("account_id").orEmpty(),
            text("destination_account_id"), text("category_id"), text("merchant"), text("note"), case("source", Source.MANUAL), case("status", Status.NEEDS_REVIEW),
            fromWire<PaymentMethod>(text("payment_method")), text("raw_notification_text"), text("review_reason"), bool("category_is_automatic"), created, ms("edited_at") ?: created,
            text("linked_transaction_id"), text("logged_by"), text("provider_reference"), text("csv_metadata"), text("csv_import_key"),
            text("subscription_id")?.let { id -> billed?.let { SubscriptionLink(id, it, text("previous_subscription_payment_id"), bool("automatic_subscription_payment") ?: false) } },
            text("pay_later_purchase_id"), int("pay_later_instalment"))
    })

    val settings = Kind<MoneySetting>("money_settings", { set("setting", it.name); set("value_sen", it.sen); set("edited_at", time(it.updatedAt)) },
        { MoneySetting(getString("id"), text("setting").orEmpty(), sen("value_sen"), ms("edited_at") ?: 0) })

    val profiles = Kind<Profile>("profiles", { set("username", it.username); set("picture", it.picture); set("created_at", time(it.createdAt)); set("edited_at", time(it.updatedAt)) },
        { val created = ms("created_at") ?: 0; Profile(text("username"), text("picture"), created, ms("edited_at") ?: created, getString("id")) })

    /** Upload order: what a row refers to goes up before the row. */
    val all: List<Kind<out Record>> = listOf(accounts, categories, payLaterAccounts, purchases, subscriptions, recurring, budgets, goals, transactions, settings, profiles)
}

/** Everything the app shows, in memory. Never changes: a write makes a new one. */
class Book(val tables: Map<Kind<*>, Map<String, Record>> = emptyMap(), val apps: List<LinkedApp> = emptyList()) {
    @Suppress("UNCHECKED_CAST")
    operator fun <T : Record> get(kind: Kind<T>): Map<String, T> = tables[kind].orEmpty() as Map<String, T>

    val accounts by lazy { this[Kinds.accounts].values.sortedBy { it.name.lowercase() } }
    val categories by lazy { this[Kinds.categories].values.sortedBy { it.name.lowercase() } }
    val payLaterAccounts by lazy { this[Kinds.payLaterAccounts].values.toList() }
    val purchases by lazy { this[Kinds.purchases].values.sortedWith(compareBy({ it.purchasedAt }, { it.id })) }
    val subscriptions by lazy { this[Kinds.subscriptions].values.sortedWith(compareBy({ it.nextDate }, { it.name.lowercase() }, { it.id })) }
    val recurring by lazy { this[Kinds.recurring].values.sortedWith(compareBy({ it.nextDue }, { it.id })) }
    val budgets by lazy { this[Kinds.budgets].values.sortedBy { it.createdAt } }
    val goals by lazy { this[Kinds.goals].values.sortedBy { it.name.lowercase() } }
    /** Newest first. */
    val transactions by lazy { this[Kinds.transactions].values.sortedWith(compareByDescending<Transaction> { it.occurredAt }.thenByDescending { it.createdAt }.thenBy { it.id }) }
    val confirmed by lazy { transactions.filter { it.status == Status.CONFIRMED } }
    val review by lazy { transactions.filter { it.status == Status.NEEDS_REVIEW } }
    val ledger by lazy { PayLaterLedger(purchases, PayLaterLedger.payments(transactions, purchases, payLaterAccounts.map { it.id }.toSet())) }
    val balances by lazy { accounts.associate { a ->
        // PayLater accounts show what is owed, including instalments paid before tracking started.
        a.id to if (a.id in this[Kinds.payLaterAccounts]) (ledger.creditSen[a.id] ?: 0) - ledger.outstandingSen(a.id) else Ledger.balanceSen(a, confirmed)
    } }

    fun account(id: String?) = this[Kinds.accounts][id]
    fun category(id: String?) = this[Kinds.categories][id]
    val profile get() = this[Kinds.profiles][Profile.id]
    fun setting(name: String): Long = this[Kinds.settings][MoneySetting.id(name)]?.sen ?: 0
    /** Accounts money can be paid from. PayLater accounts only change through plans. */
    val payable get() = accounts.filter { it.provider != Provider.PAYLATER }
}
