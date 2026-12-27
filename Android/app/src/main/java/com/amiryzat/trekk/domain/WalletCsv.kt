package com.amiryzat.trekk.domain

import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.time.format.ResolverStyle
import java.util.Locale

/** Something the user has to fix. The message is shown as it is. */
open class Problem(message: String) : Exception(message)

data class CsvRow(val fields: Map<String, String>, val type: TransactionType, val amountSen: Long, val at: Long, val method: PaymentMethod?) {
    val account get() = fields["account"].orEmpty().trim()
    val category get() = fields["category"].orEmpty().trim()
    val destination get() = fields["destination_account"].orEmpty().trim()
    val subcategory get() = fields["subcategory"].orEmpty().trim()

    /**
     * The category and subcategory of the row, or null when it names none that exist. Another app's category can be a subcategory
     * here, such as Fuel; when more than one has that name it isn't guessed.
     */
    fun pick(categories: List<Category>): CategoryPick? {
        if (type == TransactionType.TRANSFER || category.isEmpty()) return null
        val key = CategoryRules.categoryKey(category)
        categories.filter { CategoryRules.categoryKey(it.name) == key }.minWithOrNull(CategoryRules.preferred)?.let { main ->
            return CategoryPick(main, main.subcategory(CategoryPick(main.id, detail = subcategory.ifEmpty { null })))
        }
        if (subcategory.isNotEmpty()) return null
        val name = CategoryRules.normalized(category)
        return categories.filter { CategoryRules.isIncome(it) == (type == TransactionType.INCOME) }
            .flatMap { main -> main.choices.filter { CategoryRules.normalized(it.name) == name }.map { CategoryPick(main, it) } }.singleOrNull()
    }
    val key get() = WalletCsv.key(account, at, amountSen, type, fields["note"], fields["payee"])
}

/** Port of WalletCSV.swift; change both. Keys must match the iPhone's, or a file imported on both phones counts twice. */
object WalletCsv {
    val columns = listOf("account", "category", "currency", "amount", "ref_currency_amount", "type", "payment_type", "payment_type_local", "note",
        "date", "transfer", "payee", "labels", "envelope_id", "custom_category", "trekk_type", "destination_account", "subcategory")
    private val dates = DateTimeFormatter.ofPattern("uuuu-MM-dd HH:mm:ss", Locale.ROOT).withResolverStyle(ResolverStyle.STRICT)
    private val outgoing = setOf(TransactionType.EXPENSE, TransactionType.BALANCE_DECREASE, TransactionType.TRANSFER)
    private val codes = mapOf(PaymentMethod.CARD to "CREDIT_CARD", PaymentMethod.DEBIT_CARD to "DEBIT_CARD", PaymentMethod.QR to "QR",
        PaymentMethod.BANK_TRANSFER to "TRANSFER", PaymentMethod.MOBILE_PAYMENT to "MOBILE_PAYMENT", PaymentMethod.WEB_PAYMENT to "WEB_PAYMENT",
        PaymentMethod.VOUCHER to "VOUCHER")

    private fun dateText(ms: Long): String = Instant.ofEpochMilli(ms).atZone(Ledger.zone).format(dates)

    fun key(account: String, at: Long, amountSen: Long, type: TransactionType, note: String?, payee: String?): String {
        val values = listOf(NameRules.fold(account), dateText(at), "$amountSen", type.wire, note.orEmpty().trim(), payee.orEmpty().trim())
        return MessageDigest.getInstance("SHA-256").digest(values.joinToString(",", "[", "]", transform = ::json).toByteArray())
            .joinToString("") { "%02x".format(it) }
    }

    /** The way Swift's JSONEncoder writes a string, slashes included. */
    private fun json(text: String) = buildString {
        append('"')
        for (c in text) when (c) {
            '"' -> append("\\\""); '\\' -> append("\\\\"); '/' -> append("\\/"); '\n' -> append("\\n"); '\r' -> append("\\r"); '\t' -> append("\\t")
            '\b' -> append("\\b"); '\u000C' -> append("\\f")
            else -> if (c < ' ') append("\\u%04x".format(c.code)) else append(c)
        }
        append('"')
    }

