import Foundation

// A lender takes one amount for everything that is due: TikTok never says what each item cost. So the bank's row stays the
// only transaction, and it says itself which instalments it paid. Ported to Android in `domain/PlanPayments.kt`; change both.

/// One instalment that a payment covered, with its share of the amount.
struct PlanPart: Codable, Equatable, Sendable {
    var purchaseID: UUID
    var instalment: Int
    var amountSen: Int
}

extension Transaction {
    var planParts: [PlanPart] { extra.plans ?? [] }
    /// It pays a plan: one by itself, or several instalments at once.
    var paysPlan: Bool { payLaterPurchaseID != nil || !planParts.isEmpty }
    func pays(_ plan: UUID) -> Bool { payLaterPurchaseID == plan || planParts.contains { $0.purchaseID == plan } }
    /// What a plan's own page shows: only the part of a shared payment that was for it.
    func sen(for plan: UUID) -> Int? { planParts.isEmpty ? amountSen : planParts.filter { $0.purchaseID == plan }.reduce(0) { $0 + $1.amountSen } }
    /// What no instalment has taken yet.
    var freeSen: Int { (amountSen ?? 0) - planParts.reduce(0) { $0 + $1.amountSen } }
}

extension PayLaterProvider {
    /// How a bank may write it. Another lender has no name Trekk could know.
    private var names: [String] {
        switch self {
        case .spaylater: ["shopee", "spaylater"]
        case .tiktok: ["tiktok"]
        case .atome: ["atome"]
        case .grab: ["grab"]
        case .lazada: ["lazada"]
        case .boost: ["boost"]
        case .custom: []
        }
    }

    func isNamed(in text: String?) -> Bool {
        guard let text else { return false }
        let words = CategoryRules.normalizedName(text).split(separator: " ")
        let joined = words.joined()
        return names.contains { name in joined.hasPrefix(name) || words.contains { $0.hasPrefix(name) } }
    }
}

enum PlanPayments {
    struct Match: Equatable, Sendable {
        let payment: UUID
        let parts: [PlanPart]
        /// Expenses that ticking these instalments recorded. The payment takes their place, or the money counts twice.
        let replaced: [UUID]
    }

    private static let week: TimeInterval = 7 * 86_400

    /// Payments a bank reported that are exactly what a lender was owed. The lender's name and the amount to the sen are the
    /// proof, so nobody confirms it; anything less is only offered when an instalment is ticked (`offers`). A payment the
    /// user took an instalment away from, or said is another one, has a list already and is left alone.
    static func find(_ transactions: [Transaction], purchases: [PayLaterPurchase], accounts: [PayLaterAccount]) -> [Match] {
        // Nothing paid before this could be for any plan, and most payments are older.
        guard let firstDue = purchases.flatMap(\.schedule).map(\.dueDate).min() else { return [] }
        let since = firstDue.addingTimeInterval(-36 * 86_400)
        let refunded = Set(transactions.compactMap(\.linkedTransactionID))
        var rows = transactions.filter { $0.status == .confirmed && ($0.paysPlan || $0.type == .transfer) }
        let payments = transactions.filter {
            isLoose($0) && $0.extra.plans == nil && $0.payLaterPurchaseID == nil && $0.extra.leftOut != true
                && $0.source != .manual && $0.source != .receipt && ($0.occurredAt ?? .distantPast) >= since
        }.sorted { ($0.occurredAt ?? .distantPast, $0.id.uuidString) < ($1.occurredAt ?? .distantPast, $1.id.uuidString) }
        var result: [Match] = []
        for payment in payments {
            let found = accounts.filter { $0.provider.isNamed(in: payment.detectedName) }.compactMap { account in
                match(payment, account.id, plans: purchases.filter { $0.accountID == account.id }, rows: rows, refunded: refunded)
            }
            guard found.count == 1, let match = found.first else { continue }
            rows.removeAll { match.replaced.contains($0.id) }
            rows.append(link(payment, match.parts, purchases))
            result.append(match)
        }
        return result
    }

