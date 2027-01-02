import Foundation

// What every person owes the user, or the user owes them, from loans, shared bills and repayments together.
// Ported to Android in `domain/Paybacks.kt`; change both.

/// Somebody the user lends to, pays for or shares bills with. Not stored by itself: every record names them.
struct Payee: Codable, Hashable, Identifiable, Sendable {
    var id: UUID
    var name: String
}

/// A repayment that moved no account in Trekk, such as cash. Every other one is a transaction with `extra.personID`.
struct PersonPayment: SyncedItem {
    static let kind = "personPayment"

    var id = UUID()
    var personID: UUID
    var person: String
    /// They paid the user. False: the user paid them.
    var incoming: Bool
    var amountSen: Int
    var date: Date
}

/// Always worked out from the records, so editing or deleting one is enough. What one owes the other is one amount: a lunch
/// they paid for lowers what they owe. It is taken off the oldest first.
struct PaybackLedger: Equatable {
    enum Source: Equatable {
        case debt(Debt), bill(SharedBill)
        /// A repayment of one loan or one bill, or of the person as a whole: outside Trekk, or a transaction.
        case debtPayment(Debt), billPayment(BillPayment), payment(PersonPayment), row
    }

    struct Entry: Identifiable, Equatable {
        var id: String
        var source: Source
        var date: Date
        var amountSen: Int
        /// It makes them owe the user more: a loan to them, a bill paid for them, money given back to them.
        var raises: Bool
        /// Still open. Nothing for repayments.
        var leftSen = 0
        /// Before repayments to the person as a whole.
        fileprivate var openSen = 0
        var transaction: Transaction?
        var dueDate: Date?

        var isPayment: Bool {
            switch source { case .debt, .bill: false; default: true }
        }
    }

    struct Person: Identifiable, Equatable {
        var id: UUID
        var name: String
        /// Above zero they owe the user, below zero the user owes them.
        var netSen: Int
        /// Newest first.
        var entries: [Entry]
        var isSettled: Bool { netSen == 0 }
        var dueDate: Date? { entries.filter { $0.leftSen > 0 }.compactMap(\.dueDate).min() }
        var payee: Payee { Payee(id: id, name: name) }
    }

    /// Who was last in something first.
    let people: [Person]
    private let left: [String: Int]

    var collectSen: Int { people.reduce(0) { $0 + max($1.netSen, 0) } }
    var oweSen: Int { people.reduce(0) { $0 + max(-$1.netSen, 0) } }
    /// Who isn't settled, the largest amount first.
    var open: [Person] { people.filter { !$0.isSettled }.sorted { (abs($1.netSen), $0.id.uuidString) < (abs($0.netSen), $1.id.uuidString) } }

    /// The same on every phone. Records from before build 255 name a person without an id.
    static func id(of name: String) -> UUID { UUID(stable: "person|" + DebtLedger.key(name)) }

