import Foundation

/// A pattern found by plain code. Every figure in it comes from the user's own records.
struct SpendingInsight: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case risingCategory, unusualPurchase, billCluster, recurringExpense, lowCash
    }

    let kind: Kind
    let title: String
    let figures: [String]
    let period: String
    let assumptions: [String]
    var id: String { kind.rawValue + title }
}

enum SpendingInsights {
    /// Thresholds, kept here so the assumptions shown to the user match the code.
    static let risingPercent = 25
    static let risingMinimumSen = 5_000
    static let unusualMultiple = 3
    static let unusualMinimumSen = 5_000
    static let unusualSampleSize = 10

    struct Result: Equatable, Sendable {
        var insights: [SpendingInsight]
        /// What could not be checked, and why.
        var notEnoughData: [String]
    }

    static func build(transactions: [Transaction], categories: [Category], upcoming: [CashEvent],
                      forecast: CashForecast?, today: Date, calendar: Calendar = Ledger.calendar) -> Result {
        let confirmed = transactions.filter { $0.status == .confirmed && $0.amountSen != nil && $0.occurredAt != nil }
        let start = calendar.startOfDay(for: today)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        func daysAgo(_ n: Int) -> Date { calendar.date(byAdding: .day, value: -n, to: tomorrow) ?? tomorrow }
        let style = Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: calendar.timeZone)
        func range(_ from: Date, _ to: Date) -> String {
            "\(from.formatted(style)) – \((calendar.date(byAdding: .day, value: -1, to: to) ?? to).formatted(style))"
        }

        var insights: [SpendingInsight] = []
        var missing: [String] = []
        let earliest = confirmed.compactMap(\.occurredAt).min()