    private static func match(_ payment: Transaction, _ account: UUID, plans: [PayLaterPurchase], rows: [Transaction], refunded: Set<UUID>) -> Match? {
        guard !plans.isEmpty, let sen = payment.amountSen, let date = payment.occurredAt else { return nil }
        let day = Ledger.calendar.startOfDay(for: date)
        // Paying next month's bill early is usual, paying the one after it isn't.
        let last = day.addingTimeInterval(35 * 86_400), first = day.addingTimeInterval(-35 * 86_400)
        func unpaid(_ rows: [Transaction]) -> [[PayLaterLine]] {
            PayLaterLedger(purchases: plans, payments: PayLaterLedger.payments(from: rows, purchases: plans, accountIDs: [account]))
                .bills.map { $0.lines.filter { $0.remainingSen > 0 } }.filter { !$0.isEmpty && $0[0].dueDate <= last }
        }
        func fits(_ lines: [PayLaterLine]) -> Bool { lines.reduce(0) { $0 + $1.remainingSen } == sen }
        func upTo(_ bills: [[PayLaterLine]]) -> [[PayLaterLine]] { bills.indices.map { Array(bills[...$0].joined()) } }
        func parts(_ lines: [PayLaterLine]) -> [PlanPart] { lines.map { PlanPart(purchaseID: $0.purchaseID, instalment: $0.number, amountSen: $0.remainingSen) } }

        // What is overdue is paid first.
        let open = unpaid(rows)
        if let oldest = open.first?.first, oldest.dueDate <= day, let lines = upTo(open).first(where: fits) {
            return Match(payment: payment.id, parts: parts(lines), replaced: [])
        }
        // Then the bill closest to the payment, also when it was ticked before the bank's alert came.
        let ids = Set(plans.map(\.id))
        let ticked = rows.filter { row in
            isTick(row) && row.payLaterPurchaseID.map(ids.contains) == true && row.accountID == payment.accountID
                && row.occurredAt.map { abs($0.timeIntervalSince(date)) <= week } == true && !refunded.contains(row.id)
        }
        let tickedIDs = Set(ticked.map(\.id))
        let bills = ticked.isEmpty ? open : unpaid(rows.filter { !tickedIDs.contains($0.id) })
        let near = bills.filter { $0[0].dueDate >= first }
        // Some lenders take each due date of a month by itself.
        let dates = Dictionary(grouping: near.joined(), by: \.dueDate).values.map { $0 }
        func gap(_ lines: [PayLaterLine]) -> TimeInterval { abs(lines[0].dueDate.timeIntervalSince(day)) }
        let closest = (near + dates).sorted { (gap($0), $0[0].dueDate, -$0.count) < (gap($1), $1[0].dueDate, -$1.count) }
        for lines in closest + upTo(bills) where fits(lines) {
            if let replaced = replaced(by: lines, among: ticked) { return Match(payment: payment.id, parts: parts(lines), replaced: replaced) }
        }
        return nil
    }

    /// The recorded expenses that these instalments make superfluous. Nil when one of them paid something else too.
    private static func replaced(by lines: [PayLaterLine], among ticked: [Transaction]) -> [UUID]? {
        var all: [UUID] = []
        for (plan, mine) in Dictionary(grouping: lines, by: \.purchaseID) {
            let rows = ticked.filter { $0.payLaterPurchaseID == plan }
            let aimed = rows.filter { row in mine.contains { $0.number == row.payLaterInstalment } }
            let whole = rows.filter { $0.payLaterInstalment == nil }
            let paid = (aimed + whole).reduce(0) { $0 + ($1.amountSen ?? 0) }, owed = mine.reduce(0) { $0 + $1.remainingSen }
            guard paid <= owed, whole.isEmpty || paid == owed else { return nil }
            all += (aimed + whole).map(\.id)
        }
        return all.sorted { $0.uuidString < $1.uuidString }
    }

    /// An ordinary expense that isn't tied to anything but, at most, instalments.
    private static func isLoose(_ t: Transaction) -> Bool {
        t.status == .confirmed && t.type == .expense && t.accountID != nil && t.subscriptionPayment == nil
            && t.extra.debtID == nil && t.extra.groupID == nil && t.extra.splitID == nil
    }

    /// Recorded by Trekk for a tick or a payment in Bills & Debt, with nothing of the user's hanging on it.
    private static func isTick(_ t: Transaction) -> Bool {
        isLoose(t) && t.payLaterPurchaseID != nil && t.source == .manual && t.extra.matchedPayment == nil
            && t.extra.detected == nil && t.extra.items == nil && t.rawNotificationText == nil
    }

    /// The payment with these instalments added to it.
    static func link(_ payment: Transaction, _ parts: [PlanPart], _ purchases: [PayLaterPurchase]) -> Transaction {
        var t = payment
        if parts.count == 1, t.planParts.isEmpty, t.amountSen == parts[0].amountSen {
            t.payLaterPurchaseID = parts[0].purchaseID
            t.extra.matchedPayment = parts[0].instalment
            t.extra.plans = nil
        } else {
            var all = t.planParts
            for part in parts {
                if let index = all.firstIndex(where: { $0.purchaseID == part.purchaseID && $0.instalment == part.instalment }) { all[index].amountSen += part.amountSen }
                else { all.append(part) }
            }
            t.extra.plans = all
        }
        // One row has one category: that of the plan that took the most, unless the user chose one.
        guard t.categoryID == nil || t.categoryIsAutomatic == true else { return t }
        let shares = Dictionary(grouping: t.planParts + (t.planParts.isEmpty ? parts : []), by: \.purchaseID).mapValues { $0.reduce(0) { $0 + $1.amountSen } }
        let largest = purchases.filter { shares[$0.id] != nil && $0.categoryID != nil }
            .max { (shares[$0.id]!, $1.id.uuidString) < (shares[$1.id]!, $0.id.uuidString) }
        if let largest {
            t.categoryID = largest.categoryID
            t.extra.take(largest.pick)
            t.categoryIsAutomatic = true
        }
        return t
    }

