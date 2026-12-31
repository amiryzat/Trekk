import Foundation

/// The report owns the financial selection. The display may include surrounding dates for context.
struct SpendingActivity {
    struct Day: Equatable {
        let date: Date
        let column, row, number: Int
        let selected, future, tracked: Bool
        let sen, count: Int
        let level: Double
    }

    struct Page: Equatable {
        let start, end: Date
        let monthly: Bool
        let columns, rows: Int
        let days: [Day]
        let labels: [Label]
        struct Label: Equatable { let index: Int; let text: String }
    }

    let period: ReportPeriod
    let total: Int
    let starts: [Date]
    private let end: Date
    private let today: Date
    private let tracking: Date?
    private let daily: [Date: (sen: Int, count: Int)]
    private let peak: Int
    private let monthly: Bool

    init(report: Report, filtered: [Transaction], all: [Transaction], now: Date) {
        period = report.period
        total = report.totals.spendingSen
        let c = Ledger.calendar
        today = c.startOfDay(for: now)
        let start = Ledger.startOfMonth(containing: report.period.start)
        let last = Ledger.startOfMonth(containing: report.period.lastDay)
        end = c.date(byAdding: .month, value: 1, to: last)!
        let months = (c.dateComponents([.month], from: start, to: last).month ?? 0) + 1
        monthly = months == 1 || months == 2 && report.period.days <= 35
        starts = stride(from: 0, to: months, by: 12).map { c.date(byAdding: .month, value: $0, to: start)! }
        tracking = all.lazy.filter { $0.status == .confirmed }.compactMap(\.occurredAt).min().map { c.startOfDay(for: $0) }
        var daily: [Date: (sen: Int, count: Int)] = [:]
        for row in filtered {
            let sen = row.spendingSen
            guard sen != 0, let date = row.occurredAt, date >= start, date < end else { continue }
            let day = c.startOfDay(for: date)
            daily[day, default: (0, 0)].sen += sen
            daily[day, default: (0, 0)].count += 1
        }
        self.daily = daily
        // Keep the colour scale steady when only the highlighted range changes within this context.
        peak = max(1, daily.values.map(\.sen).max() ?? 0)
    }

    var title: String {
        guard period.kind == .dates || period.kind == .week, period.days > 1,
              Ledger.startOfMonth(containing: period.start) == Ledger.startOfMonth(containing: period.lastDay) else { return period.title }
        return ReportPeriod.text(period.start, "d") + "–" + ReportPeriod.text(period.lastDay, "d MMM yyyy")
    }

    func page(at index: Int) -> Page {
        let c = Ledger.calendar, start = starts[index]
        let until = index + 1 < starts.count ? starts[index + 1] : end
        func day(_ date: Date, x: Int, y: Int) -> Day {
            let amounts = daily[date], sen = amounts?.sen ?? 0
            return Day(date: date, column: x, row: y, number: c.component(.day, from: date),
                       selected: period.contains(date), future: date > today, tracked: tracking.map { date >= $0 } ?? false,
                       sen: sen, count: amounts?.count ?? 0, level: sen < 0 ? -0.24 : sqrt(min(1, Double(sen) / Double(peak))))
        }
        if monthly {
            var month = start, rows = 0, days: [Day] = [], labels: [Page.Label] = []
            while month < until {
                let next = c.date(byAdding: .month, value: 1, to: month)!
                if rows > 0 {
                    labels.append(.init(index: rows, text: ReportPeriod.text(month, "MMMM")))
                    rows += 1
                }
                let leading = (c.component(.weekday, from: month) + 5) % 7
                let length = c.dateComponents([.day], from: month, to: next).day!
                for number in 0..<length {
                    let slot = leading + number
                    days.append(day(c.date(byAdding: .day, value: number, to: month)!, x: slot % 7, y: rows + slot / 7))
                }
                rows += (leading + length + 6) / 7
                month = next
            }
            return Page(start: start, end: until, monthly: true, columns: 7, rows: rows, days: days, labels: labels)
        }

        let leading = (c.component(.weekday, from: start) + 5) % 7
        let length = c.dateComponents([.day], from: start, to: until).day!
        let days = (0..<length).map { number in
            let slot = leading + number
            return day(c.date(byAdding: .day, value: number, to: start)!, x: slot / 7, y: slot % 7)
        }
        let labels = days.filter { $0.number == 1 }.map { Page.Label(index: $0.column, text: ReportPeriod.text($0.date, "MMM")) }
        return Page(start: start, end: until, monthly: false, columns: (leading + length + 6) / 7, rows: 7, days: days, labels: labels)
    }
}