    fun parse(text: String): List<CsvRow> {
        val table = cells(text)
        val names = (table.firstOrNull() ?: throw Problem("CSV row 1: The file is empty.")).map { it.trim().lowercase() }
        if (names.toSet().size != names.size || !names.containsAll(listOf("account", "currency", "amount", "type", "date")))
            throw Problem("CSV row 1: Expected unique Wallet CSV column names and a semicolon delimiter.")
        return table.drop(1).mapIndexed { index, values ->
            fun check(ok: Boolean, reason: String) { if (!ok) throw Problem("CSV row ${index + 2}: $reason") }
            check(values.size == names.size, "Column count does not match the header.")
            val fields = names.zip(values).toMap()
            fun value(name: String) = fields[name].orEmpty().trim()
            check(value("currency").equals("MYR", ignoreCase = true), "Only MYR can be imported; no currency conversion is performed.")
            check(NameRules.problem(value("account")) == null, "Account name is missing or too long.")
            check(value("category").isEmpty() || NameRules.problem(value("category")) == null, "Category name is too long.")
            val at = try { LocalDateTime.parse(value("date"), dates).atZone(Ledger.zone).toInstant().toEpochMilli() } catch (_: DateTimeParseException) { null }
            check(at != null, "Expected a valid YYYY-MM-DD HH:mm:ss date in Kuala Lumpur time.")
            val signed = value("amount")
            val sen = Money.parse(if (signed.startsWith("-") || signed.startsWith("+")) signed.drop(1) else signed)
            check(sen != null, "Invalid amount; use a nonzero amount with at most two decimals.")
            val plain = when (value("type").lowercase()) {
                "expenses" -> TransactionType.EXPENSE
                "income" -> TransactionType.INCOME
                "transfer" -> TransactionType.TRANSFER
                else -> null
            }
            check(plain != null, "Unsupported transaction type.")
            var type = plain!!
            if (value("trekk_type").isNotEmpty()) {
                val own = fromWire<TransactionType>(value("trekk_type"))
                check(own != null, "Unsupported Trekk type.")
                check(plain == walletType(own!!), "Wallet and Trekk transaction types disagree.")
                type = own
            }
            check(signed.startsWith("-") == type in outgoing, "Amount sign and transaction type disagree.")
            val flag = value("transfer").lowercase()
            check(flag in setOf("", "false", "true", "0", "1"), "Invalid transfer flag.")
            check(flag !in setOf("true", "1") || type == TransactionType.TRANSFER, "Wallet transfer legs require a destination account; resolve them before importing.")
            if (type == TransactionType.TRANSFER)
                check(NameRules.problem(value("destination_account"), listOf(value("account"))) == null, "A transfer needs a different destination account.")
            check(value("custom_category").lowercase() in setOf("", "true", "false", "0", "1"), "Invalid custom category flag.")
            val method = when (value("payment_type").ifEmpty { value("payment_type_local") }.uppercase()) {
                "DEBIT_CARD", "DEBIT CARD" -> PaymentMethod.DEBIT_CARD
                "CREDIT_CARD" -> PaymentMethod.CARD
                "MOBILE_PAYMENT", "MOBILE PAYMENT" -> PaymentMethod.MOBILE_PAYMENT
                "TRANSFER", "BANK TRANSFER" -> PaymentMethod.BANK_TRANSFER
                "WEB_PAYMENT", "WEB PAYMENT" -> PaymentMethod.WEB_PAYMENT
                "VOUCHER" -> PaymentMethod.VOUCHER
                "QR" -> PaymentMethod.QR
                else -> null // The original fields stay in the metadata, unknown methods included.
            }
            CsvRow(fields, type, sen!!, at!!, method)
        }
    }

    private fun walletType(t: TransactionType) = when (t) {
        TransactionType.TRANSFER -> t
        TransactionType.EXPENSE, TransactionType.BALANCE_DECREASE -> TransactionType.EXPENSE
        else -> TransactionType.INCOME
    }

