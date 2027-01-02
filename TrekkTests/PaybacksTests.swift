import Foundation
import Testing
@testable import Trekk

/// Android's PaybacksTest has the same cases for the ledger. All names and amounts are made up.
@Suite("Paybacks") struct PaybackLedgerTests {
    let start = Date(timeIntervalSinceReferenceDate: 819_820_800)
    func day(_ n: Int) -> Date { start.addingTimeInterval(Double(n) * 86_400) }

    func paidFor(_ name: String, _ sen: Int, mine: Int = 0, on date: Date) -> SharedBill {
        SharedBill(title: "Synthetic lunch", date: date, totalSen: sen + mine, method: .uneven,
                   people: [BillPerson(name: "Me", isMe: true, amountSen: mine, paidSen: sen + mine), BillPerson(name: name, amountSen: sen)])
    }
    func paidBy(_ name: String, _ sen: Int, on date: Date) -> SharedBill {
        SharedBill(title: "Synthetic dinner", date: date, totalSen: sen, method: .uneven,
                   people: [BillPerson(name: "Me", isMe: true, amountSen: sen), BillPerson(name: name, paidSen: sen)])
    }
    func paid(_ name: String, _ sen: Int, incoming: Bool = true, on date: Date) -> PersonPayment {
        PersonPayment(personID: PaybackLedger.id(of: name), person: name, incoming: incoming, amountSen: sen, date: date)
    }

    @Test func everythingBetweenTwoPeopleIsOneBalance() throws {
        let loan = Debt(person: "Synthetic Ali", direction: .lent, amountSen: 1_000, date: day(0))
        let lunch = paidFor("synthetic ali ", 1_200, mine: 800, on: day(1)), dinner = paidBy("Synthetic Ali", 500, on: day(2))
        let ledger = PaybackLedger(debts: [loan], bills: [lunch, dinner], payments: [], transactions: [])
        let ali = try #require(ledger.people.first)
        #expect(ledger.people.count == 1 && ali.netSen == 1_700 && ali.name == "Synthetic Ali")
        #expect((ledger.collectSen, ledger.oweSen) == (1_700, 0))
        // What they paid comes off the oldest.
        #expect(ali.entries.map(\.leftSen) == [0, 1_200, 500] && ledger.leftSen(loan) == 500)
        #expect(ledger.dues(of: dinner) == [] && ledger.dues(of: lunch)?.map(\.amountSen) == [1_200])
    }

    @Test func oneTransferSettlesSeveralAndTooMuchIsCredit() throws {
        let bills = [paidFor("Synthetic Ali", 1_200, on: day(0)), paidFor("Synthetic Ali", 800, on: day(1))]
        func ledger(_ payments: [PersonPayment]) -> PaybackLedger { PaybackLedger(debts: [], bills: bills, payments: payments, transactions: []) }
        #expect(ledger([paid("Synthetic Ali", 1_500, on: day(2))]).people[0].entries.map(\.leftSen) == [0, 500, 0])
        let settled = ledger([paid("Synthetic Ali", 2_000, on: day(2))])
        #expect(settled.people[0].isSettled && settled.open.isEmpty && settled.dues(of: bills[0]) == [])
        let more = ledger([paid("Synthetic Ali", 2_500, on: day(2))])
        #expect((more.collectSen, more.oweSen) == (0, 500) && more.people[0].entries.allSatisfy { $0.leftSen == 0 })
        // Given back again.
        #expect(ledger([paid("Synthetic Ali", 2_500, on: day(2)), paid("Synthetic Ali", 500, incoming: false, on: day(3))]).people[0].isSettled)
    }

    @Test func tooMuchForOneLoanCoversTheRest() {
        func person(_ sen: Int) -> PaybackLedger.Person {
            let loan = Debt(person: "Synthetic Ali", direction: .lent, amountSen: 1_000, date: day(0), payments: [Debt.Payment(amountSen: sen, date: day(2))])
            return PaybackLedger(debts: [loan], bills: [paidFor("Synthetic Ali", 300, on: day(1))], payments: [], transactions: []).people[0]
        }
        #expect(person(1_000).netSen == 300 && person(1_200).netSen == 100 && person(2_000).netSen == -700)
        #expect(person(2_000).entries.allSatisfy { $0.leftSen == 0 })
    }

