import Foundation

/// The report owns the financial selection. The display may include surrounding dates for context.
struct SpendingActivity {
    struct Day: Equatable {
        let date: Date
        let column, row: Int
        let selected, future, tracked: Bool
        let sen, count: Int
        let level: Double
    }

    struct Page: Equatable {
        let start, end: Date
        let columns: Int
        let days: [Day]
        let labels: [Label]
        struct Label: Equatable { let index: Int; let text: String }

        func bands(width: Double) -> [Page] {
            guard columns > 32, (width - 26) / Double(columns) < 9 else { return [self] }
            let split = (columns + 1) / 2
            let boundary = Ledger.calendar.date(byAdding: .day, value: split * 7, to: start)!
            return [band(0..<split, from: start, to: boundary), band(split..<columns, from: boundary, to: end)]
        }

        private func band(_ range: Range<Int>, from: Date, to: Date) -> Page {
            let days = days.filter { range.contains($0.column) }.map {
                Day(date: $0.date, column: $0.column - range.lowerBound, row: $0.row, selected: $0.selected,
                    future: $0.future, tracked: $0.tracked, sen: $0.sen, count: $0.count, level: $0.level)
            }
            return Page(start: from, end: to, columns: (columns + 1) / 2, days: days,
                        labels: SpendingActivity.monthLabels(days))
        }
    }

    let period: ReportPeriod
    let total: Int
    let starts: [Date]
    private let end: Date
    private let today: Date
    private let tracking: Date?
    private let daily: [Date: (sen: Int, count: Int)]
    private let peak: Int

    init(report: Report, all: [Transaction], now: Date) {
        period = report.period
        total = report.totals.spendingSen
        let c = Ledger.calendar
        today = c.startOfDay(for: now)
        let firstMonth = Ledger.startOfMonth(containing: period.start)
        let lastMonth = Ledger.startOfMonth(containing: period.lastDay)
        let context = period.days <= 7 && firstMonth == lastMonth
        let padding = period.days <= 7 && !context ? 7 : 0
        let first = context ? firstMonth : c.date(byAdding: .day, value: -padding, to: period.start)!
        let last = context ? c.date(byAdding: .month, value: 1, to: lastMonth)!.addingTimeInterval(-1) : c.date(byAdding: .day, value: padding, to: period.lastDay)!
        let start = c.dateInterval(of: .weekOfYear, for: first)!.start
        end = c.dateInterval(of: .weekOfYear, for: last)!.end
        let weeks = c.dateComponents([.day], from: start, to: end).day! / 7
        let pages = (weeks + 53) / 54
        starts = (0..<pages).map { c.date(byAdding: .day, value: ($0 * weeks / pages) * 7, to: start)! }
        tracking = all.lazy.filter { $0.status == .confirmed }.compactMap(\.occurredAt).min().map { c.startOfDay(for: $0) }
        var daily: [Date: (sen: Int, count: Int)] = [:]
        for row in report.rows {
            let sen = row.spendingSen
            guard sen != 0, let date = row.occurredAt else { continue }
            let day = c.startOfDay(for: date)
            daily[day, default: (0, 0)].sen += sen
            daily[day, default: (0, 0)].count += 1
        }
        self.daily = daily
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
        let length = c.dateComponents([.day], from: start, to: until).day!
        let days = (0..<length).map { slot in
            let date = c.date(byAdding: .day, value: slot, to: start)!
            let amounts = daily[date], sen = amounts?.sen ?? 0
            return Day(date: date, column: slot / 7, row: slot % 7,
                       selected: period.contains(date), future: date > today, tracked: tracking.map { date >= $0 } ?? false,
                       sen: sen, count: amounts?.count ?? 0, level: sen < 0 ? -0.24 : sqrt(min(1, Double(sen) / Double(peak))))
        }
        return Page(start: start, end: until, columns: length / 7, days: days, labels: Self.monthLabels(days))
    }

    private static func monthLabels(_ days: [Day]) -> [Page.Label] {
        let dates = days.filter { Ledger.calendar.component(.day, from: $0.date) == 1 }
        var labels = dates.map { Page.Label(index: $0.column, text: ReportPeriod.text($0.date, "MMM")) }
        if labels.first?.index != 0, let first = days.first {
            labels.insert(.init(index: 0, text: ReportPeriod.text(first.date, "MMM")), at: 0)
        }
        return labels
    }
}