    /** [metadata] reads the fields kept from an import. */
    fun export(transactions: Collection<Transaction>, accounts: Collection<Account>, categories: Collection<Category>, metadata: (String) -> Map<String, String>): String {
        val names = accounts.associate { it.id to it.name }
        val labels = categories.associateBy { it.id }
        val lines = transactions.filter { it.status == Status.CONFIRMED }.sortedBy { it.occurredAt }.map { t ->
            val type = t.type
            val sen = t.amountSen
            val account = names[t.accountId]
            if (type == null || sen == null || account == null) throw Problem("A confirmed transaction is incomplete; export was cancelled.")
            val fields = t.csvMetadata?.let(metadata).orEmpty().toMutableMap()
            val main = labels[t.categoryId]
            val category = main?.name.orEmpty()
            if (fields["category"] != category) fields["custom_category"] = "true"
            fields += mapOf("account" to account, "category" to category, "currency" to "MYR", "amount" to Money.plain(if (type in outgoing) -sen else sen),
                "ref_currency_amount" to Money.plain(if (type in outgoing) -sen else sen),
                "type" to when (walletType(type)) { TransactionType.TRANSFER -> "Transfer"; TransactionType.EXPENSE -> "Expenses"; else -> "Income" },
                "trekk_type" to type.wire, "date" to dateText(t.occurredAt), "note" to t.note.orEmpty(), "payee" to t.merchant.orEmpty(),
                "transfer" to "${type == TransactionType.TRANSFER}", "destination_account" to names[t.destinationId].orEmpty(), "subcategory" to main?.subcategory(t.extra)?.name.orEmpty())
            if (t.method != null) {
                if (fields["payment_type"] != codes[t.method] || fields["payment_type_local"].isNullOrEmpty()) fields["payment_type_local"] = t.method.label
                fields["payment_type"] = codes.getValue(t.method)
            }
            columns.joinToString(";") { escape(fields[it].orEmpty()) }
        }
        return "\uFEFF" + (listOf(columns.joinToString(";", transform = ::escape)) + lines).joinToString("\r\n") + "\r\n"
    }

    private fun escape(value: String) = "\"" + value.replace("\"", "\"\"") + "\""

    /** Strict quoted fields; line breaks inside quotes belong to the field. */
    private fun cells(input: String): List<List<String>> {
        val text = input.removePrefix("\uFEFF")
        val rows = mutableListOf<List<String>>()
        var row = mutableListOf<String>()
        val field = StringBuilder()
        var quoted = false
        var closed = false
        var i = 0
        fun endField() { row += field.toString(); field.clear(); closed = false }
        fun endRow() { endField(); if (row != listOf("")) rows += row; row = mutableListOf() }
        while (i < text.length) {
            val c = text[i]
            when {
                quoted -> if (c != '"') field.append(c) else if (text.getOrNull(i + 1) == '"') { field.append('"'); i++ } else { quoted = false; closed = true }
                c == ';' -> endField()
                c == '\n' || c == '\r' -> { endRow(); if (c == '\r' && text.getOrNull(i + 1) == '\n') i++ }
                c == '"' && field.isEmpty() && !closed -> quoted = true
                closed || c == '"' -> throw Problem("CSV row ${rows.size + 1}: Malformed quoted field.")
                else -> field.append(c)
            }
            i++
        }
        if (quoted) throw Problem("CSV row ${rows.size + 1}: Unclosed quoted field.")
        if (field.isNotEmpty() || row.isNotEmpty() || closed) endRow()
        return rows
    }
}

/** Names are trimmed, not empty, at most 60 characters and unique ignoring case and accents. */
object NameRules {
    private val marks = Regex("\\p{Mn}+")
    fun fold(name: String) = marks.replace(java.text.Normalizer.normalize(name.trim(), java.text.Normalizer.Form.NFD), "").lowercase(Locale.ROOT)
        .let { java.text.Normalizer.normalize(it, java.text.Normalizer.Form.NFC) }
    fun problem(name: String, existing: Collection<String> = emptyList()): String? = when {
        name.isBlank() -> "Enter a name."
        name.trim().length > 60 -> "Names can be at most 60 characters."
        existing.any { fold(it) == fold(name) } -> "That name is already used."
        else -> null
    }
}