    @Test func peopleStayApart() {
        var bill = paidFor("Synthetic Ali", 1_000, mine: 1_000, on: day(0))
        bill.totalSen = 3_000; bill.people[0].paidSen = 3_000
        bill.people.append(BillPerson(name: "Synthetic Abu", amountSen: 1_000))
        let ledger = PaybackLedger(debts: [], bills: [bill, paidBy("Synthetic Abu", 2_500, on: day(1))], payments: [paid("Synthetic Ali", 400, on: day(2))], transactions: [])
        #expect((ledger.collectSen, ledger.oweSen) == (600, 1_500))
        #expect(ledger.open.map(\.name) == ["Synthetic Abu", "Synthetic Ali"] && ledger.people.map(\.name) == ["Synthetic Ali", "Synthetic Abu"])
        #expect(PaybackLedger(debts: [], bills: [], payments: [], transactions: []).people.isEmpty)
    }

    @Test func aNameIsAPersonOnEveryPhone() {
        let renamed = Debt(person: "Synthetic Ali", personID: PaybackLedger.id(of: "Synthetic Old"), direction: .lent, amountSen: 100, date: day(0))
        let ledger = PaybackLedger(debts: [renamed], bills: [], payments: [], transactions: [])
        #expect(ledger.payee(named: " synthetic ali") == ledger.people[0].payee)
        #expect(ledger.payee(named: "Synthetic Abu").id == PaybackLedger.id(of: "SYNTHETIC ABU"))
        // Somebody new with the old name isn't the one who was renamed.
        #expect(ledger.payee(named: "Synthetic Old").id != renamed.personID)
        #expect(PaybackLedger.id(of: " Synthétic ALI ").uuidString == "\(UUID(stable: "person|synthetic ali"))")
    }

    @Test func sameJSONAsAndroid() throws {
        let text = #"{"amountSen":1500,"date":819820800,"id":"11111111-2222-4333-8444-55555555AAAA","incoming":true,"person":"Synthetic Ali","personID":"11111111-2222-4333-8444-55555555BBBB"}"#
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(try JSONDecoder().decode(PersonPayment.self, from: Data(text.utf8))), as: UTF8.self) == text)
    }
}

@MainActor @Suite("Paybacks in the store", .serialized) struct PaybackStoreTests {
    let server = FakeServer(), clock = Clock()

    private func person(_ phone: Phone, _ name: String = "Synthetic Ali") throws -> PaybackLedger.Person {
        try #require(try phone.repo.paybacks().people.first { $0.name == name })
    }

    @Test func aBankTransferSettlesAndCountsAgainWhenItIsTakenOut() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic Bank", provider: .ryt, startingBalanceSen: 10_000)
        var bill = SharedBill(title: "Synthetic lunch", date: clock.time, totalSen: 2_000, method: .uneven,
                              people: [BillPerson(name: "Me", isMe: true, amountSen: 800, paidSen: 2_000), BillPerson(name: "Synthetic Ali", amountSen: 1_200)], accountID: bank.id)
        bill = try repo.saveSharedBill(bill)
        try repo.saveDebt(Debt(person: "synthetic ali", direction: .lent, amountSen: 300, date: clock.time), accountID: nil)
        #expect(try repo.paybacks().people.count == 1 && person(phone).netSen == 1_500)
        #expect(bill.people[1].personID == PaybackLedger.id(of: "Synthetic Ali"))