    /// `bills` with their payments.
    init(debts: [Debt], bills: [SharedBill], payments: [PersonPayment], transactions: [Transaction]) {
        let rows = Dictionary(transactions.filter { $0.status == .confirmed }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var entries: [UUID: [Entry]] = [:], names: [UUID: (Date, String)] = [:], net: [UUID: Int] = [:]
        func add(_ person: UUID, _ name: String, _ entry: Entry) {
            entries[person, default: []].append(entry)
            if names[person].map({ ($0.0, $0.1) < (entry.date, name) }) ?? true { names[person] = (entry.date, name) }
        }

        let loans = DebtLedger(debts, transactions: transactions)
        for debt in debts {
            let person = debt.personID ?? Self.id(of: debt.person), lent = debt.direction == .lent, left = loans.leftSen(debt)
            net[person, default: 0] += loans.netSen(debt)
            let history = loans.history([debt])
            if let start = history.last(where: { !$0.isPayment }) {
                add(person, debt.person, Entry(id: debt.id.uuidString, source: .debt(debt), date: start.date, amountSen: loans.totalSen(debt), raises: lent,
                                               openSen: left, transaction: start.transaction, dueDate: debt.dueDate))
            }
            for one in history where one.isPayment {
                add(person, debt.person, Entry(id: one.id.uuidString, source: .debtPayment(debt), date: one.date, amountSen: one.amountSen, raises: !lent,
                                               transaction: one.transaction))
            }
        }
        for bill in bills {
            guard let me = bill.me?.id, let now = try? bill.calculate().dues, let before = try? bill.including([]).calculate().dues else { continue }
            for one in bill.people where !one.isMe {
                let person = one.personID ?? Self.id(of: one.name)
                func owed(_ dues: [BillDue]) -> Int {
                    dues.reduce(0) { $0 + ($1.from == one.id && $1.to == me ? $1.amountSen : $1.from == me && $1.to == one.id ? -$1.amountSen : 0) }
                }
                let was = owed(before), open = owed(now)
                net[person, default: 0] += open
                if was != 0 || open != 0 {
                    add(person, one.name, Entry(id: Self.key(bill.id, one.id), source: .bill(bill), date: bill.date, amountSen: abs(was == 0 ? open : was),
                                                raises: (open == 0 ? was : open) > 0, openSen: abs(open), transaction: bill.expenseID.flatMap { rows[$0] }))
                }
                for payment in bill.payments where Set([payment.from, payment.to]) == [me, one.id] {
                    add(person, one.name, Entry(id: payment.id.uuidString, source: .billPayment(payment), date: payment.date, amountSen: payment.amountSen,
                                                raises: payment.from == me, transaction: payment.transactionID.flatMap { rows[$0] }))
                }
            }
        }
        for payment in payments {
            net[payment.personID, default: 0] += payment.incoming ? -payment.amountSen : payment.amountSen
            add(payment.personID, payment.person, Entry(id: payment.id.uuidString, source: .payment(payment), date: payment.date, amountSen: payment.amountSen,
                                                        raises: !payment.incoming))
        }
        for row in rows.values {
            guard let person = row.extra.personID, row.extra.debtID == nil, row.extra.groupID == nil, row.type == .income || row.type == .expense,
                  let sen = row.amountSen else { continue }
            net[person, default: 0] += row.type == .income ? -sen : sen
            add(person, row.extra.person ?? row.merchant ?? "Unknown", Entry(id: row.id.uuidString, source: .row, date: row.occurredAt ?? row.createdAt, amountSen: sen,
                                                         raises: row.type == .expense, transaction: row))
        }

        var left: [String: Int] = [:], people: [Person] = []
        for (person, all) in entries {
            let sen = net[person] ?? 0
            var sorted = all.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
            // Only the side that is still owed has anything open. What was paid, or owed the other way, covers the oldest.
            var covered = sorted.reduce(0) { $0 + ($1.raises == (sen > 0) ? $1.openSen : 0) } - abs(sen)
            for i in sorted.indices where !sorted[i].isPayment {
                let open = sen != 0 && sorted[i].raises == (sen > 0) ? sorted[i].openSen : 0, part = min(open, max(covered, 0))
                covered -= part
                sorted[i].leftSen = open - part
                left[sorted[i].id] = open - part
            }
            people.append(Person(id: person, name: names[person]?.1 ?? "", netSen: sen, entries: sorted.reversed()))
        }
        self.left = left
        self.people = people.sorted { ($1.entries[0].date, $0.id.uuidString) < ($0.entries[0].date, $1.id.uuidString) }
    }

    private static func key(_ bill: UUID, _ person: UUID) -> String { bill.uuidString + person.uuidString }

    func leftSen(_ debt: Debt) -> Int { left[debt.id.uuidString] ?? 0 }

    /// What is still to pay of a bill, less what the user and a friend paid each other without naming it. Nil: it doesn't add up.
    func dues(of bill: SharedBill) -> [BillDue]? {
        guard let me = bill.me?.id, let dues = try? bill.calculate().dues else { return nil }
        return dues.compactMap { due in
            guard due.from == me || due.to == me else { return due }
            var due = due
            due.amountSen = min(due.amountSen, left[Self.key(bill.id, due.from == me ? due.to : due.from)] ?? due.amountSen)
            return due.amountSen == 0 ? nil : due
        }
    }

    /// Who a typed name is: somebody known, or a new person. A new one never takes the id of somebody who was renamed.
    func payee(named name: String) -> Payee {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let known = people.first(where: { DebtLedger.key($0.name) == DebtLedger.key(name) }) { return known.payee }
        let id = Self.id(of: name)
        return Payee(id: people.contains { $0.id == id } ? UUID() : id, name: name)
    }

    /// Repayments of the person as a whole that were made before `end`, above zero when more went to them than came back.
    static func paidSen(_ payments: [PersonPayment], _ transactions: [Transaction], before end: Date) -> Int {
        payments.reduce(0) { $0 + ($1.date < end ? $1.incoming ? -$1.amountSen : $1.amountSen : 0) } + transactions.reduce(0) { sum, row in
            guard row.status == .confirmed, row.extra.personID != nil, row.extra.debtID == nil, row.extra.groupID == nil, let sen = row.amountSen,
                  (row.occurredAt ?? .distantFuture) < end else { return sum }
            return sum + (row.type == .income ? -sen : row.type == .expense ? sen : 0)
        }
    }
}
