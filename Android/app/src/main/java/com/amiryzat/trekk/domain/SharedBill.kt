package com.amiryzat.trekk.domain

import java.util.UUID
import kotlin.math.abs

// Port of SharedBill.swift. Ties in both allocation and settlement use participant order.
enum class BillMethod(val label: String) { EQUAL("Equally"), UNEVEN("Amount"), ITEMS("By item"), PERCENTAGE("Percentage") }

enum class BillChargeType(val label: String) {
    DISCOUNT("Discount"), SERVICE("Service charge"), SST("SST"), TAX("Tax"), DELIVERY("Delivery"),
    PACKAGING("Packaging"), TIP("Tip"), ROUNDING("Rounding"), OTHER("Other");

    val allowsEitherDirection get() = this == ROUNDING || this == OTHER
}

data class BillPerson(val id: String = UUID.randomUUID().toString(), val name: String = "", val isMe: Boolean = false,
    val amountSen: Long = 0, val basisPoints: Int = 0, val paidSen: Long = 0, val favourite: Boolean = false,
    /** Who it is in Paybacks ([Payee]). Null on those from before 0.34.0: then the name says it. */ val personId: String? = null)

data class BillLine(val id: String = UUID.randomUUID().toString(), val name: String = "", val quantity: Int = 1, val unitSen: Long = 0,
    val discountSen: Long = 0, val weights: Map<String, Int> = emptyMap(), val byQuantity: Boolean = false) {
    val amountSen get() = if (quantity > 0 && unitSen in 0..Money.maxSen / quantity && discountSen in 0..quantity * unitSen)
        quantity * unitSen - discountSen else 0L
}

/** Signed. A nonzero rate (hundredths of a percent) replaces amountSen. */
data class BillCharge(val id: String = UUID.randomUUID().toString(), val name: String = "", val amountSen: Long = 0,
    val basisPoints: Int = 0, val included: Boolean = false, val equal: Boolean = false, val people: List<String> = emptyList(),
    val lines: List<String> = emptyList(), val manual: Map<String, Long> = emptyMap())

/** Each repayment syncs separately, so offline additions on two phones survive a merge. */
data class BillSettlement(override val id: String = UUID.randomUUID().toString(), val billId: String, val from: String,
    val to: String, val amountSen: Long, val at: Long = System.currentTimeMillis(), val transactionId: String? = null,
    val linked: Boolean = false) : Record

data class BillDue(val from: String, val to: String, val amountSen: Long)
data class BillResult(val shares: Map<String, Long>, val net: Map<String, Long>, val dues: List<BillDue>,
    val breakdown: Map<String, List<ReceiptLine>>)

