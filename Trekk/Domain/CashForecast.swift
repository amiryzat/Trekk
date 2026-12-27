import Foundation

/// Money expected to move on one KL day. Negative = money out.
struct CashEvent: Equatable, Sendable {
    enum Kind: String, Sendable {
        /// From a record the user entered: a recurring item, a subscription or a confirmed instalment.
        case confirmed
        /// Calculated by Trekk from a provider rule or custom rate.
        case estimated
    }

    var date: Date
    var amountSen: Int
    var label: String
    var kind: Kind
}

struct CashForecast: Equatable, Sendable {
    struct Day: Equatable, Sendable {
        let date: Date
        let balanceSen: Int
    }

    let startBalanceSen: Int
    let bufferSen: Int
    let days: [Day]
    let events: [CashEvent]
    let assumesIncome: Bool

    var lowest: Day? { days.min { $0.balanceSen == $1.balanceSen ? $0.date < $1.date : $0.balanceSen < $1.balanceSen } }
    var endBalanceSen: Int { days.last?.balanceSen ?? startBalanceSen }
    /// Days that end below the buffer.
    var bufferBreaches: [Date] { days.filter { $0.balanceSen < bufferSen }.map(\.date) }
    /// Days that end below zero, even if the month ends positive.
    var shortfalls: [Date] { days.filter { $0.balanceSen < 0 }.map(\.date) }

    /// Day-by-day balance from today: start balance, then each day's events and an even share of monthly
    /// essential spending. Everything is in sen; the essential share is distributed so each month sums exactly.
    init(today: Date, startBalanceSen: Int, events: [CashEvent], essentialMonthlySen: Int,
         bufferSen: Int, horizonDays: Int, calendar: Calendar = Ledger.calendar) {
        let start = calendar.startOfDay(for: today)
        let byDay = Dictionary(grouping: events) { max(calendar.startOfDay(for: $0.date), start) }
        var balance = startBalanceSen
        var days: [Day] = []
        for offset in 0..<max(horizonDays, 1) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { break }
            balance += byDay[day, default: []].reduce(0) { $0 + $1.amountSen }
            if essentialMonthlySen > 0, let length = calendar.range(of: .day, in: .month, for: day)?.count {
                let dayOfMonth = calendar.component(.day, from: day)
                // The exact share for this day, so the month's shares add up to the monthly amount.
                balance -= essentialMonthlySen * dayOfMonth / length - essentialMonthlySen * (dayOfMonth - 1) / length
            }
            days.append(Day(date: day, balanceSen: balance))
        }
        self.startBalanceSen = startBalanceSen
        self.bufferSen = bufferSen
        self.days = days
        self.events = events.sorted { $0.date < $1.date }
        assumesIncome = events.contains { $0.amountSen > 0 }
    }
}

enum CashForecastBuilder {
    /// Money the user holds now: every account except PayLater and credit cards.
    static func cashBalanceSen(accounts: [Account], transactions: [Transaction]) -> Int {
        accounts.filter { $0.provider != .paylater && $0.provider != .creditCard }
            .reduce(0) { $0 + Ledger.balanceSen(for: $1, transactions: transactions) }
    }

    /// Expected income and spending from records in the app, through `end`.
    static func events(today: Date, through end: Date, recurring: [RecurringTransaction],
                       subscriptions: [Subscription], payLater: PayLaterLedger,
                       calendar: Calendar = Ledger.calendar) -> [CashEvent] {
        let start = calendar.startOfDay(for: today)
        var events: [CashEvent] = []
        for item in recurring where item.isRunning && (item.type == .income || item.type == .expense) {
            var date = item.nextDueDate
            while date <= end {
                if date >= start {
                    let label = item.merchant ?? item.note ?? (item.type == .income ? "Income" : "Recurring expense")
                    events.append(CashEvent(date: date, amountSen: item.type == .income ? item.amountSen : -item.amountSen,
                                            label: label, kind: .confirmed))
                }
                date = item.nextDate(after: date)
            }
        }
        // A bill without a usual amount can't be counted.
        for subscription in subscriptions where subscription.amountSen > 0 {
            for date in subscription.billingDates(through: end) where date >= start {
                events.append(CashEvent(date: date, amountSen: -subscription.amountSen, label: subscription.name, kind: .confirmed))
            }
        }
        for line in payLater.lines where line.remainingSen > 0 && line.dueDate <= end {
            // Overdue amounts are still owed, so they count from today.
            events.append(CashEvent(date: max(line.dueDate, start), amountSen: -line.remainingSen,
                                    label: line.item, kind: line.isEstimate ? .estimated : .confirmed))
        }
        return events
    }
}
