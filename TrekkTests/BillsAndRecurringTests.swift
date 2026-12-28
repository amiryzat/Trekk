import Foundation
import Testing
@testable import Trekk

/// Every name and amount is synthetic. The same rules are tested on Android in BillsAndRecurringTest.
@MainActor @Suite("Bills and recurring items") struct BillsAndRecurringTests {
    private let clock = Clock()  // Friday 15 January 2027 in Kuala Lumpur
    private func day(_ month: Int, _ day: Int, _ year: Int = 2027) -> Date {
        Ledger.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }
    private func item(_ account: Trekk.Account, _ cycle: RepeatCycle, from date: Date, _ type: TransactionType = .expense, sen: Int = 1_000) -> RecurringTransaction {
        var item = RecurringTransaction(id: UUID(), type: type, amountSen: sen, accountID: account.id, dayOfMonth: 1, nextDueDate: date,
                                        isActive: true, createdAt: .now, updatedAt: .now)
        item.extra.cycle = cycle.rawValue
        return item
    }

    @Test func changingAmountIsAskedForAndNeverRecordedByItself() throws {
        let phone = try Phone(FakeServer(), clock: clock); let repo = phone.repo
        try withExtendedLifetime(phone) {
            let bank = try repo.createAccount(name: "Synthetic", provider: .ryt)
            var bill = Subscription(name: "Synthetic power", amountSen: 9_000, nextBillingDate: day(1, 10), showsInBills: true, payment: .automatic, accountID: bank.id)
            bill.extra.varies = true
            #expect(!bill.isAutomatic)
            try repo.saveSubscription(bill)
            try repo.generateDueSubscriptionPayments()
            #expect(try phone.confirmed().isEmpty)
            #expect(throws: (any Error).self) { try repo.tickSubscriptionBill(id: bill.id, billingDate: day(1, 10)) }
            let paid = try #require(try repo.tickSubscriptionBill(id: bill.id, billingDate: day(1, 10), amountSen: 7_777))
            #expect(paid.amountSen == 7_777)
            try repo.deleteTransaction(id: paid.id)
            #expect(try phone.confirmed().isEmpty)
        }
    }

    @Test func existingExpenseIsLinkedAndUnlinkedWithoutChangingTheBalance() throws {
        let phone = try Phone(FakeServer(), clock: clock)
        let repo = phone.repo
        try withExtendedLifetime(phone) {
            let bank = try repo.createAccount(name: "Synthetic", provider: .ryt)
            let due = day(1, 15)
            let expense = try repo.addTransaction(TransactionDraft(type: .expense, amountSen: 5_000, occurredAt: due,
                                                                   accountID: bank.id, merchant: "Synthetic power", note: "Receipt kept"))
            let bill = Subscription(name: "Synthetic power", amountSen: 5_000, nextBillingDate: due,
                                    showsInBills: true, payment: .automatic, accountID: bank.id)
            try repo.saveSubscription(bill)
            try repo.generateDueSubscriptionPayments()
            #expect(try phone.confirmed().map(\.id) == [expense.id])
            #expect(throws: LoggedPaymentFound.self) { try repo.tickSubscriptionBill(id: bill.id, billingDate: due) }
            let linked = try repo.tickSubscriptionBill(id: bill.id, billingDate: due, logged: .this(expense.id))
            #expect(linked?.subscriptionPayment?.billingDate == due)
            #expect(try repo.balanceSen(for: bank.id) == -5_000)
            try repo.undoSubscriptionPayment(id: expense.id)
            let source = try #require(try phone.confirmed().first)
            #expect(source.note == "Receipt kept" && source.subscriptionPayment == nil)
            #expect(try repo.balanceSen(for: bank.id) == -5_000)
        }
    }

    @Test func nothingFallsDueAfterTheEndDate() throws {
        let phone = try Phone(FakeServer(), clock: clock); let repo = phone.repo
        try withExtendedLifetime(phone) {
            let bank = try repo.createAccount(name: "Synthetic", provider: .ryt)
            var rent = Subscription(name: "Synthetic rent", amountSen: 5_000, nextBillingDate: day(11, 5, 2026), showsInBills: true, payment: .automatic, accountID: bank.id)
            rent.extra.endsOn = day(12, 31, 2026)
            try repo.saveSubscription(rent)
            try repo.generateDueSubscriptionPayments()
            #expect(try phone.confirmed().compactMap(\.occurredAt).sorted() == [day(11, 5, 2026), day(12, 5, 2026)])
            rent.nextBillingDate = day(1, 5)
            #expect(rent.hasEnded(by: day(1, 15)))
            #expect(rent.billingDates(through: day(12, 31)).isEmpty)
            #expect(Subscription.monthlyTotal(for: [rent], now: day(1, 15)) == 0)
        }
    }

