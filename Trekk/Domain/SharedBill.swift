import Foundation

// The same record keys and allocation order are used in SharedBill.kt and SharedBillType.kt.
enum BillMethod: String, CaseIterable, Codable, Sendable {
    case equal, uneven, items, percentage
    var title: String {
        switch self {
        case .equal: "Equally"
        case .uneven: "Amount"
        case .items: "By item"
        case .percentage: "Percentage"
        }
    }
}

enum BillChargeType: String, CaseIterable {
    case discount = "Discount", service = "Service charge", sst = "SST", tax = "Tax", delivery = "Delivery"
    case packaging = "Packaging", tip = "Tip", rounding = "Rounding", other = "Other"

    var allowsEitherDirection: Bool { self == .rounding || self == .other }
}

struct BillPerson: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    var isMe = false
    var amountSen = 0
    var basisPoints = 0
    /// Original contribution at the till. Repayments are separate records.
    var paidSen = 0
    var favourite = false
    /// Who it is in Paybacks (`Payee`). Nil on those from before build 255: then the name says it.
    var personID: UUID?
}

struct BillLine: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    var quantity = 1
    var unitSen = 0
    var discountSen = 0
    /// Keys are UUID strings so Codable writes objects, not alternating arrays.
    var weights: [String: Int] = [:]
    var byQuantity = false

    var amountSen: Int {
        guard quantity > 0, (0...Money.maxSen / quantity).contains(unitSen),
              (0...quantity * unitSen).contains(discountSen) else { return 0 }
        return quantity * unitSen - discountSen
    }
}

struct BillCharge: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name = ""
    /// Signed. A nonzero rate (hundredths of a percent) replaces this amount.
    var amountSen = 0
    var basisPoints = 0
    var included = false
    var equal = false
    var people: [UUID] = []
    var lines: [UUID] = []
    var manual: [String: Int] = [:]
}

/// Each repayment syncs separately, so offline additions on two phones survive a merge.
struct BillPayment: SyncedItem {
    static let kind = "billPayment"
    var id = UUID()
    var billID: UUID
    var from: UUID
    var to: UUID
    var amountSen: Int
    var date = Date()
    var transactionID: UUID?
    var linked = false
}

struct BillDue: Equatable, Identifiable, Sendable {
    var from: UUID
    var to: UUID
    var amountSen: Int
    var id: String { from.uuidString + to.uuidString }
}

struct BillResult: Equatable, Sendable {
    var shares: [UUID: Int]
    var net: [UUID: Int]
    var dues: [BillDue]
    var breakdown: [UUID: [ReceiptLine]]
}

struct SharedBill: SyncedItem, Subcategorised {
    static let kind = "sharedBill"
    var id = UUID()
    var title = ""
    var merchant = ""
    var date = Date()
    var totalSen = 0
    var method = BillMethod.equal
    var people: [BillPerson] = []
    var lines: [BillLine] = []
    var charges: [BillCharge] = []
    var payments: [BillPayment] = []
    var accountID: UUID?
    var categoryID: UUID?
    var detail: String?
    var subcategoryID: UUID?
    var expenseID: UUID?
    var linked = false
    var receipt = ""

    private enum CodingKeys: CodingKey {
        case id, title, merchant, date, totalSen, method, people, lines, charges, accountID, categoryID, detail, subcategoryID, expenseID, linked, receipt
    }

    var me: BillPerson? { people.first(where: \.isMe) }
    func name(_ id: UUID) -> String {
        guard let i = people.firstIndex(where: { $0.id == id }) else { return "Unknown" }
        let name = people[i].name.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = people.indices.filter { people[$0].name.trimmingCharacters(in: .whitespacesAndNewlines) == name }
        return matches.count > 1 ? "\(name) (\(matches.prefix { $0 < i }.count + 1))" : name
    }

    var receiptTotal: Int? { try? itemAmounts(partial: true).total }
    var linesSen: Int { receiptTotal ?? 0 }

