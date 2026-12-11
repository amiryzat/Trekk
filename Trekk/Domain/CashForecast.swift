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
        for item in recurring where item.isActive && (item.type == .income || item.type == .expense) {
            var date = item.nextDueDate
            while date <= end {
                if date >= start {
                    let label = item.merchant ?? item.note ?? (item.type == .income ? "Income" : "Recurring expense")
                    events.append(CashEvent(date: date, amountSen: item.type == .income ? item.amountSen : -item.amountSen,
                                            label: label, kind: .confirmed))
                }
                guard let next = nextMonthlyDate(after: date, day: item.dayOfMonth, calendar: calendar), next > date else { break }
                date = next
            }
        }
        for subscription in subscriptions {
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

    static func nextMonthlyDate(after date: Date, day: Int, calendar: Calendar = Ledger.calendar) -> Date? {
        guard let month = calendar.dateInterval(of: .month, for: date)?.start,
              let next = calendar.date(byAdding: .month, value: 1, to: month),
              let days = calendar.range(of: .day, in: .month, for: next) else { return nil }
        return calendar.date(byAdding: .day, value: min(day, days.count) - 1, to: next)
    }
}

// MARK: - Affordability

enum AffordabilityVerdict: Equatable, Sendable {
    case affordableWithBuffer, tight, shortfallProjected, insufficientInformation

    var title: String {
        switch self {
        case .affordableWithBuffer: "Affordable with buffer"
        case .tight: "Tight"
        case .shortfallProjected: "Shortfall projected"
        case .insufficientInformation: "Insufficient information"
        }
    }
}

struct AffordabilityProposal: Equatable, Sendable {
    var priceSen = 0
    var provider: PayLaterProvider = .spaylater
    var tenure = 3
    /// Fees and tax shown at checkout. When set they replace the estimate.
    var checkoutFeesSen: Int?
    /// Rate for a custom provider, per month of tenure (150 = 1.5%).
    var customMonthlyRateBasisPoints = 0
    /// SPayLater 3-month plans at Shopee marketplace checkout can show 0% profit.
    var shopeeMarketplaceZeroProfit = false
    var firstDueDate = Date.now

    /// Fees: checkout figure when given, else the rule's estimate.
    var charges: (feeSen: Int, isEstimate: Bool) {
        if let checkoutFeesSen { return (checkoutFeesSen, false) }
        if let rule = PayLaterRule.latest(for: provider) {
            let free = rule.freeTenures.contains(tenure)
                || (provider == .spaylater && tenure == 3 && shopeeMarketplaceZeroProfit)
            let estimate = PayLaterMath.estimatedCharges(financedSen: priceSen, tenure: tenure,
                                                         monthlyRateBasisPoints: rule.monthlyRateBasisPoints,
                                                         taxBasisPoints: rule.taxBasisPoints, free: free)
            return (estimate.feeSen + estimate.taxSen, true)
        }
        let estimate = PayLaterMath.estimatedCharges(financedSen: priceSen, tenure: tenure,
                                                     monthlyRateBasisPoints: customMonthlyRateBasisPoints,
                                                     taxBasisPoints: 0, free: false)
        return (estimate.feeSen, true)
    }

    var schedule: [PayLaterInstalment] {
        PayLaterMath.schedule(total: priceSen + charges.feeSen, count: tenure, firstDue: firstDueDate)
    }
}

struct AffordabilityResult: Equatable, Sendable {
    let verdict: AffordabilityVerdict
    let schedule: [PayLaterInstalment]
    let extraCostSen: Int
    let feesAreEstimate: Bool
    let baseline: CashForecast
    let withProposal: CashForecast
    /// Each reason states the numbers behind the verdict.
    let reasons: [String]

