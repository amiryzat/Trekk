import Foundation

/// The spending between two dates, seen together. Ported to Android in `domain/Trip.kt`; change both.
struct Trip: SyncedItem {
    static let kind = "trip"
    var id = UUID()
    var name: String
    /// First and last day, both included.
    var start: Date
    var end: Date
    var budgetSen: Int?
    /// Rows inside the dates that aren't part of it, and rows outside them that are, such as the flight.
    var excluded: [UUID]?
    var added: [UUID]?

    enum Phase: Int { case running, upcoming, past }

    /// First instant of the first day, and of the day after the last.
    private var interval: (from: Date, to: Date) {
        let last = Ledger.calendar.startOfDay(for: max(start, end))
        return (Ledger.calendar.startOfDay(for: start), Ledger.calendar.date(byAdding: .day, value: 1, to: last) ?? last)
    }

    func covers(_ t: Transaction) -> Bool {
        guard let date = t.occurredAt else { return false }
        let (from, to) = interval
        return date >= from && date < to
    }

    func contains(_ t: Transaction) -> Bool {
        t.spendingSen != 0 && (added?.contains(t.id) == true || (covers(t) && excluded?.contains(t.id) != true))
    }

    /// Takes a row in or leaves it out.
    mutating func set(_ t: Transaction, included: Bool) {
        added = (added ?? []).filter { $0 != t.id }
        excluded = (excluded ?? []).filter { $0 != t.id }
        if included, !covers(t) { added?.append(t.id) }
        if !included, covers(t) { excluded?.append(t.id) }
        if added?.isEmpty == true { added = nil }
        if excluded?.isEmpty == true { excluded = nil }
    }

    func phase(on date: Date) -> Phase {
        let (from, to) = interval
        return date < from ? .upcoming : date < to ? .running : .past
    }

    var days: Int { max(Ledger.calendar.dateComponents([.day], from: interval.from, to: interval.to).day ?? 1, 1) }

    /// For the average a day: while it runs, only the days so far.
    func countedDays(on date: Date) -> Int {
        guard phase(on: date) == .running else { return days }
        return (Ledger.calendar.dateComponents([.day], from: interval.from, to: date).day ?? 0) + 1
    }

    /// The running one first, then the next ones, then the latest.
    static func sorted(_ trips: [Trip], on date: Date) -> [Trip] {
        trips.sorted { a, b in
            let (x, y) = (a.phase(on: date), b.phase(on: date))
            if x != y { return x.rawValue < y.rawValue }
            if a.start != b.start { return x == .past ? a.start > b.start : a.start < b.start }
            return a.id.uuidString < b.id.uuidString
        }
    }
}