    /// The last column holds unassigned value during editing. It is never payable by anybody.
    private func itemAmounts(partial: Bool) throws -> (total: Int, details: [[ReceiptLine]]) {
        var details = Array(repeating: [ReceiptLine](), count: people.count)
        let keys = Set(people.map { $0.id.uuidString })
        let lineIDs = Set(lines.map(\.id))
        guard lineIDs.count == lines.count, Set(charges.map(\.id)).count == charges.count else {
            throw PeopleProblem("An item or charge appears twice.")
        }
        var bases = [[Int]]()
        var total = 0
        for line in lines {
            guard line.quantity > 0, (0...Money.maxSen / line.quantity).contains(line.unitSen),
                  (0...line.quantity * line.unitSen).contains(line.discountSen),
                  line.weights.values.allSatisfy({ (0...Money.maxSen).contains($0) }) else {
                throw PeopleProblem("Check the quantity, price and discount for \(line.name).")
            }
            if !partial, line.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw PeopleProblem("Give each item a name.")
            }
            var weights = people.map { line.weights[$0.id.uuidString] ?? 0 }
            let assigned = weights.reduce(0, +)
            let missing = line.byQuantity ? line.quantity - assigned : (assigned == 0 ? 1 : 0)
            if !partial && method == .items {
                guard keys.isSuperset(of: line.weights.keys), missing == 0 else {
                    let message = assigned == 0 ? "Assign \(line.name) to at least one person."
                        : missing < 0 ? "Reduce the quantity assigned for \(line.name)." : "Finish assigning \(line.name)."
                    throw PeopleProblem(message)
                }
            }
            weights.append(max(0, missing))
            let gross = BillSplit.allocate(line.quantity * line.unitSen, weights)
            let discounts = BillSplit.allocate(line.discountSen, gross)
            bases.append(zip(gross, discounts).map(-))
            for i in people.indices where weights[i] > 0 {
                let quantity = line.byQuantity ? weights[i] : (weights[i] == assigned ? line.quantity : nil)
                details[i].append(ReceiptLine(name: line.name, amountSen: gross[i], quantity: quantity))
                if discounts[i] > 0 { details[i].append(ReceiptLine(name: "Discount · " + line.name, amountSen: -discounts[i])) }
            }
            total += line.amountSen
            guard total <= Money.maxSen else { throw PeopleProblem("Amount is too large.") }
        }

