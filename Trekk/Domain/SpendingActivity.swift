import Foundation

/// The report owns the financial selection. The display may include surrounding dates for context.
struct SpendingActivity {
    struct Day: Equatable {
        let date: Date
        let column, row: Int
        let selected, future, tracked, placeholder: Bool
        var inspectable: Bool { selected && !future }
        let sen, count: Int
        let level: Double
    }

    struct Page: Equatable {
        let start, end: Date
        let columns: Int
        let focused: Bool
        let days: [Day]
        let labels: [Label]
        struct Label: Equatable { let index: Int; let text: String; let month: Date; let emphasized: Bool }

        func bands(width: Double) -> [Page] {
            guard columns > 32, (width - 26) / Double(columns) < 9 else { return [self] }
            let split = (columns + 1) / 2
            let boundary = Ledger.calendar.date(byAdding: .day, value: split * 7, to: start)!
            return [band(0..<split, from: start, to: boundary), band(split..<columns, from: boundary, to: end)]
        }

        private func band(_ range: Range<Int>, from: Date, to: Date) -> Page {
            let days = days.filter { range.contains($0.column) }.map {
                Day(date: $0.date, column: $0.column - range.lowerBound, row: $0.row, selected: $0.selected,
                    future: $0.future, tracked: $0.tracked, placeholder: $0.placeholder, sen: $0.sen, count: $0.count, level: $0.level)
            }
            return Page(start: from, end: to, columns: (columns + 1) / 2, focused: focused, days: days,
                        labels: SpendingActivity.monthLabels(days))
        }
    }

    let period: ReportPeriod
    let total: Int
    let starts: [Date]
    private let end: Date
    private let context: ClosedRange<Date>
    private let today: Date
    private let tracking: Date?
    private let daily: [Date: (sen: Int, count: Int)]
    private let peak: Int

    init(report: Report, all: [Transaction], now: Date) {
        period = report.period
        total = report.totals.spendingSen
        let c = Ledger.calendar
        let today = c.startOfDay(for: now)
        self.today = today
        let midpoint = c.date(byAdding: .day, value: (period.days - 1) / 2, to: period.start)!
        let month = Ledger.startOfMonth(containing: midpoint)
        var first = period.start, last = period.lastDay
        if period.days <= 122 {
            first = min(first, c.date(byAdding: .month, value: -2, to: month)!)
            last = max(last, c.date(byAdding: .month, value: 3, to: month)!.addingTimeInterval(-1))
        }
        context = first...last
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
        peak = max(1, daily.lazy.filter { $0.key <= today }.map { $0.value.sen }.max() ?? 0)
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
        let focused = period.days <= 122
        let blanks = period.kind == .year || focused
        let days = (0..<length).map { slot in
            let date = c.date(byAdding: .day, value: slot, to: start)!
            let amounts = daily[date], sen = amounts?.sen ?? 0
            let selected = period.contains(date), future = date > today
            let level = future ? 0 : sen < 0 ? -0.24 : sqrt(min(1, Double(sen) / Double(peak)))
            return Day(date: date, column: slot / 7, row: slot % 7, selected: selected, future: future,
                       tracked: tracking.map { date >= $0 } ?? false,
                       placeholder: blanks && !context.contains(date),
                       sen: sen, count: amounts?.count ?? 0, level: level)
        }
        return Page(start: start, end: until, columns: length / 7, focused: focused, days: days, labels: Self.monthLabels(days))
    }

    private static func monthLabels(_ days: [Day]) -> [Page.Label] {
        let visible = days.filter { !$0.placeholder }
        let activeMonths = Set(visible.filter(\.selected).map { Ledger.startOfMonth(containing: $0.date) })
        func label(_ day: Day) -> Page.Label {
            let month = Ledger.startOfMonth(containing: day.date)
            return .init(index: day.column, text: ReportPeriod.text(day.date, "MMM"), month: month,
                         emphasized: activeMonths.contains(month))
        }
        var labels = visible.filter { Ledger.calendar.component(.day, from: $0.date) == 1 }.map(label)
        if let first = visible.first, labels.first?.index != first.column { labels.insert(label(first), at: 0) }
        return labels
    }
}