        // Rising categories: last 30 days against the 30 before.
        if let earliest, earliest <= daysAgo(60) {
            let names = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0.name) })
            let current = netByCategory(confirmed, from: daysAgo(30), to: tomorrow, names: names)
            let previous = netByCategory(confirmed, from: daysAgo(60), to: daysAgo(30), names: names)
            let rising = current.compactMap { name, now -> (String, Int, Int)? in
                let before = previous[name, default: 0]
                guard before > 0, now - before >= risingMinimumSen,
                      now * 100 >= before * (100 + risingPercent) else { return nil }
                return (name, before, now)
            }.sorted { $0.2 - $0.1 > $1.2 - $1.1 }
            for (name, before, now) in rising.prefix(3) {
                insights.append(SpendingInsight(
                    kind: .risingCategory, title: "\(name) spending is up",
                    figures: ["Last 30 days: \(Money.format(now))", "30 days before: \(Money.format(before))",
                              "Change: +\(Money.format(now - before)) (+\((now - before) * 100 / before)%)"],
                    period: range(daysAgo(60), tomorrow),
                    assumptions: ["Net of refunds. Flagged when up at least \(risingPercent)% and \(Money.format(risingMinimumSen))."]))
            }
        } else {
            missing.append("Rising categories need at least 60 days of history.")
        }

        // Unusually high purchases: last 30 days against the median of the 90 days before.
        let expenses = confirmed.filter { $0.type == .expense }
        let sample = expenses.filter { $0.occurredAt! >= daysAgo(120) && $0.occurredAt! < daysAgo(30) }
            .compactMap(\.amountSen).sorted()
        if sample.count >= unusualSampleSize {
            let median = sample.count % 2 == 1 ? sample[sample.count / 2]
                : (sample[sample.count / 2 - 1] + sample[sample.count / 2]) / 2
            let threshold = max(median * unusualMultiple, unusualMinimumSen)
            let unusual = expenses.filter { $0.occurredAt! >= daysAgo(30) && $0.amountSen! >= threshold }
                .sorted { $0.amountSen! > $1.amountSen! }
            for transaction in unusual.prefix(3) {
                let name = transaction.merchant ?? transaction.note ?? "An expense"
                insights.append(SpendingInsight(
                    kind: .unusualPurchase, title: "\(name) was unusually high",
                    figures: ["Amount: \(Money.format(transaction.amountSen!)) on \(transaction.occurredAt!.formatted(style))",
                              "Typical expense: \(Money.format(median)) (median of \(sample.count))"],
                    period: range(daysAgo(120), tomorrow),
                    assumptions: ["Flagged at \(unusualMultiple)× the typical expense and at least \(Money.format(unusualMinimumSen))."]))
            }
        } else {
            missing.append("Unusual purchases need at least \(unusualSampleSize) expenses from 30 to 120 days ago.")
        }

        // Clusters of upcoming payments: the busiest 7 days in the next 30.
        let horizon = calendar.date(byAdding: .day, value: 30, to: start) ?? start
        let outgoing = upcoming.filter { $0.amountSen < 0 && $0.date >= start && $0.date < horizon }
        var best: (from: Date, events: [CashEvent])?
        for event in outgoing {
            let from = calendar.startOfDay(for: event.date)
            let to = calendar.date(byAdding: .day, value: 7, to: from) ?? from
            let window = outgoing.filter { $0.date >= from && $0.date < to }
            let total = window.reduce(0) { $0 - $1.amountSen }
            if window.count >= 3, total > (best?.events.reduce(0) { $0 - $1.amountSen } ?? 0) { best = (from, window) }
        }
        if let best {
            let total = best.events.reduce(0) { $0 - $1.amountSen }
            let to = calendar.date(byAdding: .day, value: 7, to: best.from) ?? best.from
            let estimated = best.events.filter { $0.kind == .estimated }.reduce(0) { $0 - $1.amountSen }
            insights.append(SpendingInsight(
                kind: .billCluster, title: "\(best.events.count) payments fall within one week",
                figures: ["Total: \(Money.format(total))"] + (estimated > 0 ? ["Of which estimated: \(Money.format(estimated))"] : [])
                    + best.events.map { "\($0.label): \(Money.format(-$0.amountSen)) on \($0.date.formatted(style))" },
                period: range(best.from, to),
                assumptions: ["From recurring items, subscriptions and PayLater instalments in Trekk."]))
        }

        // Recurring expenses: same merchant in at least 3 of the last 4 months, amounts within 10%.
        if let earliest, earliest <= daysAgo(90) {
            let monthStart = Ledger.startOfMonth(containing: today)
            let first = calendar.date(byAdding: .month, value: -3, to: monthStart) ?? monthStart
            let recent = expenses.filter { $0.occurredAt! >= first }
            let byMerchant = Dictionary(grouping: recent) { CategoryRules.merchantKey($0.merchant) ?? "" }
            var found: [(String, Int, Int)] = []
            for (key, items) in byMerchant where !key.isEmpty {
                let months = Set(items.map { Ledger.startOfMonth(containing: $0.occurredAt!) })
                let amounts = items.compactMap(\.amountSen).sorted()
                let median = amounts[amounts.count / 2]
                guard months.count >= 3, amounts.allSatisfy({ abs($0 - median) * 10 <= median }) else { continue }
                found.append((items.first?.merchant ?? key, median, months.count))
            }
            for (name, median, months) in found.sorted(by: { $0.1 > $1.1 }).prefix(5) {
                insights.append(SpendingInsight(
                    kind: .recurringExpense, title: "\(name) looks recurring",
                    figures: ["About \(Money.format(median)) each time", "Seen in \(months) of the last 4 months"],
                    period: range(first, tomorrow),
                    assumptions: ["Same merchant name with amounts within 10% of the typical amount."]))
            }
        } else {
            missing.append("Recurring expenses need at least 90 days of history.")
        }

        // Low-cash dates from the forecast.
        if let forecast, let lowest = forecast.lowest, let first = forecast.bufferBreaches.first {
            insights.append(SpendingInsight(
                kind: .lowCash, title: lowest.balanceSen < 0 ? "Cash may run out" : "Cash may dip below your buffer",
                figures: ["First below buffer: \(first.formatted(style))",
                          "Lowest: \(Money.format(lowest.balanceSen)) on \(lowest.date.formatted(style))",
                          "Buffer: \(Money.format(forecast.bufferSen))"],
                period: range(start, calendar.date(byAdding: .day, value: forecast.days.count, to: start) ?? start),
                assumptions: ["Starts from your bank, cash and e-wallet balances.",
                              forecast.assumesIncome ? "Includes income from More → Recurring." : "No expected income is set up.",
                              "Estimated instalments are included; possible late fees are not."]))
        }

        if confirmed.isEmpty { missing.insert("There are no confirmed transactions yet.", at: 0) }
        return Result(insights: insights, notEnoughData: missing)
    }

    private static func netByCategory(_ transactions: [Transaction], from: Date, to: Date,
                                      names: [UUID: String]) -> [String: Int] {
        var totals: [String: Int] = [:]
        for t in transactions {
            guard let at = t.occurredAt, at >= from, at < to, let amount = t.amountSen else { continue }
            let name = t.categoryID.flatMap { names[$0] } ?? "Uncategorised"
            switch t.type {
            case .expense: totals[name, default: 0] += amount
            case .refund: totals[name, default: 0] -= amount
            default: break
            }
        }
        return totals
    }
}