data class SharedBill(override val id: String = UUID.randomUUID().toString(), val title: String = "", val merchant: String = "",
    val at: Long = System.currentTimeMillis(), val totalSen: Long = 0, val method: BillMethod = BillMethod.EQUAL,
    val people: List<BillPerson> = emptyList(), val lines: List<BillLine> = emptyList(), val charges: List<BillCharge> = emptyList(),
    val payments: List<BillSettlement> = emptyList(), val accountId: String? = null, val categoryId: String? = null,
    val expenseId: String? = null, val linked: Boolean = false, val receipt: String = "",
    override val detail: String? = null, override val subcategoryId: String? = null) : Record, Subcategorised {

    val me get() = people.firstOrNull { it.isMe }
    fun name(id: String): String {
        val name = people.find { it.id == id }?.name?.trim() ?: return "Unknown"
        val matches = people.filter { it.name.trim() == name }
        return if (matches.size > 1) "$name (${matches.indexOfFirst { it.id == id } + 1})" else name
    }

    val receiptTotal get() = try { itemAmounts(partial = true).first } catch (_: Problem) { null }
    val linesSen get() = receiptTotal ?: 0L

    /** The last column holds unassigned value during editing. It is never payable by anybody. */
    private fun itemAmounts(partial: Boolean): Pair<Long, List<List<ReceiptLine>>> {
        val details = List(people.size) { mutableListOf<ReceiptLine>() }
        val keys = people.map { it.id }.toSet()
        val lineIds = lines.map { it.id }.toSet()
        if (lineIds.size != lines.size || charges.distinctBy { it.id }.size != charges.size)
            throw Problem("An item or charge appears twice.")
        val bases = mutableListOf<MutableList<Long>>()
        var total = 0L
        for (line in lines) {
            if (line.quantity <= 0 || line.unitSen !in 0..Money.maxSen / line.quantity || line.discountSen !in 0..line.quantity * line.unitSen ||
                line.weights.values.any { it.toLong() !in 0..Money.maxSen }) throw Problem("Check the quantity, price and discount for ${line.name}.")
            if (!partial && line.name.isBlank()) throw Problem("Give each item a name.")
            val weights = people.map { line.weights[it.id]?.toLong() ?: 0L }.toMutableList()
            val assigned = weights.sum()
            val missing = if (line.byQuantity) line.quantity - assigned else if (assigned == 0L) 1L else 0L
            if (!partial && method == BillMethod.ITEMS && (!keys.containsAll(line.weights.keys) || missing != 0L))
                throw Problem(when {
                    assigned == 0L -> "Assign ${line.name} to at least one person."
                    missing < 0 -> "Reduce the quantity assigned for ${line.name}."
                    else -> "Finish assigning ${line.name}."
                })
            weights.add(maxOf(0, missing))
            val gross = BillSplit.allocate(line.quantity * line.unitSen, weights)
            val discounts = BillSplit.allocate(line.discountSen, gross)
            bases.add(gross.indices.map { gross[it] - discounts[it] }.toMutableList())
            for (i in people.indices) if (weights[i] > 0) {
                val quantity = if (line.byQuantity) weights[i].toInt() else if (weights[i] == assigned) line.quantity else null
                details[i].add(ReceiptLine(line.name, gross[i], quantity))
                if (discounts[i] > 0) details[i].add(ReceiptLine("Discount · " + line.name, -discounts[i]))
            }
            total += line.amountSen
            if (total > Money.maxSen) throw Problem("Amount is too large.")
        }
        for (charge in charges) {
            if (charge.amountSen !in -Money.maxSen..Money.maxSen || charge.basisPoints.toLong() !in -Money.maxSen..Money.maxSen ||
                charge.manual.values.any { it !in 0..Money.maxSen }) throw Problem("Check the amount for ${charge.name}.")
            val selected = charge.people.toSet()
            val eligible = charge.lines.toSet()
            if (!partial && (!keys.containsAll(charge.manual.keys) || !keys.containsAll(selected) || !lineIds.containsAll(eligible)))
                throw Problem("Check who shares ${charge.name}.")
            if (charge.included) continue
            val rows = lines.indices.filter { eligible.isEmpty() || lines[it].id in eligible }
            val columns = (0..people.size).filter { selected.isEmpty() || (it < people.size && people[it].id in selected) }
            val weights = MutableList(people.size + 1) { 0L }
            for (i in columns) weights[i] = rows.sumOf { bases[it][i] }
            val rate = charge.basisPoints
            val amount = if (rate == 0) charge.amountSen else (if (rate < 0) -1 else 1) * ((abs(rate) * weights.sum() + 5_000) / 10_000)
            if (abs(amount) > Money.maxSen) throw Problem("Amount is too large.")
            total += amount
            if (total !in 0..Money.maxSen) throw Problem("Check the amount for ${charge.name}.")
            val parts: List<Long>
            if (charge.manual.isNotEmpty()) {
                parts = people.map { charge.manual[it.id] ?: 0L } + 0L
                if (!partial && (parts.sum() != abs(amount) || parts.indices.any { parts[it] > 0 && it !in columns }))
                    throw Problem("The amounts for ${charge.name} must add up to ${Money.format(abs(amount))}.")
            } else {
                if (charge.equal) {
                    for (i in columns) if (i < people.size) weights[i] = 1
                    weights[people.size] = 0
                }
                parts = BillSplit.allocate(abs(amount), weights)
                if (!partial && parts.sum() != abs(amount)) throw Problem("Choose who shares ${charge.name}.")
            }
            for (i in parts.indices) if (parts[i] > 0) {
                if (i < people.size) details[i].add(ReceiptLine(charge.name, if (amount < 0) -parts[i] else parts[i]))
                // Rates apply to the eligible goods remaining after earlier discounts, never to tax or tips.
                if (amount < 0) {
                    val available = rows.map { bases[it][i] }
                    if (!partial && parts[i] > available.sum()) throw Problem("The discount exceeds eligible items.")
                    val reductions = BillSplit.allocate(minOf(parts[i], available.sum()), available)
                    rows.forEachIndexed { j, row -> bases[row][i] -= reductions[j] }
                }
            }
        }
        return total to details
    }

    /** The editor may request an incomplete preview. Only a strict result is safe to post. */
    fun calculate(partial: Boolean = false): BillResult {
        val ids = people.map { it.id }
        if (ids.toSet().size != ids.size) throw Problem("A participant appears twice.")
        if (totalSen !in 0..Money.maxSen || people.any { it.paidSen !in 0..Money.maxSen ||
                method == BillMethod.UNEVEN && it.amountSen !in 0..Money.maxSen ||
                method == BillMethod.PERCENTAGE && it.basisPoints !in 0..10_000 }) throw Problem("Check the amounts and percentages.")
        val paid = people.sumOf { it.paidSen }
        if (!partial) {
            if (people.size < 2 || people.count { it.isMe } != 1) throw Problem("Include yourself and at least one other person.")
            if (people.any { it.name.isBlank() }) throw Problem("Enter a name for each person.")
            if (totalSen == 0L) throw Problem("Enter the total.")
            if (paid != totalSen) throw Problem("Contributions must add up to ${Money.format(totalSen)}.")
        }
        var breakdown = emptyMap<String, List<ReceiptLine>>()
        if (method == BillMethod.ITEMS) {
            if (!partial && lines.isEmpty()) throw Problem("Add at least one item.")
            val (total, details) = itemAmounts(partial)
            if (!partial && total != totalSen)
                throw Problem("Your receipt totals ${Money.format(total)}, but the bill is ${Money.format(totalSen)}. Check the item prices and adjustments.")
            breakdown = ids.zip(details).toMap()
        }
        val amounts = when (method) {
            BillMethod.EQUAL -> BillSplit.allocate(totalSen, people.map { 1L })
            BillMethod.UNEVEN -> people.map { it.amountSen }
            BillMethod.PERCENTAGE -> {
                val points = people.map { it.basisPoints.toLong() }
                val sum = points.sum()
                if (!partial && sum != 10_000L) throw Problem("Percentages must add up to 100%.")
                if (sum == 10_000L) BillSplit.allocate(totalSen, points) else points.map { (totalSen * it + 5_000) / 10_000 }
            }
            BillMethod.ITEMS -> ids.map { id -> breakdown.getValue(id).sumOf { it.amountSen } }
        }
        val sum = amounts.sum()
        if (!partial && (sum != totalSen || amounts.any { it < 0 }))
            throw Problem("Shares must be zero or more and add up to ${Money.format(totalSen)}.")
        val shares = ids.zip(amounts).toMap()
        val net = people.associate { it.id to it.paidSen - shares.getValue(it.id) }.toMutableMap()
        val seen = mutableSetOf<String>()
        val transactions = listOfNotNull(expenseId).toMutableSet()
        for (payment in payments) {
            if (!seen.add(payment.id) || payment.billId != id || payment.from == payment.to || payment.from !in net || payment.to !in net ||
                payment.amountSen !in 1..Money.maxSen || (payment.transactionId != null && !transactions.add(payment.transactionId)))
                throw Problem("Check recorded repayments before changing participants.")
            net[payment.from] = net.getValue(payment.from) + payment.amountSen
            net[payment.to] = net.getValue(payment.to) - payment.amountSen
        }
        val dues = mutableListOf<BillDue>()
        if (sum == totalSen && paid == totalSen && ids.isNotEmpty()) {
            val open = net.toMutableMap()
            while (true) {
                val from = ids.minBy { open.getValue(it) }
                val debt = -open.getValue(from)
                if (debt <= 0) break
                val to = ids.firstOrNull { open[it] == debt } ?: ids.maxBy { open.getValue(it) }
                val amount = minOf(debt, open.getValue(to))
                if (amount <= 0) throw Problem("Check the repayment amounts.")
                dues.add(BillDue(from, to, amount))
                open[from] = open.getValue(from) + amount
                open[to] = open.getValue(to) - amount
            }
        }
        return BillResult(shares, net, dues, breakdown)
    }

    /** [open]: what Paybacks says is still to pay. */
    fun shareText(summary: Boolean = false, person: String? = null, open: List<BillDue>? = null): String {
        val result = try { calculate() } catch (_: Problem) { return "" }
        if (person != null && person !in result.shares) return ""
        val heading = title.ifEmpty { merchant.ifEmpty { "Shared bill" } }
        val text = mutableListOf(heading)
        if (merchant.isNotEmpty() && merchant != heading) text.add(merchant)
        text.add("Total: " + Money.format(totalSen))
        val paid = people.filter { it.paidSen > 0 }
        text.add("Paid by: " + paid.joinToString { name(it.id) + if (paid.size > 1) " " + Money.format(it.paidSen) else "" })
        for (p in people) if (person == null || person == p.id) {
            text.add("\n${name(p.id)} — ${Money.format(result.shares.getValue(p.id))}")
            if (!summary) for (row in result.breakdown[p.id].orEmpty()) {
                val count = if ((row.quantity ?: 0) > 1) " ×${row.quantity}" else ""
                text.add("• ${row.name}$count  ${Money.format(row.amountSen)}")
            }
        }
        val dues = (open ?: result.dues).filter { person == null || it.from == person || it.to == person }
        text.add(if (dues.isNotEmpty()) "\nStill to pay" else if (person == null) "\nEveryone settled" else "\nShare settled")
        for (due in dues) text.add("${name(due.from)} → ${name(due.to)}: ${Money.format(due.amountSen)}")
        text.add("\nSplit with Trekk")
        return text.joinToString("\n")
    }
}
