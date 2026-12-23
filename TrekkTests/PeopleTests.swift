import Foundation
import Testing
@testable import Trekk

/// Who Owes Who, Bill Split and Trips. Every name and amount is synthetic. Android's `PeopleTest` and `PeopleStoreTest`
/// check the same rules.
@MainActor @Suite("People and trips") struct PeopleTests {
    let server = FakeServer()
    let clock = Clock()

    /// The same text is in Android's PeopleStoreTest: both apps must read and write it alike.
    static let wires = [
        #"{"amountSen":5000,"date":819820800,"direction":"borrowed","dueDate":820425600,"id":"11111111-2222-4333-8444-55555555AAAA","payments":[{"amountSen":100,"date":819820800.5,"id":"11111111-2222-4333-8444-55555555BBBB"}],"person":"Synthetic A"}"#,
        #"{"date":819820800,"discountSen":100,"expenseID":"11111111-2222-4333-8444-55555555BBBB","id":"11111111-2222-4333-8444-55555555AAAA","lines":[{"amountSen":1100,"name":"Synthetic dish","people":["11111111-2222-4333-8444-55555555DDDD"]}],"method":"items","parts":[{"amountSen":0,"id":"11111111-2222-4333-8444-55555555CCCC","isMe":true,"name":"You"},{"amountSen":1000,"id":"11111111-2222-4333-8444-55555555DDDD","name":"Synthetic B","paidOutside":true,"shares":2}],"title":"Synthetic","totalSen":1000}"#,
        #"{"added":["11111111-2222-4333-8444-55555555BBBB"],"budgetSen":90000,"end":820080000,"id":"11111111-2222-4333-8444-55555555AAAA","name":"Synthetic trip","start":819820800}"#,
    ]

