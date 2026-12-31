import Foundation

/// Calendar view of Statistics' already filtered report. Both render modes use these same signed amounts.
struct SpendingActivity {
    struct Day {
        let date: Date
        let number: Int
        let inPeriod: Bool
        let future: Bool
        let sen: Int
        let count: Int
        /// Square-root scale against the largest positive day in the selected period.
        let level: Double
    }

    let period: ReportPeriod
    let total: Int
    let today: Date
    private let daily: [Date: (sen: Int, count: Int)]
    private let peak: Int

    init(_ report: Report, today: Date = .now) {
        period = report.period
        total = report.totals.spendingSen
        let today = Ledger.calendar.startOfDay(for: today)
        self.today = today
        var daily: [Date: (sen: Int, count: Int)] = [:]
        for payment in report.rows {
            let sen = payment.spendingSen
            guard sen != 0, let date = payment.occurredAt else { continue }
            let day = Ledger.calendar.startOfDay(for: date)
            daily[day, default: (0, 0)].sen += sen
            daily[day, default: (0, 0)].count += 1
        }
        self.daily = daily
        peak = max(1, daily.lazy.filter { $0.key <= today }.map { $0.value.sen }.max() ?? 0)
    }

    var firstMonth: Date { Ledger.startOfMonth(containing: period.start) }
    var lastMonth: Date { Ledger.startOfMonth(containing: period.lastDay) }
    var defaultMonth: Date { Ledger.startOfMonth(containing: min(max(today, period.start), period.lastDay)) }

    func month(_ date: Date, by step: Int) -> Date {
        Ledger.calendar.date(byAdding: .month, value: step, to: date) ?? date
    }

    func days(in month: Date) -> [Day] {
        let calendar = Ledger.calendar
        guard let start = calendar.dateInterval(of: .weekOfYear, for: month)?.start,
              let nextMonth = calendar.date(byAdding: .month, value: 1, to: month) else { return [] }
        let last = calendar.date(byAdding: .day, value: -1, to: nextMonth) ?? month
        let end = calendar.dateInterval(of: .weekOfYear, for: last)?.end ?? nextMonth
        let count = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        return (0..<count).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            let included = date >= month && date < nextMonth && period.contains(date)
            let amounts = included ? daily[date] : nil
            let sen = amounts?.sen ?? 0
            return Day(date: date, number: calendar.component(.day, from: date), inPeriod: included, future: date > today,
                       sen: sen, count: amounts?.count ?? 0, level: date > today ? 0 : sqrt(Double(max(0, sen)) / Double(peak)))
        }
    }
}
