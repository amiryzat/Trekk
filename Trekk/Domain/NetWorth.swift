import Foundation

// Ported to Android in `domain/NetWorth.kt`; change both, words included.

struct AssetValue: Codable, Equatable, Sendable {
    /// Start of the day, Kuala Lumpur time.
    var date: Date
    var amountSen: Int
}

/// Something the user owns or owes that no account holds, such as a car or a home loan. Its value is set by hand.
struct Asset: SyncedItem {
    static let kind = "asset"

    var id = UUID()
    var name = ""
    var isDebt = false
    /// Oldest first, one a day.
    var values: [AssetValue] = []
    var note: String?

    /// The value set last before `end`. Nil when there was none yet.
    func valueSen(before end: Date) -> Int? { values.last { $0.date < end }?.amountSen }

    mutating func set(_ sen: Int, on day: Date) {
        let day = Ledger.calendar.startOfDay(for: day)
        values.removeAll { $0.date == day }
        values.append(AssetValue(date: day, amountSen: sen))
        values.sort { $0.date < $1.date }
    }
}

struct NetWorth: Equatable, Sendable {
    struct Line: Identifiable, Equatable, Sendable {
        let id: UUID
        let name: String
        /// Never negative: the list it is in says whether it is owned or owed.
        let sen: Int
        var isAsset = false
    }
    struct Point: Identifiable, Equatable, Sendable {
        /// The last day of a month, or today.
        let day: Date
        let sen: Int
        var id: Date { day }
    }

    let own: [Line]
    let owe: [Line]
    /// Accounts the user doesn't count, with their balance.
    let leftOut: [Line]
    let points: [Point]

    var ownSen: Int { own.reduce(0) { $0 + $1.sen } }
    var oweSen: Int { owe.reduce(0) { $0 + $1.sen } }
    var totalSen: Int { ownSen - oweSen }

    static let monthsShown = 24

    /// `payLaterIDs`: accounts whose balance is what their plans still owe, as on Home.
    init(accounts: [Account], transactions: [Transaction], purchases: [PayLaterPurchase], payments: [PayLaterPayment],
         payLaterIDs: Set<UUID>, assets: [Asset], debts: [Debt] = [], today: Date) {
        let calendar = Ledger.calendar
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        let counted = accounts.filter { $0.extra.leftOutOfNetWorth != true }
        let debt = PayLaterLedger(purchases: purchases, payments: payments)
        func balance(_ account: Account) -> Int {
            payLaterIDs.contains(account.id) ? (debt.creditSen[account.id] ?? 0) - debt.outstandingSen(for: account.id)
                : Ledger.balanceSen(for: account, transactions: transactions)
        }
        var own: [Line] = [], owe: [Line] = []
        for account in counted {
            let sen = balance(account)
            if sen < 0 { owe.append(Line(id: account.id, name: account.name, sen: -sen)) } else { own.append(Line(id: account.id, name: account.name, sen: sen)) }
        }
        for asset in assets {
            let line = Line(id: asset.id, name: asset.name, sen: asset.valueSen(before: tomorrow) ?? 0, isAsset: true)
            if asset.isDebt { owe.append(line) } else { own.append(line) }
        }
        // Money between people, from Who Owes Who.
        let people = DebtLedger(debts, transactions: transactions)
        if people.lentSen > 0 { own.append(Line(id: UUID(stable: "networth|lent"), name: "Lent to people", sen: people.lentSen)) }
        if people.borrowedSen > 0 { owe.append(Line(id: UUID(stable: "networth|borrowed"), name: "Borrowed from people", sen: people.borrowedSen)) }
        for (id, amount) in Self.sharedBalances(transactions) where amount != 0 {
            let line = Line(id: id, name: amount > 0 ? "Bill split receivable" : "Bill split payable", sen: abs(amount))
            if amount > 0 { own.append(line) } else { owe.append(line) }
        }
        func sorted(_ lines: [Line]) -> [Line] { lines.sorted { ($1.sen, $0.name, $0.id.uuidString) < ($0.sen, $1.name, $1.id.uuidString) } }
        self.own = sorted(own)
        self.owe = sorted(owe)
        leftOut = sorted(accounts.filter { $0.extra.leftOutOfNetWorth == true }.map { Line(id: $0.id, name: $0.name, sen: balance($0)) })

        // Back from last month for as long as everything counted is known.
        var points = [Point(day: calendar.startOfDay(for: today), sen: own.reduce(0) { $0 + $1.sen } - owe.reduce(0) { $0 + $1.sen })]
        let first = (transactions.filter { $0.status == .confirmed }.compactMap(\.occurredAt) + purchases.map(\.purchaseDate) + assets.flatMap { $0.values.map(\.date) }
            + debts.map(\.date)).min()
        var month = ReportPeriod(.month, containing: today).moved(by: -1)
        while let first, month.end > first, points.count <= Self.monthsShown {
            guard let sen = Self.totalSen(before: month.end, accounts: counted, transactions: transactions, purchases: purchases, payments: payments,
                                          payLaterIDs: payLaterIDs, assets: assets, debts: debts) else { break }
            points.append(Point(day: month.lastDay, sen: sen))
            month = month.moved(by: -1)
        }
        self.points = points.reversed()
    }

