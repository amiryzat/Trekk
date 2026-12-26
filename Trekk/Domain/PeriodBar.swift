import Foundation

// The period bar under Transactions and Statistics, and the balance line. Ported to Android in `domain/PeriodBar.kt`; change both.

/// The pages of the bar. Each keeps its own choice, and swiping to a page shows it.
enum PeriodPage: Int, CaseIterable, Sendable {
    /// The last 7 days, 30 days and so on.
    case rolling
    /// Today, this week, month or year, with an arrow to the ones before.
    case calendar
    /// From one day to another.
    case custom
}

extension TransactionFilter {
    static func dates(_ period: DatePeriod) -> TransactionFilter { TransactionFilter(period: period) }

    /// This filter with the dates of another.
    func withDates(of other: TransactionFilter) -> TransactionFilter {
        var filter = self
        (filter.period, filter.from, filter.to) = (other.period, other.from, other.to)
        return filter
    }

    func hasDates(of other: TransactionFilter) -> Bool { period == other.period && from == other.from && to == other.to }

    /// The dates as a week, month, year or any days. Nil is all time.
    func span(at now: Date = .now) -> ReportPeriod? {
        guard let days = days(at: now) else { return nil }
        let first = Ledger.calendar.startOfDay(for: days.lowerBound), last = Ledger.calendar.startOfDay(for: days.upperBound)
        return [.week, .month, .year].map { ReportPeriod($0, containing: first) }.first { $0.start == first && $0.lastDay == last }
            ?? ReportPeriod(from: first, to: last)
    }

    /// Shows a period. The current one moves along with today.
    func showing(_ span: ReportPeriod, at now: Date = .now) -> TransactionFilter {
        if let current = Self.current.first(where: { Self.dates($0).span(at: now) == span }) { return withDates(of: .dates(current)) }
        return withDates(of: TransactionFilter(from: span.start, to: span.lastDay))
    }

    /// What the menu of the calendar page offers, with all time as the last.
    static let current: [DatePeriod] = [.today, .thisWeek, .thisMonth, .thisYear]

    /// The page that shows these dates.
    func page(at now: Date = .now) -> PeriodPage {
        if let period, DatePeriod.rolling.contains(period) { return .rolling }
        guard let span = span(at: now) else { return .calendar }
        return span.kind != .dates || span.days == 1 ? .calendar : .custom
    }

    /// "This month", "November 2026" or "All time".
    func spanTitle(at now: Date = .now) -> String {
        guard let span = span(at: now) else { return "All time" }
        return Self.current.first { Self.dates($0).span(at: now) == span }?.title ?? span.title
    }

    /// The period before or after. Nil when there is none: before all time, or later than `latest`.
    func moved(by count: Int, latest: Date, at now: Date = .now) -> TransactionFilter? {
        guard let next = span(at: now)?.moved(by: count), count < 0 || next.start <= max(latest, now) else { return nil }
        return showing(next, at: now)
    }

    /// The days a report covers. All time runs from the first payment to the last, or today.
    func reportPeriod(_ transactions: [Transaction], at now: Date = .now) -> ReportPeriod {
        if let span = span(at: now) { return span }
        let dates = transactions.filter { $0.status == .confirmed }.compactMap(\.occurredAt)
        return ReportPeriod(from: min(dates.min() ?? now, now), to: max(dates.max() ?? now, now))
    }
}

/// What bank, cash and e-wallet accounts held together at the end of each day or month. Like Net Worth, it only shows
/// what is known: a balance the user set says nothing about the time before it.
struct BalanceHistory: Sendable {
    /// Oldest first. Days that haven't come yet aren't there.
    let points: [DailySpend]
    /// At the end of the period, or now while it runs. Nil when it isn't known.
    let sen: Int?

    /// `days`: the first day of each step, as in a report's bars.
    init(accounts: [Account], transactions: [Transaction], days: [Date], end: Date, now: Date = .now) {
        var known = Date.distantPast, start = 0, changes: [(at: Date, sen: Int)] = []
        for account in accounts {
            start += account.startingBalanceSen
            if let set = account.balanceBaselineAt { known = max(known, set) }
            else if account.startingBalanceSen != 0 { known = max(known, account.createdAt) }
            for t in transactions {
                let change = Ledger.change(in: account, by: t)
                if change != 0 { changes.append((t.occurredAt ?? .distantFuture, change)) }
            }
        }
        changes.sort { $0.at < $1.at }
        var points: [DailySpend] = [], total = start, next = 0
        for (i, day) in days.enumerated() where day <= now && !accounts.isEmpty {
            let until = i + 1 < days.count ? days[i + 1] : end
            // Now is what Home shows, with payments dated ahead.
            while next < changes.count, until > now || changes[next].at < until { total += changes[next].sen; next += 1 }
            if known < until { points.append(DailySpend(day: day, amountSen: total)) }
        }
        self.points = points
        sen = points.last?.amountSen
    }

    /// The accounts that make up the available funds on Home, or the chosen ones among them.
    static func accounts(_ all: [Account], chosen: Set<UUID>) -> [Account] {
        all.filter { $0.provider != .paylater && $0.provider != .creditCard && $0.extra.leftOutOfNetWorth != true && (chosen.isEmpty || chosen.contains($0.id)) }
    }
}
