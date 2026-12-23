package com.amiryzat.trekk

import com.amiryzat.trekk.domain.*
import org.junit.Assert.*
import org.junit.Test

/** Typed sentences. Synthetic data. The same table is in the iPhone's QuickEntryTests. */
class QuickEntryTest {
    /** Wednesday 23 December 2026, 12:30 in Kuala Lumpur. */
    private val now = java.time.LocalDateTime.of(2026, 12, 23, 12, 30).atZone(Ledger.zone).toInstant().toEpochMilli()
    private val accounts = listOf("Maybank" to Provider.MAYBANK, "Reload" to Provider.TNG, "Purse" to Provider.CASH, "Daily" to Provider.RYT, "Holiday" to Provider.RYT, "Grab" to Provider.OTHER, "SPayLater" to Provider.PAYLATER)
        .map { Account(it.first, it.first, it.second, 0, now) }
    private val categories = listOf("Food", "Groceries", "Transport", "Bills", "Shopping", "Salary", "Other").map { Category(it, it, now) }

    private fun read(sentence: String): String {
        val d = QuickEntry.read(sentence, now, accounts, categories) { CategoryRules.categoryName(it) ?: "Other" }
        val at = d.at?.let { java.time.Instant.ofEpochMilli(it).atZone(Ledger.zone) }
        return listOf(d.type?.wire, d.amountSen, at?.let { "${it.dayOfMonth}/${it.monthValue} ${it.hour}:${it.minute}" }, d.merchant, d.note, d.categoryId, d.accountId, d.destinationId).joinToString("|") { "${it ?: "-"}" }
    }

    /** type | sen | when | shop | note | category | account | to */
    @Test fun reads() { for ((sentence, expected) in listOf(
        "lunch 15 at mamak" to "-|1500|-|Mamak|Lunch|Food|-|-",
        "lunch 15 at" to "-|1500|-|-|Lunch|Food|-|-",
        "grab 12.50 semalam" to "-|1250|22/12 12:30|Grab|-|Transport|-|-",
        "grab to klcc 15" to "-|1500|-|Grab|To klcc|Transport|-|-",
        "gaji 3000" to "income|300000|-|-|Gaji|Salary|-|-",
        "bayar gaji 500" to "-|50000|-|-|Gaji|-|-|-",
        "transfer 50 to tng" to "transfer|5000|-|-|-|-|-|Reload",
        "top up tng 20 dari maybank untuk tol" to "transfer|2000|-|-|Tol|-|Maybank|Reload",
        "transfer 50 maybank tng" to "transfer|5000|-|-|Maybank tng|-|-|-",
        "transfer 50 to ali" to "-|5000|-|Ali|-|Other|-|-",
        "dinner rm18 yesterday maybank" to "-|1800|22/12 12:30|-|Dinner|Food|Maybank|-",
        "paid 50 to maybank" to "-|5000|-|Maybank|-|Other|-|-",
        "ryt 20 lunch" to "-|2000|-|Ryt lunch|-|Food|-|-",
        "refund shopee 30" to "refund|3000|-|Shopee|-|Shopping|-|-",
        "2 kopi 8" to "-|-|-|-|2 kopi 8|Food|-|-",
        "2 kopi rm8" to "-|800|-|-|2 kopi|Food|-|-",
        "rm5 lunch rm6" to "-|-|-|Rm5 lunch rm6|-|Food|-|-",
        "7 eleven 12" to "-|1200|-|7 eleven|-|Food|-|-",
        "99 speedmart 20.50 tunai" to "-|2050|-|99 Speedmart|-|Groceries|Purse|-",
        "RM1,250.00 sewa" to "-|125000|-|-|Sewa|Bills|-|-",
        "parking 50 sen" to "-|50|-|-|Parking|Transport|-|-",
        "lunch 15.505" to "-|-|-|Lunch 15.505|-|Food|-|-",
        "10% off shoes 90" to "-|9000|-|10% off shoes|-|Shopping|-|-",
        "lunch 12 15 dec" to "-|1200|15/12 12:30|-|Lunch|Food|-|-",
        "lunch 12 5/1" to "-|1200|5/1 12:30|-|Lunch|Food|-|-",
        "dinner 40 friday" to "-|4000|18/12 12:30|-|Dinner|Food|-|-",
        "dinner 40 last wednesday" to "-|4000|16/12 12:30|-|Dinner|Food|-|-",
        "kopi 8 am 5" to "-|500|23/12 8:0|-|Kopi|Food|-|-",
        "makan pukul 8 malam 12" to "-|1200|-|-|Makan|Food|-|-",
        "" to "-|-|-|-|-|-|-|-",
    )) assertEquals(sentence, expected, read(sentence)) }

    @Test fun keepsWhatTheUserTyped() {
        assertEquals("1.00", QuickEntry.follow("", "1.00", null, ""))
        assertEquals("", QuickEntry.follow("1.00", null, "1.00", ""))
        assertEquals("9.00", QuickEntry.follow("9.00", null, "1.00", ""))
        assertEquals("9.00", QuickEntry.follow("9.00", "1.00", "1.00", ""))
    }
}