    private func roundTrip<T: SyncedItem>(_ type: T.Type, _ text: String) throws -> T {
        let value = try JSONDecoder().decode(type, from: Data(text.utf8))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(value), as: UTF8.self) == text)
        return value
    }

    @Test func sameJSONAsAndroid() throws {
        #expect(try roundTrip(Debt.self, Self.wires[0]).payments?.first?.amountSen == 100)
        #expect(try roundTrip(BillSplit.self, Self.wires[1]).linesSen == 1_000)
        #expect(try roundTrip(Trip.self, Self.wires[2]).days == 4)
    }

    // MARK: Debts

    @Test func aDebtMovesTheBalanceButNeverSpendingOrIncome() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic Bank", provider: .ryt, startingBalanceSen: 10_000)
        func ledger() throws -> DebtLedger { DebtLedger(try repo.items(Debt.self), transactions: try repo.transactions()) }
        func debt() throws -> Debt { try #require(try repo.items(Debt.self).first) }
        var lent = Debt(person: " Synthetic A ", direction: .lent, amountSen: 6_000, date: clock.time)
        try repo.saveDebt(lent, accountID: bank.id)
        try repo.payBack(debtID: lent.id, amountSen: 1_000, date: clock.time, accountID: bank.id)
        try repo.payBack(debtID: lent.id, amountSen: 500, date: clock.time, accountID: nil)
        #expect(try repo.balanceSen(for: bank.id) == 5_000)
        #expect(Ledger.totals(for: try repo.transactions(), inMonthOf: clock.time) == MonthTotals(spendingSen: 0, incomeSen: 0))
        #expect(try ledger().lentSen == 4_500)

        // Editing the row is enough, and its type can't change.
        var row = try #require(try repo.transactions().first { $0.type == .expense })
        var draft = TransactionDraft(type: .expense, amountSen: 7_000, occurredAt: row.occurredAt, accountID: bank.id, merchant: row.merchant)
        try repo.updateTransaction(id: row.id, draft)
        #expect(try ledger().lentSen == 5_500)
        draft.type = .income
        #expect(throws: PeopleProblem.debtRow) { try repo.updateTransaction(id: row.id, draft) }

        // Without its row the money is still owed, by the same person and in the same direction.
        try repo.deleteTransaction(id: row.id)
        #expect(try ledger().lentSen == 5_500)
        #expect(try ledger().borrowedSen == 0)
        #expect(try repo.balanceSen(for: bank.id) == 11_000)

        // Too much paid back never turns it around.
        try repo.payBack(debtID: lent.id, amountSen: 9_000, date: clock.time, accountID: nil)
        #expect(try (ledger().lentSen, ledger().borrowedSen, ledger().extraSen(debt())) == (0, 0, 3_500))
        #expect(try ledger().people.map(\.isSettled) == [true])

        // The other direction turns every row around. A form that was open doesn't lose the payments.
        lent.direction = .borrowed; lent.amountSen = 20_000; lent.person = "Synthetic B"
        try repo.saveDebt(lent, accountID: bank.id)
        #expect(try ledger().borrowedSen == 9_500)
        #expect(try repo.balanceSen(for: bank.id) == 10_000 + 20_000 - 1_000)
        row = try #require(try repo.transactions().first { $0.type == .expense })
        #expect(row.merchant == "Synthetic B")

        try repo.deleteDebt(id: lent.id, withTransactions: true)
        #expect(try repo.transactions().isEmpty)
        #expect(try repo.balanceSen(for: bank.id) == 10_000)
        withExtendedLifetime(phone) {}
    }

    @Test func aRepaymentOutlivesADebtDeletedOnTheOtherPhone() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await a.logIn(); try await b.logIn()
        let bank = try a.repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        let debt = Debt(person: "Synthetic A", direction: .lent, amountSen: 6_000, date: clock.time)
        try a.repo.saveDebt(debt, accountID: bank.id)
        await a.engine.sync(); await b.engine.sync()
        try b.repo.payBack(debtID: debt.id, amountSen: 1_000, date: clock.time, accountID: bank.id)
        try a.repo.deleteDebt(id: debt.id, withTransactions: true)
        await a.engine.sync(); await b.engine.sync(); await a.engine.sync()
        for phone in [a, b] {
            #expect(try phone.repo.items(Debt.self).isEmpty)
            let row = try #require(try phone.confirmed().first)
            #expect(try phone.confirmed().count == 1)
            #expect(row.incomeSen == 0)
            // Nothing holds it any more: it can be edited, also to another type.
            #expect(DebtLedger([], transactions: [row]).lentSen == 0)
        }
        let row = try #require(try a.confirmed().first)
        try a.repo.updateTransaction(id: row.id, TransactionDraft(type: .refund, amountSen: 1, occurredAt: clock.time, accountID: bank.id))
        withExtendedLifetime((a, b)) {}
    }

    // MARK: Splits

    @Test func partsAlwaysAddUp() throws {
        #expect(BillSplit.allocate(1_000, [1, 1, 1]) == [334, 333, 333])
        #expect(BillSplit.allocate(100, [0, 1, 2, 0]) == [0, 33, 67, 0])
        for total in [1, 2, 7, 999, 100_003, Money.maxSen] {
            for weights in [[1, 1, 1, 1, 1, 1, 1], [3, 0, 5], [Money.maxSen - 1, 1, 0], [333, 333, 334]] {
                let parts = BillSplit.allocate(total, weights)
                #expect(parts.reduce(0, +) == total)
                #expect(zip(parts, weights).allSatisfy { $0 >= 0 && ($1 > 0 || $0 == 0) })
            }
        }
        let me = BillSplit.Part(name: "You", isMe: true), a = BillSplit.Part(name: "Synthetic A"), b = BillSplit.Part(name: "Synthetic B")
        var split = BillSplit(date: clock.time, totalSen: 0, method: .items, parts: [me, a, b], lines: [
            .init(name: "Dish", amountSen: 1_000, people: [me.id]), .init(name: "Big dish", amountSen: 3_000, people: [a.id]), .init(name: "Shared", amountSen: 1_000)],
            serviceSen: 500, taxSen: 330, discountSen: 100)
        var done = try split.sharedOut().get()
        #expect(done.totalSen == 5_730)
        #expect(done.parts.map(\.amountSen) == [1_529, 3_820, 381])
        // An expense above the items: the rest is shared in proportion.
        split.totalSen = 6_000
        done = try split.sharedOut().get()
        #expect(done.parts.reduce(0) { $0 + $1.amountSen } == 6_000)
        split.method = .amounts
        split.parts[1].amountSen = 5_950
        #expect(throws: PeopleProblem("RM0.50 isn't shared out yet.")) { try split.sharedOut().get() }
        split.parts[2].amountSen = 60
        #expect(throws: PeopleProblem("That is RM0.10 more than the total.")) { try split.sharedOut().get() }
        #expect(done.shareText.split(separator: "\n").first?.hasPrefix("Me: RM") == true)
        #expect(!done.shareText.contains("Dish"))
    }

    @Test func aPaidShareLowersSpendingToTheUsersPart() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await a.logIn(); try await b.logIn()
        let bank = try a.repo.createAccount(name: "Synthetic Bank", provider: .ryt, startingBalanceSen: 50_000)
        let food = try #require(try a.repo.categories().first { $0.name == "Food" }), other = try #require(try a.repo.categories().first { $0.name == "Other" })
        var draft = TransactionDraft(type: .expense, amountSen: 10_000, occurredAt: clock.time, accountID: bank.id, categoryID: other.id, merchant: "Synthetic Cafe")
        let expense = try a.repo.addTransaction(draft)
        let split = try a.repo.saveSplit(BillSplit(date: clock.time, expenseID: expense.id, totalSen: 0, method: .equal,
            parts: [.init(name: "You", isMe: true), .init(name: "Synthetic A"), .init(name: "Synthetic B")]))
        let (first, second) = (split.parts[1].id, split.parts[2].id)
        await a.engine.sync(); await b.engine.sync()
        func spent(_ phone: Phone) throws -> Int { Ledger.totals(for: try phone.repo.transactions(), inMonthOf: clock.time).spendingSen }

        // Two phones tick the same friend before they sync: one refund. Different friends: both stay.
        try a.repo.markPaid(splitID: split.id, partID: first, accountID: bank.id)
        try b.repo.markPaid(splitID: split.id, partID: first, accountID: bank.id)
        try b.repo.markPaid(splitID: split.id, partID: second, accountID: bank.id)
        await a.engine.sync(); await b.engine.sync(); await a.engine.sync()
        for phone in [a, b] {
            #expect(try spent(phone) == 3_334)
            #expect(try phone.repo.balanceSen(for: bank.id) == 50_000 - 3_334)
            let rows = Dictionary(uniqueKeysWithValues: try phone.repo.transactions().map { ($0.id, $0) })
            #expect(try #require(try phone.repo.items(BillSplit.self).first).state(in: rows).waitingSen == 0)
        }

        // While friends have paid, the expense stays an expense, and its refunds follow its category.
        let repo = a.repo
        #expect(throws: PeopleProblem.paidBack) { try repo.deleteTransaction(id: expense.id) }
        draft.categoryID = food.id; draft.amountSen = 12_000
        try repo.updateTransaction(id: expense.id, draft)
        #expect(try repo.transactions().allSatisfy { $0.categoryID == food.id })
        draft.type = .income
        #expect(throws: PeopleProblem.paidBack) { try repo.updateTransaction(id: expense.id, draft) }
        func state() throws -> BillSplit.State {
            try #require(try repo.items(BillSplit.self).first).state(in: Dictionary(uniqueKeysWithValues: try repo.transactions().map { ($0.id, $0) }))
        }
        #expect(try state().changedSen == 12_000)
        // Split again, the shares grow: what was paid stays, the difference still waits.
        try repo.saveSplit(split)
        #expect(try state().waitingSen == (4_000 - 3_333) * 2)
        var smaller = split; smaller.parts.removeLast()
        #expect(throws: PeopleProblem.stillPaid) { try repo.saveSplit(smaller) }

        // Taking the ticks back removes the refunds, and one ticked again is one refund.
        try repo.unmarkPaid(splitID: split.id, partID: first)
        try repo.unmarkPaid(splitID: split.id, partID: second)
        #expect(try spent(a) == 12_000)
        try repo.markPaid(splitID: split.id, partID: second, accountID: nil)
        #expect(try (spent(a), state().waitingSen) == (12_000, 4_000))
        try repo.saveSplit(smaller)
        try repo.markPaid(splitID: split.id, partID: first, accountID: bank.id)
        #expect(try (spent(a), state().waitingSen) == (6_000, 0))
        await a.engine.sync(); await b.engine.sync()
        #expect(try spent(b) == 6_000)

        try repo.deleteSplit(id: split.id, withRefunds: true)
        #expect(try repo.transactions().map(\.extra) == [TransactionExtra()])
        try repo.deleteTransaction(id: expense.id)
        withExtendedLifetime((a, b)) {}
    }

    // MARK: Trips

    @Test func aTripTakesItsDaysAndWhatWasAdded() throws {
        func at(_ day: Int, _ hour: Int = 0) -> Date { Ledger.calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }
        func row(_ date: Date, _ sen: Int, _ type: TransactionType = .expense, leftOut: Bool? = nil) -> Transaction {
            Transaction(id: UUID(), type: type, amountSen: sen, occurredAt: date, accountID: UUID(), source: .manual, status: .confirmed,
                        createdAt: date, updatedAt: date, extra: TransactionExtra(leftOut: leftOut))
        }
        let flight = row(at(1), 40_000), first = row(at(10), 1_000), last = row(at(12, 23), 2_000), after = row(at(13), 500)
        let refund = row(at(11), 300, .refund), lent = row(at(11), 9_000, leftOut: true), moved = row(at(11), 700, .transfer)
        let all = [flight, first, last, after, refund, lent, moved]
        var trip = Trip(name: "Synthetic", start: at(10), end: at(12))
        func spent() -> Int { all.filter(trip.contains).reduce(0) { $0 + $1.spendingSen } }
        #expect(spent() == 2_700)
        trip.set(flight, included: true); trip.set(last, included: false)
        #expect(spent() == 40_700)
        trip.set(flight, included: false); trip.set(last, included: true)
        #expect(trip.added == nil && trip.excluded == nil)
        #expect((trip.days, trip.countedDays(on: at(11, 9)), trip.countedDays(on: at(20))) == (3, 2, 3))
        let next = Trip(name: "Next", start: at(20), end: at(21)), later = Trip(name: "Later", start: at(25), end: at(25)), old = Trip(name: "Old", start: at(1), end: at(2))
        #expect(Trip.sorted([old, later, next, trip], on: at(12, 23)).map(\.name) == ["Synthetic", "Next", "Later", "Old"])
    }
}