    /// What the user is told about instalments Trekk ticked by itself: which payment, and what it covered.
    static func report(_ payments: [Transaction], _ purchases: [PayLaterPurchase]) -> String {
        payments.map { payment in
            let parts = payment.planParts.isEmpty
                ? payment.payLaterPurchaseID.map { [PlanPart(purchaseID: $0, instalment: payment.extra.matchedPayment ?? 1, amountSen: payment.amountSen ?? 0)] } ?? []
                : payment.planParts
            var lines = parts.prefix(8).map { part in
                let plan = purchases.first { $0.id == part.purchaseID }
                return "\(plan?.title ?? "Instalment") (\(part.instalment) of \(plan?.schedule.count ?? part.instalment)): \(Money.format(part.amountSen))"
            }
            if parts.count > 8 { lines.append("and \(parts.count - 8) more") }
            return (["Your \(Money.format(payment.amountSen ?? 0)) payment\(payment.merchant.map { " to \($0)" } ?? "") paid:"] + lines).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    /// Payments to the lender around that day that may include this one. Closest first.
    static func offers(_ amountSen: Int, provider: PayLaterProvider, from accountID: UUID, on date: Date, in transactions: [Transaction]) -> [Transaction] {
        func gap(_ t: Transaction) -> TimeInterval { t.occurredAt.map { abs($0.timeIntervalSince(date)) } ?? .infinity }
        return transactions.filter {
            isLoose($0) && $0.payLaterPurchaseID == nil && $0.accountID == accountID && gap($0) <= week
                && $0.freeSen >= amountSen && provider.isNamed(in: $0.detectedName)
        }.sorted { (gap($0), $0.id.uuidString) < (gap($1), $1.id.uuidString) }
    }

    /// The instalments an amount covers, oldest first. What is over stays with the last one. `lines` are the lender's, by due date.
    static func parts(_ amountSen: Int, purchaseID: UUID?, instalment: Int?, lines: [PayLaterLine]) -> [PlanPart] {
        if let purchaseID, let instalment { return [PlanPart(purchaseID: purchaseID, instalment: instalment, amountSen: amountSen)] }
        var left = amountSen, parts: [PlanPart] = []
        for line in lines where left > 0 && line.remainingSen > 0 && (purchaseID == nil || line.purchaseID == purchaseID) {
            let take = min(left, line.remainingSen)
            parts.append(PlanPart(purchaseID: line.purchaseID, instalment: line.number, amountSen: take))
            left -= take
        }
        if left > 0, !parts.isEmpty { parts[parts.count - 1].amountSen += left }
        return parts
    }
}

// MARK: Identical orders

extension PayLaterPurchase {
    /// How many of the same order this plan stands for. Its amounts are for all of them.
    var quantity: Int { max(extra.quantity ?? 1, 1) }
    /// In front, so that a long name that is cut still says it.
    var title: String { quantity > 1 ? "\(quantity)× \(item)" : item }

    /// The lender bills each order by itself, so each instalment is multiplied: sharing out the doubled total would be a sen off.
    func times(_ count: Int) -> PayLaterPurchase {
        var plan = mapped { $0 * count }
        plan.extra.quantity = count > 1 ? count : nil
        return plan
    }

    /// The plan of one order, as it is typed in.
    var single: PayLaterPurchase {
        let count = quantity
        let amounts = [originalPriceSen, discountSen, downPaymentSen, feesSen, taxSen] + schedule.map(\.amountSen)
        var plan = count > 1 && amounts.allSatisfy { $0 % count == 0 } ? mapped { $0 / count } : self
        plan.extra.quantity = nil
        return plan
    }

    private func mapped(_ change: (Int) -> Int) -> PayLaterPurchase {
        var plan = self
        plan.originalPriceSen = change(originalPriceSen)
        plan.discountSen = change(discountSen)
        plan.downPaymentSen = change(downPaymentSen)
        plan.feesSen = change(feesSen)
        plan.taxSen = change(taxSen)
        plan.schedule = schedule.map { var line = $0; line.amountSen = change($0.amountSen); return line }
        return plan
    }
}