    @Test func plainMonthlyKeepsItsIDsAndOthersAreStoredInactive() throws {
        let phone = try Phone(FakeServer(), clock: clock); let repo = phone.repo
        try withExtendedLifetime(phone) {
            let bank = try repo.createAccount(name: "Synthetic", provider: .ryt)
            let monthly = item(bank, .monthly, from: day(12, 31, 2026))
            try repo.saveRecurring(monthly); try repo.generateDueRecurringTransactions()
            #expect(try phone.confirmed().map(\.id) == [UUID(stable: "recurring|\(monthly.id.uuidString)|\(Int(day(12, 31, 2026).timeIntervalSince1970))")])
            var saved = try #require(try repo.recurringTransactions().first)
            #expect(saved.isActive && saved.isRunning && saved.extra.active == nil && saved.nextDueDate == day(1, 31))
            let weekly = item(bank, .weekly, from: day(1, 1), sen: 7)
            try repo.saveRecurring(weekly)
            saved = try #require(try repo.recurringTransactions().first { $0.id == weekly.id })
            #expect(!saved.isActive && saved.isRunning)  // older versions would record it monthly
        }
    }

    @Test func everyCycleCatchesUpTheSameOnTwoPhones() throws {
        let ids = try (0..<2).map { _ in
            let phone = try Phone(FakeServer(), clock: clock); let repo = phone.repo
            return try withExtendedLifetime(phone) {
                let a = try repo.createAccount(name: "Synthetic A", provider: .ryt, startingBalanceSen: 100_000)
                let b = try repo.createAccount(name: "Synthetic B", provider: .gxbank)
                var daily = item(a, .daily, from: day(1, 1)); daily.id = UUID(stable: "daily"); daily.extra.skipDays = [6, 7]
                var move = item(a, .fortnightly, from: day(1, 1), .transfer, sen: 500); move.id = UUID(stable: "move"); move.extra.destinationAccountID = b.id
                try repo.saveRecurring(daily); try repo.saveRecurring(move)
                try repo.generateDueRecurringTransactions(); try repo.generateDueRecurringTransactions()
                let rows = try phone.confirmed()
                #expect(rows.filter { $0.type == .expense }.count == 11)  // the weekdays from Friday 1 to Friday 15 January
                #expect(rows.filter { $0.type == .transfer }.compactMap(\.occurredAt).sorted() == [day(1, 1), day(1, 15)])
                #expect(rows.filter { $0.type == .transfer }.allSatisfy { $0.destinationAccountID == b.id })
                return Set(rows.map(\.id))
            }
        }
        #expect(ids[0] == ids[1])
    }

    @Test func pausedTimeIsNotRecordedAfterwards() throws {
        let phone = try Phone(FakeServer(), clock: clock); let repo = phone.repo
        try withExtendedLifetime(phone) {
            let bank = try repo.createAccount(name: "Synthetic", provider: .ryt)
            let weekly = item(bank, .weekly, from: day(1, 15))
            try repo.saveRecurring(weekly, running: false)
            clock.time = day(2, 10)  // a Wednesday
            try repo.generateDueRecurringTransactions()
            #expect(try phone.confirmed().isEmpty)
            let stored = try #require(try repo.recurringTransactions().first)
            #expect(!stored.isRunning)
            try repo.saveRecurring(stored); try repo.generateDueRecurringTransactions()
            #expect(try phone.confirmed().isEmpty)
            #expect(try repo.recurringTransactions().first?.nextDueDate == day(2, 12))
        }
    }

    @Test func monthlyAverage() {
        let bank = Trekk.Account(id: UUID(), name: "Synthetic", provider: .ryt, startingBalanceSen: 0, createdAt: .now, updatedAt: .now)
        var daily = item(bank, .daily, from: day(1, 1), sen: 100)
        daily.setRunning(true)
        #expect(daily.monthlySen == 3_042)  // 100 × 365 ÷ 12
        daily.extra.skipDays = [6, 7]
        #expect(daily.monthlySen == 2_173)
        #expect(daily.nextDate(after: day(1, 15)) == day(1, 18))
    }
}
