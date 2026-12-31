import Foundation

/// A rolling year on Trekk's Monday-first Kuala Lumpur calendar, independent of the report period.
struct SpendingActivity {
    struct Day {
        let date: Date
        let inRange: Bool
        let tracked: Bool
        let sen: Int
        let count: Int
        let level: Double
    }

    let start: Date
    let today: Date
    let total: Int
    let days: [Day]
    let highest: Day?
    let months: [(week: Int, label: String)]
    var weeks: Int { days.count / 7 }

    /// The same non-date filtered rows that feed Statistics. Tracking starts with the first confirmed dated entry in the book.
    init(filtered: [Transaction], all: [Transaction], now: Date) {
        let calendar = Ledger.calendar
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 1, to: today)!
        let start = calendar.date(byAdding: .year, value: -1, to: end)!
        let first = calendar.dateInterval(of: .weekOfYear, for: start)!.start
        let last = calendar.dateInterval(of: .weekOfYear, for: today)!.end
        let tracking = all.lazy.filter { $0.status == .confirmed }.compactMap(\.occurredAt).min()
            .map { calendar.startOfDay(for: $0) }
        var daily: [Date: (sen: Int, count: Int)] = [:]
        var total = 0
        for entry in filtered {
            let sen = entry.spendingSen
            guard sen != 0, let date = entry.occurredAt, date >= start, date < end else { continue }
            let day = calendar.startOfDay(for: date)
            daily[day, default: (0, 0)].sen += sen
            daily[day, default: (0, 0)].count += 1
            total += sen
        }
        let peak = max(1, daily.values.map(\.sen).max() ?? 0)
        var days: [Day] = [], months: [(Int, String)] = []
        for offset in 0..<(calendar.dateComponents([.day], from: first, to: last).day ?? 0) {
            let date = calendar.date(byAdding: .day, value: offset, to: first)!
            let inRange = date >= start && date <= today
            let sen = daily[date]?.sen ?? 0
            if inRange, date == start || calendar.component(.day, from: date) == 1 {
                months.append((offset / 7, ReportPeriod.text(date, "MMM")))
            }
            days.append(Day(date: date, inRange: inRange, tracked: inRange && (tracking.map { date >= $0 } ?? false),
                            sen: sen, count: daily[date]?.count ?? 0, level: sqrt(Double(max(0, sen)) / Double(peak))))
        }
        self.start = start
        self.today = today
        self.total = total
        self.days = days
        self.months = months
        highest = days.filter { $0.sen > 0 }.max { $0.sen < $1.sen }
    }
}
