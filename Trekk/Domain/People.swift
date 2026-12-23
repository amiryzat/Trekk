import Foundation

// Money between people: what was lent and borrowed, and shared bills.
// Ported to Android in `domain/People.kt`; change both.

/// Why a change to a debt or a split can't be made, in the app's words.
struct PeopleProblem: Error, Equatable {
    var message: String
    init(_ message: String) { self.message = message }

    static let debtRow = PeopleProblem("This belongs to Who Owes Who, so its type can't change. Edit the debt there.")
    static let refundRow = PeopleProblem("This is a friend's share from Bill Split, so its type can't change. Untick them there instead.")
    static let paidBack = PeopleProblem("Someone has already paid you back for this. Untick them in Bill Split first.")
    static let stillPaid = PeopleProblem("Someone you removed has already paid you back. Untick them in Bill Split first.")
}

// MARK: - Who Owes Who

struct Debt: SyncedItem {
    static let kind = "debt"

    enum Direction: String, Codable, CaseIterable, Sendable {
        case lent, borrowed
        var title: String { self == .lent ? "Lent" : "Borrowed" }
        /// The type of the row that lent or borrowed it, and of the rows that pay it back. They also tell the two apart.
        var start: TransactionType { self == .lent ? .expense : .income }
        var back: TransactionType { self == .lent ? .income : .expense }
    }

    /// Paid back without an account in Trekk.
    struct Payment: Codable, Identifiable, Equatable, Sendable {
        var id = UUID()
        var amountSen: Int
        var date: Date
    }

    var id = UUID()
    var person: String
    var direction: Direction
    /// Only used while no transaction says what was lent or borrowed. See `DebtLedger.totalSen`.
    var amountSen: Int
    var date: Date
    var dueDate: Date?
    var note: String?
    var payments: [Payment]?
}

/// What is still owed, always worked out from the rows, so editing or deleting one is enough.
/// Rows are told apart by type. A debt whose own row was deleted keeps its amount: the money was still lent.
struct DebtLedger {
    struct Entry: Identifiable, Equatable {
        var id: UUID
        var debt: Debt
        var date: Date
        var amountSen: Int
        var isPayment: Bool
        /// Nil when no account was used.
        var transaction: Transaction?
    }

    struct Person: Identifiable, Equatable {
        var id: String
        var name: String
        var debts: [Debt]
        /// Still to come from them, and still to pay them.
        var lentSen: Int
        var borrowedSen: Int
        var netSen: Int { lentSen - borrowedSen }
        var isSettled: Bool { lentSen == 0 && borrowedSen == 0 }
    }

    let debts: [Debt]
    private let rows: [UUID: [Transaction]]

    init(_ debts: [Debt], transactions: [Transaction]) {
        self.debts = debts
        rows = Dictionary(grouping: transactions.filter { $0.status == .confirmed && $0.extra.debtID != nil }) { $0.extra.debtID! }
    }

    private func rows(_ debt: Debt, _ type: TransactionType) -> [Transaction] { (rows[debt.id] ?? []).filter { $0.type == type } }
    private func sum(_ rows: [Transaction]) -> Int { rows.reduce(0) { $0 + ($1.amountSen ?? 0) } }

    func totalSen(_ debt: Debt) -> Int {
        let start = rows(debt, debt.direction.start)
        return start.isEmpty ? debt.amountSen : sum(start)
    }
    func paidSen(_ debt: Debt) -> Int {
        sum(rows(debt, debt.direction.back)) + (debt.payments ?? []).reduce(0) { $0 + $1.amountSen }
    }
    /// Never negative: too much paid back doesn't turn a loan around. `extraSen` says how much too much.
    func leftSen(_ debt: Debt) -> Int { max(totalSen(debt) - paidSen(debt), 0) }
    func extraSen(_ debt: Debt) -> Int { max(paidSen(debt) - totalSen(debt), 0) }

    var lentSen: Int { debts.reduce(0) { $0 + ($1.direction == .lent ? leftSen($1) : 0) } }
    var borrowedSen: Int { debts.reduce(0) { $0 + ($1.direction == .borrowed ? leftSen($1) : 0) } }

    /// By name. Capitals, accents and spaces around it don't make somebody else.
    var people: [Person] {
        Dictionary(grouping: debts) { Self.key($0.person) }.map { key, debts in
            func left(_ direction: Debt.Direction) -> Int { debts.reduce(0) { $0 + ($1.direction == direction ? leftSen($1) : 0) } }
            return Person(id: key, name: debts.last!.person, debts: debts.sorted { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) },
                          lentSen: left(.lent), borrowedSen: left(.borrowed))
        }
        .sorted { $0.id < $1.id }
    }

    static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Everything that happened, newest first.
    func history(_ debts: [Debt]) -> [Entry] {
        debts.flatMap { debt -> [Entry] in
            func entry(_ t: Transaction, _ payment: Bool) -> Entry {
                Entry(id: t.id, debt: debt, date: t.occurredAt ?? t.createdAt, amountSen: t.amountSen ?? 0, isPayment: payment, transaction: t)
            }
            let start = rows(debt, debt.direction.start).map { entry($0, false) }
            return (start.isEmpty ? [Entry(id: debt.id, debt: debt, date: debt.date, amountSen: debt.amountSen, isPayment: false)] : start)
                + rows(debt, debt.direction.back).map { entry($0, true) }
                + (debt.payments ?? []).map { Entry(id: $0.id, debt: debt, date: $0.date, amountSen: $0.amountSen, isPayment: true) }
        }
        .sorted { ($0.date, $0.id.uuidString) > ($1.date, $1.id.uuidString) }
    }
}

// MARK: - Bill Split

struct BillSplit: SyncedItem {
    static let kind = "split"