    /// Positive while we are owed money. A repayment changes cash and the claim by opposite amounts.
    static func sharedBalances(_ rows: [Transaction], before end: Date = .distantFuture) -> [UUID: Int] {
        var claims: [UUID: Int] = [:]
        for t in rows where t.status == .confirmed && (t.occurredAt ?? .distantFuture) < end {
            guard let id = t.extra.groupID else { continue }
            claims[id, default: 0] += t.cashOutSen - t.cashInSen - t.spendingSen
        }
        return claims
    }

    private static func totalSen(before end: Date, accounts: [Account], transactions: [Transaction], purchases: [PayLaterPurchase],
                                 payments: [PayLaterPayment], payLaterIDs: Set<UUID>, assets: [Asset], debts: [Debt]) -> Int? {
        let people = Self.people(debts, transactions, before: end)
        var total = people.lentSen - people.borrowedSen + sharedBalances(transactions, before: end).values.reduce(0, +)
        let debt = PayLaterLedger(purchases: purchases.compactMap { $0.asOf(end) }, payments: payments.filter { $0.date < end })
        for account in accounts {
            if payLaterIDs.contains(account.id) { total += (debt.creditSen[account.id] ?? 0) - debt.outstandingSen(for: account.id) }
            else if let sen = balanceSen(account, before: end, transactions: transactions) { total += sen }
            else { return nil }
        }
        for asset in assets where !asset.values.isEmpty {
            guard let sen = asset.valueSen(before: end) else { return nil }
            total += asset.isDebt ? -sen : sen
        }
        return total
    }

    /// Who owed whom just before `end`. A loan starts on the day of its row, when it has one.
    private static func people(_ debts: [Debt], _ transactions: [Transaction], before end: Date) -> DebtLedger {
        let all = DebtLedger(debts, transactions: transactions)
        let started = debts.filter { all.history([$0]).contains { !$0.isPayment && $0.date < end } }.map { debt in
            var debt = debt
            debt.payments = debt.payments?.filter { $0.date < end }
            return debt
        }
        return DebtLedger(started, transactions: transactions.filter { ($0.occurredAt ?? .distantFuture) < end })
    }

    /// The balance just before `end`, or nil when it can't be known. A balance the user set says nothing about the time
    /// before it, and neither does the amount a new account started with.
    static func balanceSen(_ account: Account, before end: Date, transactions: [Transaction]) -> Int? {
        if let set = account.balanceBaselineAt { if set >= end { return nil } }
        else if account.startingBalanceSen != 0, account.createdAt >= end { return nil }
        return Ledger.balanceSen(for: account, transactions: transactions.filter { ($0.occurredAt ?? .distantFuture) < end })
    }
}

private extension PayLaterPurchase {
    /// The plan as it stood just before `end`. Instalments paid outside Trekk count from their due date.
    func asOf(_ end: Date) -> PayLaterPurchase? {
        guard purchaseDate < end else { return nil }
        var plan = self
        let due = Set(schedule.filter { $0.dueDate < end }.map(\.number))
        plan.adjustments = adjustments.filter { $0.date < end }
        plan.paidBeforeCount = min(paidBeforeCount, due.count)
        plan.reminderPaidNumbers = reminderPaidNumbers.filter(due.contains)
        return plan
    }
}