        let alert = try phone.bankAlert(bank, sen: 1_500, .income, merchant: "SYNTHETIC ALI BIN SYNTHETIC", at: clock.time, method: .bankTransfer)
        #expect(Ledger.totals(for: try repo.transactions(), inMonthOf: clock.time) == MonthTotals(spendingSen: 800, incomeSen: 1_500))
        try repo.settleUp(with: "Synthetic Ali", incoming: true, amountSen: 0, date: clock.time, accountID: nil, transactionID: alert.id)
        let linked = try #require(try repo.transactions().first { $0.id == alert.id })
        #expect(linked.extra.detail == CategoryRules.repayment && linked.merchant == alert.merchant)
        #expect(Ledger.totals(for: try repo.transactions(), inMonthOf: clock.time) == MonthTotals(spendingSen: 800, incomeSen: 0))
        #expect(try repo.balanceSen(for: bank.id) == 9_500 && person(phone).isSettled)
        #expect(throws: PeopleProblem.self) { try repo.settleUp(with: "Synthetic Abu", incoming: true, amountSen: 0, date: clock.time, accountID: nil, transactionID: alert.id) }
        #expect(throws: PeopleProblem.debtRow) {
            try repo.updateTransaction(id: alert.id, TransactionDraft(type: .expense, amountSen: 1_500, occurredAt: clock.time, accountID: bank.id))
        }

        try repo.remove(try #require(try person(phone).entries.first { $0.transaction?.id == alert.id }))
        #expect(Ledger.totals(for: try repo.transactions(), inMonthOf: clock.time) == MonthTotals(spendingSen: 800, incomeSen: 1_500))
        #expect(try repo.transactions().first { $0.id == alert.id }?.extra.isBetweenPeople == false)
        #expect(try person(phone).netSen == 1_500)
        withExtendedLifetime(phone) {}
    }

    @Test func takenOutItHasItsOwnCategoryAgain() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        let transport = try #require(try repo.categories().pick(named: "Transport", detail: "Fuel"))
        for chosen in [true, false] {
            let row = try phone.bankAlert(bank, sen: 500, merchant: "SYNTHETIC XQZ", at: clock.time, method: .bankTransfer)
            if chosen {
                var extra = row.extra
                extra.take(transport)
                try repo.updateTransaction(id: row.id, TransactionDraft(type: .expense, amountSen: 500, occurredAt: clock.time, accountID: bank.id,
                                                                        categoryID: transport.categoryID, merchant: row.merchant, extra: extra))
            }
            try repo.settleUp(with: "Synthetic Ali", incoming: false, amountSen: 0, date: clock.time, accountID: nil, transactionID: row.id)
            try repo.remove(try #require(try person(phone).entries.first))
            let now = try #require(try repo.transactions().first { $0.id == row.id })
            #expect(now.extra.before == nil && now.extra.detail != CategoryRules.repayment)
            if chosen { #expect(now.categoryID == transport.categoryID && now.extra.detail == "Fuel") }
        }
        withExtendedLifetime(phone) {}
    }

    @Test func aLoanFromABankRowKeepsTheRow() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic Bank", provider: .ryt, startingBalanceSen: 10_000)
        let row = try phone.bankAlert(bank, sen: 2_000, merchant: "SYNTHETIC ALI", at: clock.time, method: .bankTransfer)
        var loan = Debt(person: "Synthetic Ali", direction: .lent, amountSen: 1, date: clock.time)
        try repo.saveDebt(loan, accountID: nil, transactionID: row.id)
        #expect(try person(phone).netSen == 2_000 && repo.balanceSen(for: bank.id) == 8_000)
        #expect(try repo.transactions().reduce(0) { $0 + $1.spendingSen } == 0)
        // An edit of the loan never changes what the bank said.
        loan = try #require(try repo.items(Debt.self).first)
        let due = Date(timeIntervalSinceReferenceDate: 822_000_000)
        loan.amountSen = 5; loan.dueDate = due
        try repo.saveDebt(loan, accountID: nil)
        #expect(try person(phone).netSen == 2_000)
        #expect(try person(phone).dueDate == due)
        loan.direction = .borrowed
        #expect(throws: PeopleProblem.debtRow) { try repo.saveDebt(loan, accountID: nil) }
        try repo.deleteDebt(id: loan.id, withTransactions: true)
        #expect(try repo.transactions().map(\.spendingSen) == [2_000] && repo.paybacks().people.isEmpty)
        withExtendedLifetime(phone) {}
    }

    @Test func newRecordsMoveOnlyTheAccount() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        try repo.saveSharedBill(SharedBill(title: "Synthetic dinner", date: clock.time, totalSen: 900, method: .uneven,
                                           people: [BillPerson(name: "Me", isMe: true, amountSen: 900), BillPerson(name: "Synthetic Ali", paidSen: 900)]))
        #expect(try person(phone).netSen == -900 && repo.transactions().map(\.spendingSen) == [900])
        try repo.settleUp(with: "Synthetic Ali", incoming: false, amountSen: 500, date: clock.time, accountID: bank.id)
        try repo.settleUp(with: "Synthetic Ali", incoming: false, amountSen: 400, date: clock.time, accountID: nil)
        #expect(try person(phone).isSettled && repo.balanceSen(for: bank.id) == -500)
        #expect(try repo.transactions().reduce(0) { $0 + $1.spendingSen } == 900)
        for entry in try person(phone).entries where entry.isPayment { try repo.remove(entry) }
        #expect(try person(phone).netSen == -900 && repo.balanceSen(for: bank.id) == 0)
        withExtendedLifetime(phone) {}
    }

    @Test func renamingJoinsTwoPeopleOnBothPhones() async throws {
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await a.logIn(); try await b.logIn()
        let bank = try a.repo.createAccount(name: "Synthetic Bank", provider: .ryt)
        try a.repo.saveDebt(Debt(person: "Synthetic Ali", direction: .lent, amountSen: 700, date: clock.time), accountID: bank.id)
        try a.repo.saveSharedBill(SharedBill(title: "Synthetic", date: clock.time, totalSen: 300, method: .uneven,
                                             people: [BillPerson(name: "Me", isMe: true, paidSen: 300), BillPerson(name: "Synthetic Al", amountSen: 300)], accountID: bank.id))
        try a.repo.settleUp(with: "Synthetic Al", incoming: true, amountSen: 100, date: clock.time, accountID: bank.id)
        try a.repo.settleUp(with: "Synthetic Al", incoming: true, amountSen: 50, date: clock.time, accountID: nil)
        try a.repo.renamePerson(try person(a, "Synthetic Al").payee, to: "synthetic ali")
        await a.engine.sync(); await b.engine.sync()
        for phone in [a, b] {
            let people = try phone.repo.paybacks().people
            #expect(people.count == 1 && people[0].netSen == 850 && people[0].id == PaybackLedger.id(of: "Synthetic Ali"))
        }
        // The other phone pays back at the same time as this one: both count.
        try a.repo.settleUp(with: "synthetic ali", incoming: true, amountSen: 50, date: clock.time, accountID: nil)
        try b.repo.settleUp(with: "synthetic ali", incoming: true, amountSen: 800, date: clock.time, accountID: nil)
        await a.engine.sync(); await b.engine.sync(); await a.engine.sync()
        for phone in [a, b] { #expect(try phone.repo.paybacks().people.allSatisfy(\.isSettled)) }
        withExtendedLifetime((a, b)) {}
    }

    @Test func aFriendsTransferIsNeverAnOwnTransfer() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic Bank", provider: .ryt), other = try repo.createAccount(name: "Synthetic Other", provider: .gxbank)
        let came = try phone.bankAlert(bank, sen: 1_000, .income, merchant: "SYNTHETIC ALI", at: clock.time, method: .bankTransfer)
        try repo.settleUp(with: "Synthetic Ali", incoming: true, amountSen: 0, date: clock.time, accountID: nil, transactionID: came.id)
        _ = try phone.bankAlert(other, sen: 1_000, .expense, merchant: "SYNTHETIC SHOP", at: clock.time, method: .bankTransfer)
        #expect(try phone.confirmed().map(\.type).contains(.transfer) == false && phone.confirmed().count == 2)
        withExtendedLifetime(phone) {}
    }
}