    enum Method: String, Codable, CaseIterable, Sendable {
        case equal, amounts, shares, items
        var title: String { rawValue.capitalized }
    }

    struct Part: Codable, Identifiable, Equatable, Sendable {
        var id = UUID()
        var name: String
        /// The user's own share.
        var isMe: Bool?
        var amountSen = 0
        var shares: Int?
        /// Ticked without a refund in Trekk. A refund is found by its id instead, see `refundID`.
        var paidOutside: Bool?
    }

    struct Line: Codable, Equatable, Sendable {
        var name: String
        var amountSen: Int
        /// Who had it. Nobody chosen means everybody.
        var people: [UUID]?
    }

    var id = UUID()
    var title: String?
    var date: Date
    /// The user's own expense for the whole bill.
    var expenseID: UUID?
    var totalSen: Int
    var method: Method
    var parts: [Part]
    var lines: [Line]?
    var serviceSen: Int?
    var taxSen: Int?
    var discountSen: Int?

    /// The items with the charges.
    var linesSen: Int {
        (lines ?? []).reduce(0) { $0 + $1.amountSen } + (serviceSen ?? 0) + (taxSen ?? 0) - (discountSen ?? 0)
    }

    /// The same id on every phone, so two phones that tick the same friend make one refund.
    func refundID(_ part: UUID) -> UUID { UUID(stable: "split|\(id.uuidString)|\(part.uuidString)") }

    /// Shares `total` out by weight in whole sen. The sen left over go to whoever lost most to rounding, then in order,
    /// so the parts always add up. Somebody with no weight never gets any.
    static func allocate(_ total: Int, _ weights: [Int]) -> [Int] {
        let sum = weights.reduce(0, +)
        guard sum > 0 else { return weights.map { _ in 0 } }
        var parts = weights.map { total * $0 / sum }
        let lost = weights.map { total * $0 % sum }
        let order = weights.indices.sorted { lost[$0] == lost[$1] ? $0 < $1 : lost[$0] > lost[$1] }
        for i in order.prefix(total - parts.reduce(0, +)) { parts[i] += 1 }
        return parts
    }

    /// The split with everybody's amount worked out. With items, whatever the total has on top of them (service charge,
    /// tax, less a discount) is shared in proportion to what each person had. A total of 0 is then the items' own.
    func sharedOut() -> Result<BillSplit, PeopleProblem> {
        var split = self
        var weights: [Int]
        guard parts.count > 1 else { return .failure(PeopleProblem("Add at least one person.")) }
        switch method {
        case .equal: weights = parts.map { _ in 1 }
        case .amounts: weights = parts.map(\.amountSen)
        case .shares: weights = parts.map { min(max($0.shares ?? 1, 0), 1_000_000) }
        case .items:
            weights = parts.map { _ in 0 }
            for line in lines ?? [] where line.amountSen > 0 {
                let chosen = parts.indices.filter { line.people?.contains(parts[$0].id) == true }
                let sharing = chosen.isEmpty ? Array(parts.indices) : chosen
                for (i, sen) in zip(sharing, Self.allocate(line.amountSen, sharing.map { _ in 1 })) { weights[i] += sen }
            }
            if totalSen == 0 { split.totalSen = max(linesSen, 0) }
        }
        let sum = weights.reduce(0, +)
        if method == .items, sum == 0 { return .failure(PeopleProblem("Add at least one item.")) }
        guard split.totalSen > 0 else { return .failure(PeopleProblem("Enter the total.")) }
        guard split.totalSen <= Money.maxSen, method == .shares || sum <= Money.maxSen else { return .failure(PeopleProblem("Amount is too large.")) }
        if method == .amounts, sum != split.totalSen {
            return .failure(PeopleProblem(sum < split.totalSen ? "\(Money.format(split.totalSen - sum)) isn't shared out yet."
                                          : "That is \(Money.format(sum - split.totalSen)) more than the total."))
        }
        guard sum > 0 else { return .failure(PeopleProblem("Give at least one person a share.")) }
        for (i, sen) in Self.allocate(split.totalSen, weights).enumerated() { split.parts[i].amountSen = sen }
        return .success(split)
    }

    /// For the share sheet: names and amounts, nothing else.
    var shareText: String {
        (parts.map { "\($0.isMe == true ? "Me" : $0.name): \(Money.format($0.amountSen))" } + ["Total: \(Money.format(totalSen))"])
            .joined(separator: "\n")
    }

    /// Who has paid, worked out from the rows.
    struct State {
        /// Nil without one, or when it was deleted or isn't an expense any more.
        var expense: Transaction?
        /// By part.
        var refunds: [UUID: Transaction]
        /// Still to come from friends.
        var waitingSen: Int
        /// The expense's amount when the split no longer adds up to it.
        var changedSen: Int?
        var expenseIsGone: Bool
    }

    func state(in rows: [UUID: Transaction]) -> State {
        func row(_ id: UUID?, _ type: TransactionType) -> Transaction? {
            id.flatMap { rows[$0] }.flatMap { $0.status == .confirmed && $0.type == type ? $0 : nil }
        }
        let expense = row(expenseID, .expense)
        var refunds: [UUID: Transaction] = [:]
        for part in parts { refunds[part.id] = row(refundID(part.id), .refund) }
        return State(expense: expense, refunds: refunds,
                     // A share that grew after it was paid back still waits for the difference.
                     waitingSen: parts.reduce(0) { $0 + ($1.isMe == true || $1.paidOutside == true ? 0 : max($1.amountSen - (refunds[$1.id]?.amountSen ?? 0), 0)) },
                     changedSen: expense.flatMap { $0.amountSen == totalSen ? nil : $0.amountSen },
                     expenseIsGone: expenseID != nil && expense == nil)
    }
}
