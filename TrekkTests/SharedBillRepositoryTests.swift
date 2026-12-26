import Foundation
import Testing
@testable import Trekk

/// Synthetic transactions on isolated stores. No bank credentials or production sync.
@MainActor @Suite("Split purchases and repayment records") struct SharedBillRepositoryTests {
    let clock = Clock()
    let server = FakeServer()

    @Test func linkedPurchaseRepaymentsAndUndo() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let account = try repo.createAccount(name: "Synthetic", provider: .maybank, startingBalanceSen: 10_000)
        let category = try repo.createCategory(name: "Synthetic food")
        let budget = try repo.setBudget(categoryID: category.id, limitSen: 2_000)
        let tx = try repo.addTransaction(TransactionDraft(type: .expense, amountSen: 4490, occurredAt: clock.time,
                                                         accountID: account.id, categoryID: category.id, merchant: "Synthetic"))
        let me = BillPerson(name: "Me", isMe: true, amountSen: 1671, paidSen: 4490)
        let one = BillPerson(name: "One", amountSen: 1566), two = BillPerson(name: "Two", amountSen: 1253)
        let input = SharedBill(date: clock.time, totalSen: 4490, method: .uneven, people: [me, one, two],
                               accountID: account.id, expenseID: tx.id, linked: true)
        let bill = try repo.saveSharedBill(input)
        #expect(try phone.confirmed().count == 1)
        #expect(try repo.balanceSen(for: account.id) == 5510)
        #expect(try NetWorth.sharedBalances(phone.confirmed())[bill.id] == 2819)
        #expect(throws: PeopleProblem.self) { try repo.saveSharedBill(input) }
        #expect(throws: PeopleProblem.self) { try repo.deleteTransaction(id: tx.id) }
        let income = try phone.bankAlert(account, sen: 1566, .income, merchant: "Synthetic", at: clock.time)
        let received = try repo.settle(BillPayment(billID: bill.id, from: one.id, to: me.id, amountSen: 1566,
                                                 transactionID: income.id, linked: true), on: bill, accountID: nil)
        let current = try #require(try repo.sharedBill(bill.id))
        #expect(throws: PeopleProblem.self) { try repo.deleteSharedBill(current) }
        #expect(throws: PeopleProblem.self) { try repo.saveSharedBill(bill, replacing: bill) }
        let other = try repo.settle(BillPayment(billID: bill.id, from: two.id, to: me.id, amountSen: 1253, date: clock.time),
                                    on: current, accountID: account.id)
        let rows = try phone.confirmed()
        #expect(rows.count == 3)
        #expect(try repo.balanceSen(for: account.id) == 8329)
        #expect(NetWorth.sharedBalances(rows)[bill.id] == 0)
        #expect(BudgetPlan.status(of: budget, on: clock.time, transactions: rows).spentSen == 1671)
        let report = Report(ReportPeriod(.month, containing: clock.time), transactions: rows, accounts: [account], categories: [category], today: clock.time)
        #expect(report.totals == MonthTotals(spendingSen: 1671, incomeSen: 0))
        #expect(report.categories.first?.spendingSen == 1671)
        #expect(report.cashOutSen == 4490 && report.cashInSen == 2819)
        #expect(rows.allSatisfy { $0.duplicate(at: clock.time).extra?.groupID == nil })
        try repo.undoSettlement(received)
        try repo.undoSettlement(other)
        try repo.deleteSharedBill(try #require(try repo.sharedBill(bill.id)))
        #expect(try phone.confirmed().count == 2)
        #expect(try phone.confirmed().first { $0.id == tx.id }?.spendingSen == 4490)
        #expect(try phone.confirmed().first { $0.id == income.id }?.incomeSen == 1566)
    }

    @Test func someoneElsePaidAndTwoDevicesSettleOffline() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await a.logIn(); try await b.logIn()
        let account = try a.repo.createAccount(name: "Synthetic bank", provider: .ryt)
        let me = BillPerson(name: "Me", isMe: true, amountSen: 1843)
        let one = BillPerson(name: "One", amountSen: 1034), payer = BillPerson(name: "Payer", amountSen: 899, paidSen: 3776)
        let bill = try a.repo.saveSharedBill(SharedBill(date: clock.time, totalSen: 3776, method: .uneven, people: [me, one, payer]))
        #expect(try a.repo.balanceSen(for: account.id) == 0)
        #expect(try NetWorth.sharedBalances(a.confirmed())[bill.id] == -1843)
        await a.engine.sync(); await b.engine.sync()
        let remote = try #require(try b.repo.sharedBill(bill.id))
        try a.repo.settle(BillPayment(billID: bill.id, from: me.id, to: payer.id, amountSen: 1000, date: clock.time), on: bill, accountID: account.id)
        try b.repo.settle(BillPayment(billID: bill.id, from: one.id, to: payer.id, amountSen: 1034, date: clock.time), on: remote, accountID: nil)
        await b.engine.sync(); await a.engine.sync(); await b.engine.sync()
        for phone in [a, b] {
            let current = try #require(try phone.repo.sharedBill(bill.id))
            #expect(current.payments.count == 2)
            #expect(try current.calculate().net[me.id] == -843)
            #expect(try phone.repo.balanceSen(for: account.id) == -1000)
            #expect(try phone.confirmed().count == 2)
            #expect(try phone.confirmed().reduce(0) { $0 + $1.spendingSen } == 1843)
            #expect(try NetWorth.sharedBalances(phone.confirmed())[bill.id] == -843)
        }
        let saved = try #require(try a.repo.sharedBill(bill.id))
        var edit = saved
        edit.people[0].amountSen = 900
        edit.people[2].amountSen += 943
        let updated = try a.repo.saveSharedBill(edit, replacing: saved)
        #expect(try updated.calculate().net[me.id] == 100)
        #expect(try NetWorth.sharedBalances(a.confirmed())[bill.id] == 100)
        #expect(try a.repo.balanceSen(for: account.id) == -1000)
    }
}