        for charge in charges {
            guard (-Money.maxSen...Money.maxSen).contains(charge.amountSen),
                  (-Money.maxSen...Money.maxSen).contains(charge.basisPoints),
                  charge.manual.values.allSatisfy({ (0...Money.maxSen).contains($0) }) else {
                throw PeopleProblem("Check the amount for \(charge.name).")
            }
            let selected = Set(charge.people)
            let eligible = Set(charge.lines)
            if !partial {
                guard keys.isSuperset(of: charge.manual.keys), selected.isSubset(of: people.map(\.id)), eligible.isSubset(of: lineIDs)
                else { throw PeopleProblem("Check who shares \(charge.name).") }
            }
            if charge.included { continue }
            let rows = lines.indices.filter { eligible.isEmpty || eligible.contains(lines[$0].id) }
            let columns = (0...people.count).filter { selected.isEmpty || ($0 < people.count && selected.contains(people[$0].id)) }
            var weights = Array(repeating: 0, count: people.count + 1)
            for i in columns { weights[i] = rows.reduce(0) { $0 + bases[$1][i] } }
            let rate = charge.basisPoints
            let amount = rate == 0 ? charge.amountSen : (rate < 0 ? -1 : 1) * ((abs(rate) * weights.reduce(0, +) + 5_000) / 10_000)
            guard abs(amount) <= Money.maxSen else { throw PeopleProblem("Amount is too large.") }
            total += amount
            guard (0...Money.maxSen).contains(total) else { throw PeopleProblem("Check the amount for \(charge.name).") }
            let parts: [Int]
            if !charge.manual.isEmpty {
                parts = people.map { charge.manual[$0.id.uuidString] ?? 0 } + [0]
                if !partial, parts.reduce(0, +) != abs(amount) || parts.indices.contains(where: { parts[$0] > 0 && !columns.contains($0) }) {
                    throw PeopleProblem("The amounts for \(charge.name) must add up to \(Money.format(abs(amount))).")
                }
            } else {
                if charge.equal {
                    for i in columns where i < people.count { weights[i] = 1 }
                    weights[people.count] = 0
                }
                parts = BillSplit.allocate(abs(amount), weights)
                if !partial, parts.reduce(0, +) != abs(amount) { throw PeopleProblem("Choose who shares \(charge.name).") }
            }
            for i in parts.indices where parts[i] > 0 {
                if i < people.count {
                    details[i].append(ReceiptLine(name: charge.name, amountSen: amount < 0 ? -parts[i] : parts[i]))
                }
                // Rates apply to the eligible goods remaining after earlier discounts, never to tax or tips.
                if amount < 0 {
                    let available = rows.map { bases[$0][i] }
                    if !partial, parts[i] > available.reduce(0, +) { throw PeopleProblem("The discount exceeds eligible items.") }
                    let reductions = BillSplit.allocate(min(parts[i], available.reduce(0, +)), available)
                    for (row, reduction) in zip(rows, reductions) { bases[row][i] -= reduction }
                }
            }
        }
        return (total, details)
    }

    /// The editor may request an incomplete preview. Only a strict result is safe to post.
    func calculate(partial: Bool = false) throws -> BillResult {
        let ids = people.map(\.id)
        guard Set(ids).count == ids.count else { throw PeopleProblem("A participant appears twice.") }
        guard (0...Money.maxSen).contains(totalSen), people.allSatisfy({
            (0...Money.maxSen).contains($0.paidSen) &&
            (method != .uneven || (0...Money.maxSen).contains($0.amountSen)) &&
            (method != .percentage || (0...10_000).contains($0.basisPoints))
        }) else { throw PeopleProblem("Check the amounts and percentages.") }
        let paid = people.map(\.paidSen).reduce(0, +)
        if !partial {
            guard people.count >= 2, people.filter(\.isMe).count == 1 else { throw PeopleProblem("Include yourself and at least one other person.") }
            guard people.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw PeopleProblem("Enter a name for each person.")
            }
            guard totalSen > 0 else { throw PeopleProblem("Enter the total.") }
            guard paid == totalSen else { throw PeopleProblem("Contributions must add up to \(Money.format(totalSen)).") }
        }
        var breakdown = [UUID: [ReceiptLine]]()
        var itemShares = [Int]()
        if method == .items {
            if !partial, lines.isEmpty { throw PeopleProblem("Add at least one item.") }
            let (total, details) = try itemAmounts(partial: partial)
            if !partial, total != totalSen {
                throw PeopleProblem("Your receipt totals \(Money.format(total)), but the bill is \(Money.format(totalSen)). Check the item prices and adjustments.")
            }
            breakdown = Dictionary(uniqueKeysWithValues: zip(ids, details))
            itemShares = details.map { $0.reduce(0) { $0 + $1.amountSen } }
        }
        let amounts: [Int]
        switch method {
        case .equal: amounts = BillSplit.allocate(totalSen, people.map { _ in 1 })
        case .uneven: amounts = people.map(\.amountSen)
        case .percentage:
            let points = people.map(\.basisPoints)
            let sum = points.reduce(0, +)
            if !partial, sum != 10_000 { throw PeopleProblem("Percentages must add up to 100%.") }
            amounts = sum == 10_000 ? BillSplit.allocate(totalSen, points) : points.map { (totalSen * $0 + 5_000) / 10_000 }
        case .items: amounts = itemShares
        }
        let sum = amounts.reduce(0, +)
        if !partial, sum != totalSen || amounts.contains(where: { $0 < 0 }) {
            throw PeopleProblem("Shares must be zero or more and add up to \(Money.format(totalSen)).")
        }
        let shares = Dictionary(uniqueKeysWithValues: zip(ids, amounts))
        var net = Dictionary(uniqueKeysWithValues: zip(ids, zip(people, amounts).map { $0.paidSen - $1 }))
        var seen = Set<UUID>()
        var transactions = Set([expenseID].compactMap { $0 })
        for payment in payments {
            guard seen.insert(payment.id).inserted, payment.billID == id, payment.from != payment.to,
                  net[payment.from] != nil, net[payment.to] != nil, (1...Money.maxSen).contains(payment.amountSen),
                  payment.transactionID.map({ transactions.insert($0).inserted }) ?? true else {
                throw PeopleProblem("Check recorded repayments before changing participants.")
            }
            net[payment.from, default: 0] += payment.amountSen
            net[payment.to, default: 0] -= payment.amountSen
        }
        var dues = [BillDue]()
        if sum == totalSen, paid == totalSen {
            // Clear exact pairs first, then the largest balances. Ties keep participant order on both phones.
            var open = net
            while let from = ids.min(by: { open[$0]! < open[$1]! }), open[from]! < 0 {
                let debt = -open[from]!
                let exact = ids.first { open[$0] == debt }
                guard let to = exact ?? ids.min(by: { open[$0]! > open[$1]! }), open[to]! > 0 else {
                    throw PeopleProblem("Check the repayment amounts.")
                }
                let amount = min(debt, open[to]!)
                dues.append(BillDue(from: from, to: to, amountSen: amount))
                open[from]! += amount
                open[to]! -= amount
            }
        }
        return BillResult(shares: shares, net: net, dues: dues, breakdown: breakdown)
    }

    /// `dues`: what Paybacks says is still to pay.
    func shareText(summary: Bool = false, person: UUID? = nil, dues open: [BillDue]? = nil) -> String {
        guard let result = try? calculate(), person.map({ result.shares[$0] != nil }) ?? true else { return "" }
        let heading = title.isEmpty ? (merchant.isEmpty ? "Shared bill" : merchant) : title
        var text = [heading]
        if !merchant.isEmpty, merchant != heading { text.append(merchant) }
        text.append("Total: " + Money.format(totalSen))
        let paid = people.filter { $0.paidSen > 0 }
        text.append("Paid by: " + paid.map { name($0.id) + (paid.count > 1 ? " " + Money.format($0.paidSen) : "") }.joined(separator: ", "))
        for p in people where person == nil || person == p.id {
            text.append("\n\(name(p.id)) — \(Money.format(result.shares[p.id] ?? 0))")
            if !summary {
                for row in result.breakdown[p.id] ?? [] {
                    let count = (row.quantity ?? 0) > 1 ? " ×\(row.quantity ?? 1)" : ""
                    text.append("• \(row.name)\(count)  \(Money.format(row.amountSen))")
                }
            }
        }
        let dues = (open ?? result.dues).filter { person == nil || $0.from == person || $0.to == person }
        text.append(dues.isEmpty ? (person == nil ? "\nEveryone settled" : "\nShare settled") : "\nStill to pay")
        for due in dues { text.append("\(name(due.from)) → \(name(due.to)): \(Money.format(due.amountSen))") }
        text.append("\nSplit with Trekk")
        return text.joined(separator: "\n")
    }
}
