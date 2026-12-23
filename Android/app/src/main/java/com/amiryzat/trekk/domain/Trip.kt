package com.amiryzat.trekk.domain

import java.time.LocalDate

/**
 * Port of Trip.swift; change both. The spending between two dates (both included), seen together. [excluded] are rows inside
 * the dates that aren't part of it, [added] rows outside them that are, such as the flight.
 */
data class Trip(override val id: String, val name: String, val start: LocalDate, val end: LocalDate, val budgetSen: Long? = null,
    val excluded: List<String> = emptyList(), val added: List<String> = emptyList()) : Record {
    enum class Phase { RUNNING, UPCOMING, PAST }

    private val last get() = maxOf(start, end)

    fun covers(t: Transaction) = Ledger.day(t.occurredAt) in start..last
    fun contains(t: Transaction) = Ledger.spendingSen(t) != 0L && (t.id in added || (covers(t) && t.id !in excluded))

    /** Takes a row in or leaves it out. */
    fun with(t: Transaction, included: Boolean): Trip {
        val rest = copy(added = added - t.id, excluded = excluded - t.id)
        return if (included && !covers(t)) rest.copy(added = rest.added + t.id) else if (!included && covers(t)) rest.copy(excluded = rest.excluded + t.id) else rest
    }

    fun phase(on: LocalDate) = if (on < start) Phase.UPCOMING else if (on <= last) Phase.RUNNING else Phase.PAST

    val days get() = (last.toEpochDay() - start.toEpochDay()).toInt() + 1
    /** For the average a day: while it runs, only the days so far. */
    fun countedDays(on: LocalDate) = if (phase(on) == Phase.RUNNING) (on.toEpochDay() - start.toEpochDay()).toInt() + 1 else days

    companion object {
        /** The running one first, then the next ones, then the latest. */
        fun sorted(trips: List<Trip>, on: LocalDate) = trips.sortedWith(compareBy({ it.phase(on) }, { it.start.toEpochDay() * if (it.phase(on) == Phase.PAST) -1 else 1 }, { it.id }))
    }
}
