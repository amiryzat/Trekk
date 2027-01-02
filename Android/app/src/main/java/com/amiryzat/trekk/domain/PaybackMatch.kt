package com.amiryzat.trekk.domain

import kotlin.math.abs

/**
 * Which payments a bank reported belong to somebody in Paybacks. Port of PaybackMatch.swift; change both.
 *
 * Trekk links one by itself only when the bank wrote a name that the user has linked to that person before and the amount is
 * exactly what is open. Everything less is a question: a payment given to the wrong person is worse than one more tap.
 */
object PaybackMatch {
    /** On the bank's row, when what the user had recorded themselves took its place. */
    const val sameReason = "Already in Paybacks"
    const val dayMs = 86_400_000L

    /** [recorded]: what the user had already recorded for it, a transaction or a [PersonPayment], called [what]. */
    data class Match(val payment: Transaction, val person: Payee, val recorded: String? = null, val what: String? = null, val sure: Boolean = false) {
        val incoming get() = payment.type == TransactionType.INCOME
        val question get() = if (recorded != null) "Already recorded?" else if (incoming) "Did ${person.name} pay you back?" else "Did you pay ${person.name} back?"

        fun text(account: String): String {
            val sen = Money.format(payment.amountSen ?: 0)
            val name = payment.detectedName
            val paid = "$sen ${if (incoming) "from" else "to"} ${name ?: "somebody"} · ${listOf(account, Ledger.day(payment.occurredAt).short).filter { it.isNotEmpty() }.joinToString(", ")}"
            return if (recorded == null) paid else "$paid\n\nIs it the $sen you recorded for ${what ?: person.name}?"
        }
    }

    /** What Trekk says about the payments it linked by itself. */
    fun report(payments: List<Transaction>) = payments.joinToString("\n") {
        val who = it.extra.person.orEmpty()
        val sen = Money.format(it.amountSen ?: 0)
        if (it.type == TransactionType.INCOME) "$who paid you back $sen." else "You paid $who back $sen."
    }

    /** [fresh]: the bank's payments that aren't linked to anything. At most one for each person, because it changes what is open. */
    fun find(fresh: List<Transaction>, ledger: PaybackLedger, outside: List<PersonPayment>, all: Collection<Transaction>): List<Match> {
        if (fresh.isEmpty() || ledger.people.isEmpty()) return emptyList()
        val own = OwnTransfers.ownNames(all)
        // How a bank writes each of them, learned from the repayments that are theirs already. A loan may name the shop.
        val known = HashMap<String, MutableSet<String>>()
        val whose = HashMap<String, PaybackLedger.Person>()
        for (person in ledger.people) for (entry in person.entries) {
            val row = entry.transaction ?: continue
            whose.getOrPut(row.id) { person }
            if (entry.isPayment) row.extra.detected?.let { known.getOrPut(SmartName.key(it)) { mutableSetOf() } += person.id }
        }
        val typed = all.filter { it.status == Status.CONFIRMED && it.source == Source.MANUAL && it.extra.detected == null && it.id in whose }
        return fresh.sortedWith(compareBy({ it.occurredAt }, { it.id })).mapNotNull { match(it, ledger, typed, outside, whose, known, own) }
            .sortedByDescending { it.sure }.distinctBy { it.person.id }
    }

    private fun match(t: Transaction, ledger: PaybackLedger, typed: List<Transaction>, outside: List<PersonPayment>, whose: Map<String, PaybackLedger.Person>,
        known: Map<String, Set<String>>, own: OwnTransfers.Names): Match? {
        val sen = t.amountSen ?: return null
        val incoming = t.type == TransactionType.INCOME
        fun gap(at: Long) = abs(at - t.occurredAt)
        val name = t.detectedName
        if (OwnTransfers.isOwn(name, own)) return null
        val isTransfer = t.method == PaymentMethod.BANK_TRANSFER || t.method == PaymentMethod.QR

        typed.filter { it.type == t.type && it.amountSen == sen && it.accountId == t.accountId && gap(it.occurredAt) <= dayMs }.minByOrNull { gap(it.occurredAt) }
            ?.let { row -> return Match(t, whose.getValue(row.id).payee, row.id, if (row.extra.isRepayment) null else row.note ?: row.merchant) }
        if (isTransfer) outside.filter { it.incoming == incoming && it.amountSen == sen && gap(it.at) <= dayMs }.minByOrNull { gap(it.at) }
            ?.let { return Match(t, Payee(it.personId, it.person), it.id) }

        if (!isTransfer || name == null) return null
        val day = Ledger.day(t.occurredAt)
        // Nobody pays something back before it was there.
        val open = ledger.open.filter { person -> (person.netSen > 0) == incoming && person.entries.any { it.leftSen > 0 && Ledger.day(it.at) <= day } }
        fun fits(person: PaybackLedger.Person) = abs(person.netSen) == sen || person.entries.any { it.leftSen == sen }
        val ids = known[SmartName.key(name)]
        val bank = " ${CategoryRules.normalized(name)} "
        val theirs = if (ids != null) open.filter { it.id in ids }
            else open.filter { " ${CategoryRules.normalized(it.name)} " in bank }.ifEmpty { if (incoming || t.method == PaymentMethod.BANK_TRANSFER) open.filter(::fits) else emptyList() }
        val person = theirs.singleOrNull() ?: theirs.filter(::fits).singleOrNull() ?: return null
        return Match(t, person.payee, sure = ids?.size == 1 && fits(person))
    }
}

/** What the user sends to ask for [sen] back. [pay]: where to, such as "Maybank 1234". */
fun PaybackLedger.Person.request(sen: Long, pay: String?): String {
    val lines = mutableListOf("Hi $name, could you pay me back ${Money.format(sen)}?")
    val open = entries.filter { it.leftSen > 0 }.reversed()
    // Another amount than all of it isn't the sum of these.
    if (sen == netSen) for (entry in open.takeLast(8)) {
        val title = when (val source = entry.source) {
            is PaybackLedger.Source.Loan -> source.debt.note ?: "Loan"
            is PaybackLedger.Source.Bill -> source.bill.title.ifEmpty { source.bill.merchant }.takeUnless { it.isEmpty() || it.startsWith("Paid for ") } ?: "Shared cost"
            else -> continue
        }
        lines += "• $title, ${Ledger.day(entry.at).short}: ${Money.format(entry.leftSen)}"
    }
    if (pay != null) lines += pay
    return lines.joinToString("\n")
}
