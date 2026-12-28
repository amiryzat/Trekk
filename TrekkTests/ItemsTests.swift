import Foundation
import Testing
@testable import Trekk

/// The shared base of templates, debts, splits and the rest: details on existing records, and items. Synthetic data.
@MainActor @Suite("Items and extras") struct ItemsTests {
    struct Sample: SyncedItem {
        static let kind = "sample"
        var id = UUID()
        var name: String
        var accountID: UUID?
        var added: Int?
    }

    let server = FakeServer()
    let clock = Clock()

    /// The same text is in Android's RecordsTest: both apps must read and write it alike.
    static let wire = #"{"debtID":"11111111-2222-4333-8444-55555555AAAA","detail":"Fuel","items":[{"amountSen":1250,"name":"Synthetic A","quantity":2},{"amountSen":-100,"name":"Discount"}],"leftOut":true}"#
    static let wireGoal = #"{"autoCycle":"fortnightly","autoNext":819820800,"autoSen":5000,"deadline":851356800}"#

    @Test func sameJSONAsAndroid() throws {
        let extra = TransactionExtra(leftOut: true, detail: "Fuel", debtID: UUID(uuidString: "11111111-2222-4333-8444-55555555AAAA"),
                                     items: [ReceiptLine(name: "Synthetic A", amountSen: 1250, quantity: 2), ReceiptLine(name: "Discount", amountSen: -100)])
        #expect(String(decoding: try #require(extra.stored), as: UTF8.self) == Self.wire)
        #expect(TransactionExtra.read(Data(Self.wire.utf8)) == extra)
        let goal = GoalExtra.read(Data(Self.wireGoal.utf8))
        let day = try #require(Ledger.calendar.date(from: DateComponents(year: 2026, month: 12, day: 25)))
        #expect(goal.autoNext == day)
        #expect(String(decoding: try #require(goal.stored), as: UTF8.self) == Self.wireGoal)
        #expect(TransactionExtra().stored == nil)
        #expect(TransactionExtra.read(Data("{broken".utf8)) == TransactionExtra())
    }

    @Test func travelsBetweenPhones() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await a.logIn(); try await b.logIn()
        let account = try a.repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        var draft = TransactionDraft(type: .expense, amountSen: 500, occurredAt: clock.time, accountID: account.id)
        draft.extra = TransactionExtra(leftOut: true, detail: "Fuel")
        let row = try a.repo.addTransaction(draft)
        var sample = Sample(name: "One", accountID: account.id)
        try a.repo.save(sample)
        await a.engine.sync(); await b.engine.sync()
        #expect(try b.repo.transactions().first?.extra == draft.extra)
        #expect(try b.repo.items(Sample.self) == [sample])

        // Editing without details keeps them. Changing them travels back.
        draft.extra = nil
        draft.amountSen = 600
        try b.repo.updateTransaction(id: row.id, draft)
        #expect(try b.repo.transactions().first?.extra.detail == "Fuel")
        sample.added = 7
        try b.repo.save(sample)
        await b.engine.sync(); await a.engine.sync()
        #expect(try a.repo.transactions().first?.amountSen == 600)
        #expect(try a.repo.transactions().first?.extra.leftOut == true)
        #expect(try a.repo.items(Sample.self) == [sample])

        try a.repo.deleteItem(sample.id)
        await a.engine.sync(); await b.engine.sync()
        #expect(try b.repo.items(Sample.self).isEmpty)
    }

    @Test func followsAMovedAccount() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let old = try repo.createAccount(name: "Synthetic A", provider: .ryt), new = try repo.createAccount(name: "Synthetic B", provider: .cash)
        try repo.addTransaction(TransactionDraft(type: .expense, amountSen: 100, occurredAt: clock.time, accountID: old.id))
        let sample = Sample(name: "One", accountID: old.id)
        try repo.save(sample)
        try repo.deleteAccount(id: old.id, reassignTo: new.id)
        #expect(try repo.items(Sample.self).first?.accountID == new.id)
        #expect(try repo.items(Sample.self).first?.name == "One")
        withExtendedLifetime(phone) {}
    }

    @Test func leftOutRowsMoveTheBalanceOnly() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let account = try repo.createAccount(name: "Synthetic", provider: .cash, startingBalanceSen: 10_000)
        for (type, out) in [(TransactionType.expense, true), (.expense, false), (.income, true), (.income, false)] {
            var draft = TransactionDraft(type: type, amountSen: type == .expense ? 1_000 : 300, occurredAt: clock.time, accountID: account.id)
            draft.extra = TransactionExtra(leftOut: out ? true : nil)
            try repo.addTransaction(draft)
        }
        let all = try repo.transactions()
        #expect(Ledger.totals(for: all, inMonthOf: clock.time) == MonthTotals(spendingSen: 1_000, incomeSen: 300))
        #expect(Ledger.categorySpending(for: all, categories: []).totalNetSen == 1_000)
        #expect(Ledger.spendingTrend(for: all, range: .month, containing: clock.time).reduce(0) { $0 + $1.amountSen } == 1_000)
        #expect(try repo.balanceSen(for: account.id) == 10_000 - 2_000 + 600)
        withExtendedLifetime(phone) {}
    }

    @Test func cyclesKeepTheChosenDay() throws {
        func day(_ y: Int, _ m: Int, _ d: Int) -> Date { Ledger.calendar.date(from: DateComponents(year: y, month: m, day: d))! }
        #expect(RepeatCycle.monthly.next(after: day(2027, 1, 31), anchorDay: 31) == day(2027, 2, 28))
        #expect(RepeatCycle.monthly.next(after: day(2027, 2, 28), anchorDay: 31) == day(2027, 3, 31))
        #expect(RepeatCycle.yearly.next(after: day(2028, 2, 29), anchorDay: 29) == day(2029, 2, 28))
        #expect(RepeatCycle.fortnightly.next(after: day(2026, 12, 25), anchorDay: 1) == day(2027, 1, 8))
        #expect(RepeatCycle.quarterly.next(after: day(2026, 11, 30), anchorDay: 30) == day(2027, 2, 28))
    }
}

@MainActor @Suite("Account order") struct AccountOrderTests {
    @Test func theUsersOrderReachesTheOtherPhone() async throws {
        let server = FakeServer(), clock = Clock()
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await a.logIn(); try await b.logIn()
        for name in ["Synthetic A", "Synthetic B", "Synthetic C"] { try a.repo.createAccount(name: name, provider: .cash, startingBalanceSen: 100) }
        func names(_ phone: Phone) throws -> [String] { try phone.repo.accounts().inOrder.map { String($0.name.suffix(1)) } }
        #expect(try names(a) == ["A", "B", "C"])
        func id(_ name: String) throws -> UUID { try a.account("Synthetic \(name)").id }
        try a.repo.arrangeAccounts([id("C"), id("A"), id("B")])
        await a.engine.sync(); await b.engine.sync()
        #expect(try names(a) == ["C", "A", "B"])
        #expect(try names(b) == ["C", "A", "B"])
        // A new account goes last. Renaming keeps the place, and balances don't change.
        try b.repo.createAccount(name: "Another D", provider: .cash)
        try b.repo.updateAccount(id: id("C"), name: "Synthetic Z", provider: .cash)
        #expect(try names(b) == ["Z", "A", "B", "D"])
        #expect(try b.repo.balanceSen(for: id("A")) == 100)
        try b.repo.deleteAccount(id: id("B"))
        #expect(try names(b) == ["Z", "A", "D"])
    }
}
