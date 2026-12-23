import Foundation

/// A date the user doesn't want to miss. It records no money.
struct Reminder: SyncedItem {
    static let kind = "reminder"
    var id = UUID()
    var title = ""
    var at: Date
    /// A `RepeatCycle`. Nil happens once.
    var cycle: String?
    /// The chosen day of the month, which a short month doesn't change.
    var day: Int?
    var note: String?
    var done: Bool?

    /// The first time it falls after `date`, or nil when there is none left.
    func next(after date: Date) -> Date? {
        guard done != true else { return nil }
        var time = at
        while time <= date {
            guard let cycle = cycle.flatMap(RepeatCycle.init(rawValue:)) else { return nil }
            let start = Ledger.calendar.startOfDay(for: time)
            let next = cycle.next(after: start, anchorDay: day ?? Ledger.calendar.component(.day, from: time))
            time = next.addingTimeInterval(time.timeIntervalSince(start))
        }
        return time
    }

    /// Ticked: a repeating one waits for its next date, the others are done.
    func completed(now: Date) -> Reminder {
        var copy = self
        if let next = next(after: max(at, now)) { copy.at = next } else { copy.done = true }
        return copy
    }
}
