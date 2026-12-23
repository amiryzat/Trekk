package com.amiryzat.trekk.domain

import com.amiryzat.trekk.*

/** Port of Reminder.swift: a date the user doesn't want to miss. No [cycle] happens once. [day]: the chosen day of the month, which a short month doesn't change. */
data class Reminder(override val id: String, val title: String, val at: Long, val cycle: RepeatCycle? = null, val day: Int? = null, val note: String? = null, val done: Boolean? = null) : Record {
    /** The first time it falls after [ms], or null when there is none left. */
    fun next(ms: Long): Long? {
        if (done == true) return null
        var time = at
        while (time <= ms) {
            val date = Ledger.day(time)
            time = (cycle ?: return null).next(date, day ?: date.dayOfMonth).startMs + time - date.startMs
        }
        return time
    }

    /** Ticked: a repeating one waits for its next date, the others are done. */
    fun completed(now: Long): Reminder = next(maxOf(at, now))?.let { copy(at = it) } ?: copy(done = true)
}

val ReminderType = ItemType<Reminder>("reminder", {
    put("title", it.title); put("at", apple(it.at)); putOpt("cycle", it.cycle?.wire); putOpt("day", it.day); putOpt("note", it.note); putOpt("done", it.done)
}, { id -> Reminder(id, getString("title"), appleMs("at"), fromWire<RepeatCycle>(text("cycle")), int("day"), text("note"), bool("done")) })