    init(proposal: AffordabilityProposal, today: Date, cashBalanceSen: Int, hasCashAccount: Bool,
         existingEvents: [CashEvent], essentialMonthlySen: Int, bufferSen: Int, calendar: Calendar = Ledger.calendar) {
        let schedule = proposal.schedule
        let charges = proposal.charges
        self.schedule = schedule
        extraCostSen = charges.feeSen
        feesAreEstimate = charges.isEstimate

        // Look past the last instalment so a shortfall right after it still shows.
        let start = calendar.startOfDay(for: today)
        let last = schedule.map(\.dueDate).max() ?? start
        let span = (calendar.dateComponents([.day], from: start, to: last).day ?? 0) + 31
        let horizon = min(max(span, 90), 800)
        let end = calendar.date(byAdding: .day, value: horizon, to: start) ?? start
        let existing = existingEvents.filter { $0.date <= end }
        let added = schedule.map {
            CashEvent(date: $0.dueDate, amountSen: -$0.amountSen, label: "Proposed instalment \($0.number)",
                      kind: charges.isEstimate ? .estimated : .confirmed)
        }
        baseline = CashForecast(today: today, startBalanceSen: cashBalanceSen, events: existing,
                                essentialMonthlySen: essentialMonthlySen, bufferSen: bufferSen, horizonDays: horizon)
        withProposal = CashForecast(today: today, startBalanceSen: cashBalanceSen, events: existing + added,
                                    essentialMonthlySen: essentialMonthlySen, bufferSen: bufferSen, horizonDays: horizon)

        let lowest = withProposal.lowest
        var reasons: [String] = []
        let dateStyle = Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: calendar.timeZone)
        reasons.append("Cash now: \(Money.format(cashBalanceSen)) across bank, cash and e-wallet accounts. PayLater and credit limits are not counted as money you have.")
        reasons.append("Proposal: \(schedule.count) instalment\(schedule.count == 1 ? "" : "s") totalling \(Money.format(proposal.priceSen + charges.feeSen)), including \(Money.format(charges.feeSen)) in fees (\(charges.isEstimate ? "estimated" : "from checkout")).")
        if let lowest {
            reasons.append("Lowest projected balance: \(Money.format(lowest.balanceSen)) on \(lowest.date.formatted(dateStyle)), against a buffer of \(Money.format(bufferSen)).")
        }
        if let baseLow = baseline.lowest, let lowest {
            reasons.append("Without this purchase the lowest balance would be \(Money.format(baseLow.balanceSen)); the proposal lowers it by \(Money.format(baseLow.balanceSen - lowest.balanceSen)).")
        }
        if !withProposal.assumesIncome {
            reasons.append("No expected income is set up (More → Recurring), so the forecast assumes none arrives.")
        }
        if essentialMonthlySen > 0 {
            reasons.append("Essential spending of \(Money.format(essentialMonthlySen)) a month is spread evenly across each day.")
        } else {
            reasons.append("No essential spending is set, so day-to-day spending outside recurring items is not included.")
        }

        let minimum = lowest?.balanceSen ?? cashBalanceSen
        if proposal.priceSen <= 0 || schedule.isEmpty {
            verdict = .insufficientInformation
            reasons.insert("Enter a price and tenure to check.", at: 0)
        } else if !hasCashAccount {
            verdict = .insufficientInformation
            reasons.insert("Add a bank, cash or e-wallet account with its balance first.", at: 0)
        } else if minimum >= bufferSen {
            verdict = .affordableWithBuffer
        } else if !withProposal.assumesIncome {
            // Without known income, a dip below the buffer may just be missing payday data.
            verdict = .insufficientInformation
            reasons.insert("The balance falls below your buffer, but no income dates are known, so Trekk can't tell whether payday covers it.", at: 0)
        } else if minimum < 0 {
            verdict = .shortfallProjected
            if let first = withProposal.shortfalls.first {
                reasons.insert("Balance first goes below RM0.00 on \(first.formatted(dateStyle)).", at: 0)
            }
        } else {
            verdict = .tight
            if let first = withProposal.bufferBreaches.first {
                reasons.insert("Balance first drops below your buffer on \(first.formatted(dateStyle)).", at: 0)
            }
        }
        self.reasons = reasons
    }
}
