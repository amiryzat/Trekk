import Foundation
import SwiftData
import Testing
@testable import Trekk

/// All data here is synthetic. Rates are the versioned defaults in `PayLaterRule`, not real user statements.
private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
    Ledger.calendar.date(from: DateComponents(year: year, month: month, day: day))!
}

@Suite("PayLater maths")
struct PayLaterMathTests {
    @Test func splitAlwaysSumsToTheTotal() {
        #expect(PayLaterMath.split(10_900, into: 6) == [1_816, 1_816, 1_816, 1_816, 1_816, 1_820])
        for total in [1, 99, 10_000, 123_457] {
            for count in 1...12 { #expect(PayLaterMath.split(total, into: count).reduce(0, +) == total) }
        }
    }

    @Test func spaylaterEstimateMatchesTheNominalExample() {
        // Synthetic RM100 over 6 months at 1.5% per month: RM9.00 profit, as in the provider's FAQ example.
        let rule = PayLaterRule.spaylater2026
        let charges = PayLaterMath.estimatedCharges(financedSen: 10_000, tenure: 6,
            monthlyRateBasisPoints: rule.monthlyRateBasisPoints, taxBasisPoints: rule.taxBasisPoints, free: false)
        #expect(charges.feeSen == 900)
        #expect(charges.taxSen == 0)
        #expect(PayLaterMath.estimatedCharges(financedSen: 10_000, tenure: 1, monthlyRateBasisPoints: 150,
                                              taxBasisPoints: 0, free: rule.freeTenures.contains(1)).feeSen == 0)
    }

    @Test func tiktokEstimateAddsSSTOnTheFeeOnly() {
        let charges = PayLaterMath.estimatedCharges(financedSen: 10_000, tenure: 3, monthlyRateBasisPoints: 150,
                                                    taxBasisPoints: 800, free: false)
        #expect(charges.feeSen == 450)
        #expect(charges.taxSen == 36)
    }

    /// What each provider asks by itself, and when it takes the money. Figures from the sources in `PayLaterRule`. Android has the same cases.
    @Test func providerDefaults() {
        let bought = day(2026, 12, 23)
        func total(_ provider: PayLaterProvider, _ tenure: Int) -> Int {
            let sum = PayLaterChargeChoice.usual(provider, tenure: tenure).charges(
                financedSen: 100_000, tenure: tenure, taxBasisPoints: PayLaterRule.latest(for: provider)?.taxBasisPoints ?? 0, provider: provider)
            return sum.feeSen + sum.taxSen
        }
        #expect([1, 3, 6].map { total(.spaylater, $0) } == [0, 0, 9_000])
        #expect(total(.tiktok, 3) == 4_860)
        #expect([3, 6].map { total(.atome, $0) } == [0, 9_000])
        #expect([1, 4].map { total(.grab, $0) } == [0, 6_000])
        #expect(total(.lazada, 1) == 1_500)
        #expect(total(.boost, 3) == 8_500)  // RM1,085 in all, as its own example
        #expect(PayLaterChargeChoice(mode: .perMonth, rateBasisPoints: 0).charges(financedSen: 9_999, tenure: 3, taxBasisPoints: 0, provider: .boost).feeSen == 500)
        #expect(total(.custom, 12) == 0)
        func first(_ provider: PayLaterProvider, _ tenure: Int) -> Date { PayLaterMath.firstDue(provider, purchase: bought, tenure: tenure, account: nil) }
        #expect(first(.atome, 3) == day(2026, 12, 24))
        #expect([first(.grab, 4), first(.grab, 1)] == [bought, day(2027, 1, 23)])
        #expect(first(.tiktok, 12) == day(2027, 1, 10))
        let steps = PayLaterMath.schedule(total: 300, count: 3, firstDue: bought, every: 30)
        #expect(steps.map(\.dueDate) == [bought, day(2027, 1, 22), day(2027, 2, 21)])
        #expect(PayLaterMath.daysApart(steps, .atome) == 30)
        #expect(PayLaterMath.daysApart(PayLaterMath.schedule(total: 300, count: 3, firstDue: bought), .atome) == nil)  // a monthly plan from before stays monthly
        #expect([PayLaterProvider.grab, .atome, .lazada, .boost].map { PayLaterMath.possibleLateCharge(provider: $0, unpaidSen: 5_000) } == [1_000, 2_300, 3_000, nil])
        for provider in PayLaterProvider.allCases { #expect(provider.tenures.contains(provider.offered(3))) }
    }

    @Test func monthEndDueDatesClampWithoutDrifting() {
        #expect(PayLaterMath.monthlyDates(from: day(2027, 1, 31), count: 3) == [day(2027, 1, 31), day(2027, 2, 28), day(2027, 3, 31)])
    }

    @Test func tiktokCyclesGiveTheFirstDueDate() {
        #expect(PayLaterMath.firstDueDate(purchase: day(2026, 12, 5), billingDay: 1, dueDay: 10) == day(2027, 1, 10))
        #expect(PayLaterMath.firstDueDate(purchase: day(2026, 12, 5), billingDay: 21, dueDay: 1) == day(2027, 1, 1))
        #expect(PayLaterMath.firstDueDate(purchase: day(2026, 12, 21), billingDay: 21, dueDay: 1) == day(2027, 2, 1))
    }

    @Test func refundSpreadsOverFutureInstalmentsAndKeepsTheTotal() {
        let schedule = PayLaterMath.schedule(total: 3_000, count: 3, firstDue: day(2027, 1, 10))
        let refund = PayLaterAdjustment(kind: .refund, date: day(2027, 1, 20), principalDeltaSen: -1_001, feeDeltaSen: 0)
        let lines = PayLaterMath.apply([refund], to: schedule)
        #expect(lines[0].amountSen == 1_000)  // already billed before the refund
        #expect(lines.reduce(0) { $0 + $1.amountSen } == 3_000 - 1_001)
        let cancel = PayLaterAdjustment(kind: .cancellation, date: day(2027, 3, 20), principalDeltaSen: -3_000, feeDeltaSen: 0)
        #expect(PayLaterMath.apply([cancel], to: schedule).allSatisfy { $0.amountSen == 0 })
    }

    @Test func editingKeepsInstalmentsAlreadyBilled() {
        let original = PayLaterMath.schedule(total: 3_000, count: 3, firstDue: day(2027, 1, 10))
        // Nothing changed: the leftover sen stay on the last instalment, also after one that was saved shared out.
        var shared = PayLaterMath.schedule(total: 968, count: 6, firstDue: day(2026, 9, 1))
        for i in 4...5 { shared[i].amountSen = 162 }
        #expect(PayLaterMath.rebuild(existing: shared, total: 968, count: 6, firstDue: day(2026, 9, 1), today: day(2027, 1, 1))?.map(\.amountSen) == [161, 161, 161, 161, 161, 163])

        let rebuilt = PayLaterMath.rebuild(existing: original, total: 4_000, count: 3, firstDue: day(2027, 1, 10),
                                           today: day(2027, 2, 1))
        #expect(rebuilt?.map(\.amountSen) == [1_000, 1_500, 1_500])
        #expect(PayLaterMath.rebuild(existing: original, total: 4_000, count: 3, firstDue: day(2027, 1, 10),
                                     today: day(2027, 6, 1)) == nil)
    }

    @Test func paymentsClearTheOldestInstalmentFirst() {
        let account = UUID()
        var first = PayLaterPurchase(accountID: account, item: "Synthetic A")
        first.schedule = PayLaterMath.schedule(total: 2_000, count: 2, firstDue: day(2027, 1, 10))
        var second = PayLaterPurchase(accountID: account, item: "Synthetic B")
        second.schedule = PayLaterMath.schedule(total: 900, count: 1, firstDue: day(2027, 1, 10))
        let payments = [PayLaterPayment(id: UUID(), accountID: account, date: day(2027, 1, 12), amountSen: 1_500)]
        let ledger = PayLaterLedger(purchases: [first, second], payments: payments)

        #expect(ledger.outstandingSen == 2_900 - 1_500)
        let january = ledger.bills.first!
        #expect(january.totalSen == 1_900)  // two purchases, one monthly bill
        #expect(january.status(today: day(2027, 1, 13)) == .overdue)
        #expect(ledger.bills[1].status(today: day(2027, 1, 13)) == .upcoming)

        let paidLate = PayLaterLedger(purchases: [first, second], payments: payments + [
            PayLaterPayment(id: UUID(), accountID: account, date: day(2027, 1, 13), amountSen: 2_000)])
        #expect(paidLate.bills[0].status(today: day(2027, 1, 14)) == .paidLate)
        #expect(paidLate.creditSen[account] == 600)
        #expect(paidLate.outstandingSen == 0)
    }

    @Test func lateChargesFollowEachProvidersDescription() {
        #expect(PayLaterMath.possibleLateCharge(provider: .spaylater, unpaidSen: 900) == 900)
        #expect(PayLaterMath.possibleLateCharge(provider: .spaylater, unpaidSen: 2_000) == 1_000)
        #expect(PayLaterMath.possibleLateCharge(provider: .tiktok, unpaidSen: 50) == 1_000)
        #expect(PayLaterMath.possibleLateCharge(provider: .custom, unpaidSen: 2_000) == nil)
    }
}

@Suite("Cash forecast")
struct CashForecastTests {
    @Test func findsShortfallBeforePaydayEvenWhenTheMonthEndsPositive() {
        let events = [
            CashEvent(date: day(2027, 1, 10), amountSen: -60_000, label: "Synthetic bill", kind: .confirmed),
            CashEvent(date: day(2027, 1, 25), amountSen: 300_000, label: "Synthetic salary", kind: .confirmed),
        ]
        let forecast = CashForecast(today: day(2027, 1, 1), startBalanceSen: 50_000, events: events,
                                    essentialMonthlySen: 0, bufferSen: 10_000, horizonDays: 31)
        #expect(forecast.endBalanceSen == 290_000)
        #expect(forecast.shortfalls.first == day(2027, 1, 10))
        #expect(forecast.lowest?.balanceSen == -10_000)
    }

    @Test func essentialSpendingSumsExactlyPerMonth() {
        let forecast = CashForecast(today: day(2027, 2, 1), startBalanceSen: 0, events: [],
                                    essentialMonthlySen: 100_001, bufferSen: 0, horizonDays: 28)
        #expect(forecast.endBalanceSen == -100_001)
    }
}

@MainActor
@Suite("PayLater repository")
struct PayLaterRepositoryTests {
    final class Clock { var now = day(2027, 1, 5) }

    private func makeRepo() throws -> (Repository, Clock) {
        let container = try Store.container(inMemory: true)
        retainedPayLaterContainers.append(container)
        let clock = Clock()
        // Own settings, so the one-time migration flag never leaks between tests or runs.
        let defaults = UserDefaults(suiteName: "trekk.paylater.tests.\(UUID().uuidString)")!
        return (Repository(context: container.mainContext, now: { clock.now }, defaults: defaults), clock)
    }

    private func setUp() throws -> (Repository, Clock, bank: Account, payLater: Account, purchase: PayLaterPurchase) {
        let (repo, clock) = try makeRepo()
        let bank = try repo.createAccount(name: "Synthetic bank", provider: .ryt, startingBalanceSen: 100_000)
        let payLater = try repo.createPayLaterAccount(name: "Synthetic SPayLater", settings: PayLaterAccount(
            id: UUID(), provider: .spaylater, creditLimitSen: 200_000, availableLimitSen: 150_000,
            billingDay: 1, dueDay: 10, remindersOn: false, reminderDaysBefore: 3))
        var purchase = PayLaterPurchase(accountID: payLater.id, item: "Synthetic phone", purchaseDate: day(2027, 1, 2))
        purchase.originalPriceSen = 33_000
        purchase.discountSen = 1_000
        purchase.downPaymentSen = 2_000
        purchase.downPaymentAccountID = bank.id
        purchase.schedule = PayLaterMath.schedule(total: 31_350, count: 3, firstDue: day(2027, 1, 10))
        purchase = try repo.savePayLaterPurchase(purchase)
        return (repo, clock, bank, payLater, purchase)
    }

    @Test func onlyPaidInstalmentsAndTheDownPaymentCountAsSpending() throws {
        let (repo, clock, bank, payLater, purchase) = try setUp()
        // Adding the plan records only the RM20 down payment; the RM313.50 on PayLater isn't spent yet.
        #expect(Ledger.totals(for: try repo.transactions(), inMonthOf: day(2027, 1, 2)).spendingSen == 2_000)
        #expect(try repo.transactions().count == 1)
        #expect(purchase.extraCostSen == 1_350)

        clock.now = day(2027, 1, 9)
        let payment = try repo.recordPayLaterPayment(accountID: payLater.id, fromAccountID: bank.id, amountSen: 10_450,
                                                     date: day(2027, 1, 9), note: nil)
        #expect(payment.type == .expense)
        #expect(payment.payLaterPurchaseID == purchase.id)
        #expect(Ledger.totals(for: try repo.transactions(), inMonthOf: day(2027, 1, 2)).spendingSen == 2_000 + 10_450)
        #expect(try repo.balanceSen(for: bank.id) == 100_000 - 2_000 - 10_450)
        #expect(try repo.payLaterLedger().outstandingSen == 31_350 - 10_450)

        #expect(throws: RepositoryError.duplicatePayment) {
            try repo.recordPayLaterPayment(accountID: payLater.id, fromAccountID: bank.id, amountSen: 10_450,
                                           date: day(2027, 1, 9), note: nil)
        }
    }

    @Test func editingAPurchaseKeepsPaymentsAndLinkedRecordsInStep() throws {
        let (repo, clock, bank, payLater, purchase) = try setUp()
        clock.now = day(2027, 1, 9)
        let payment = try repo.recordPayLaterPayment(accountID: payLater.id, fromAccountID: bank.id, amountSen: 10_450,
                                                     date: day(2027, 1, 9), note: nil)
        clock.now = day(2027, 1, 20)
        var edited = purchase
        edited.schedule = try #require(PayLaterMath.rebuild(existing: purchase.schedule, total: 32_000, count: 3,
                                                            firstDue: day(2027, 1, 10), today: clock.now))
        try repo.savePayLaterPurchase(edited)

        #expect(try repo.transactions().contains { $0.id == payment.id && $0.amountSen == 10_450 })
        #expect(try repo.payLaterLedger().outstandingSen == 32_000 - 10_450)
        #expect(throws: RepositoryError.linkedToPayLater) {
            try repo.deleteTransaction(id: try #require(purchase.downPaymentTransactionID))
        }
    }

    @Test func refundsReduceWhatIsOwedWithoutTouchingSpending() throws {
        let (repo, _, _, _, purchase) = try setUp()
        try repo.addPayLaterAdjustment(purchaseID: purchase.id, PayLaterAdjustment(
            kind: .refund, date: day(2027, 1, 6), principalDeltaSen: -5_000, feeDeltaSen: -200))
        #expect(try repo.payLaterLedger().outstandingSen == 31_350 - 5_200)
        #expect(Ledger.totals(for: try repo.transactions(), inMonthOf: day(2027, 1, 2)).spendingSen == 2_000)

        // Deleting the plan keeps the down payment that really left the bank.
        try repo.deletePayLaterPurchase(id: purchase.id)
        #expect(try repo.transactions().count == 1)
        #expect(try repo.payLaterLedger().outstandingSen == 0)
    }

    /// The down payment and every payment carry the plan's subcategory. One the user gave a single payment stays until the plan's own changes.
    @Test func paymentsCarryTheSubcategoryOfThePlan() throws {
        let (repo, clock, bank, payLater, purchase) = try setUp()
        try repo.seedDefaultCategoriesIfNeeded()
        let transport = try #require(try repo.categories().first { $0.name == "Transport" })
        let fuel = try #require(transport.choices.first), other = try #require(transport.choices.last)
        var plan = purchase
        plan.pick = CategoryPick(transport, fuel)
        plan.chargeMode = .none
        plan = try repo.savePayLaterPurchase(plan)
        func stored() throws -> PayLaterPurchase { try #require(try repo.payLaterPurchases().first { $0.id == plan.id }) }
        #expect(try stored().pick == CategoryPick(transport, fuel))
        #expect(PayLaterChargeChoice.saved(try stored(), .tiktok).mode == .none)
        #expect(try repo.transactions().map { CategoryPick($0.categoryID, $0.extra) } == [CategoryPick(transport, fuel)])

        clock.now = day(2027, 1, 9)
        let payment = try repo.recordPayLaterPayment(accountID: payLater.id, fromAccountID: bank.id, amountSen: 10_450, date: clock.now, note: nil)
        #expect(CategoryPick(payment.categoryID, payment.extra) == CategoryPick(transport, fuel))
        let model = try #require(try repo.transactionModel(payment.id))
        model.take(CategoryPick(transport, other))
        plan = try repo.savePayLaterPurchase(try stored())
        #expect(try repo.transactionModel(payment.id)?.pick == CategoryPick(transport, other))
        plan.pick = CategoryPick(main: transport.id)
        try repo.savePayLaterPurchase(plan)
        #expect(try repo.transactions().allSatisfy { CategoryPick($0.categoryID, $0.extra) == CategoryPick(main: transport.id) })
    }

    @Test func aBillPaymentIsSplitIntoOneExpensePerPlan() throws {
        let (repo, clock, bank, payLater, purchase) = try setUp()
        var second = PayLaterPurchase(accountID: payLater.id, item: "Synthetic case", purchaseDate: day(2027, 1, 3))
        second.originalPriceSen = 3_000
        second.schedule = PayLaterMath.schedule(total: 3_000, count: 1, firstDue: day(2027, 1, 10))
        second = try repo.savePayLaterPurchase(second)
        clock.now = day(2027, 1, 9)
        try repo.recordPayLaterPayment(accountID: payLater.id, fromAccountID: bank.id, amountSen: 10_450 + 3_000,
                                       date: day(2027, 1, 9), note: nil)
        let payments = try repo.transactions().filter { $0.payLaterPurchaseID != nil }
        #expect(Set(payments.compactMap(\.payLaterPurchaseID)) == [purchase.id, second.id])
        #expect(payments.reduce(0) { $0 + ($1.amountSen ?? 0) } == 13_450)
        #expect(try repo.payLaterLedger().bills.first?.remainingSen == 0)
    }

    @Test func olderDataMovesToPaidAsSpentOnce() throws {
        let (repo, _, bank, payLater, purchase) = try setUp()
        // Synthetic data shaped like builds before 65: a whole-plan expense and a transfer repayment.
        let legacyExpense = Transaction(id: UUID(), type: .expense, amountSen: 31_350, occurredAt: day(2027, 1, 2),
                                        accountID: payLater.id, source: .manual, status: .confirmed,
                                        createdAt: day(2027, 1, 2), updatedAt: day(2027, 1, 2))
        let legacyTransfer = Transaction(id: UUID(), type: .transfer, amountSen: 10_450, occurredAt: day(2027, 1, 9),
                                         accountID: bank.id, destinationAccountID: payLater.id, source: .manual,
                                         status: .confirmed, createdAt: day(2027, 1, 9), updatedAt: day(2027, 1, 9))
        repo.context.insert(TransactionModel(legacyExpense))
        repo.context.insert(TransactionModel(legacyTransfer))
        let model = try #require(try repo.payLaterPurchaseModels().first { $0.id == purchase.id })
        var stored = model.value
        stored.expenseTransactionID = legacyExpense.id
        model.update(from: stored)
        try repo.context.save()

        try repo.migratePayLaterToPaidAsSpent()
        try repo.migratePayLaterToPaidAsSpent()
        let transactions = try repo.transactions()
        #expect(!transactions.contains { $0.id == legacyExpense.id })
        #expect(transactions.first { $0.id == legacyTransfer.id }?.type == .expense)
        #expect(Ledger.totals(for: transactions, inMonthOf: day(2027, 1, 2)).spendingSen == 2_000 + 10_450)
        #expect(try repo.payLaterLedger().outstandingSen == 31_350 - 10_450)
        #expect(try repo.balanceSen(for: bank.id) == 100_000 - 2_000 - 10_450)
    }
}

@MainActor
@Suite("Loans & BNPL plans")
struct LoanPlanTests {
    final class Clock { var now = day(2027, 1, 5) }

    private func makeRepo() throws -> (Repository, Clock, Account) {
        let container = try Store.container(inMemory: true)
        retainedPayLaterContainers.append(container)
        let clock = Clock()
        let repo = Repository(context: container.mainContext, now: { clock.now })
        let bank = try repo.createAccount(name: "Synthetic bank", provider: .ryt, startingBalanceSen: 100_000)
        return (repo, clock, bank)
    }

    private func plan(_ repo: Repository, provider: PayLaterProvider, bank: Account, paidBefore: Int = 0,
                      mode: SubscriptionPayment = .onCheck) throws -> PayLaterPurchase {
        let accountID = try repo.payLaterAccountID(for: provider, firstDue: day(2027, 1, 10))
        var purchase = PayLaterPurchase(accountID: accountID, item: "Synthetic plan", purchaseDate: day(2027, 1, 2))
        purchase.originalPriceSen = 30_000
        purchase.schedule = PayLaterMath.schedule(total: 30_000, count: 3, firstDue: day(2027, 1, 10))
        purchase.paidFromAccountID = bank.id
        purchase.paidBeforeCount = paidBefore
        purchase.tracksInBills = true
        purchase.paymentMode = mode
        return try repo.savePayLaterPurchase(purchase)
    }

    @Test func providerAccountIsCreatedOnceAndReused() throws {
        let (repo, _, bank) = try makeRepo()
        let first = try plan(repo, provider: .atome, bank: bank)
        let second = try plan(repo, provider: .atome, bank: bank)
        #expect(first.accountID == second.accountID)
        #expect(try repo.payLaterAccounts().filter { $0.provider == .atome }.count == 1)
        #expect(try repo.accounts().contains { $0.name == "Atome" && $0.provider == .paylater })
    }

    @Test func tickingRecordsAndUntickingRemovesTheInstalmentPayment() throws {
        let (repo, clock, bank) = try makeRepo()
        let purchase = try plan(repo, provider: .spaylater, bank: bank)
        clock.now = day(2027, 1, 9)
        try repo.tickPayLaterInstalment(purchaseID: purchase.id, number: 2)
        let ledger = try repo.payLaterLedger()
        // A tick pays that instalment, not the oldest one.
        #expect(ledger.lines(for: purchase.id).first { $0.number == 2 }?.remainingSen == 0)
        #expect(ledger.lines(for: purchase.id).first { $0.number == 1 }?.remainingSen == 10_000)
        #expect(try repo.balanceSen(for: bank.id) == 90_000)
        try repo.untickPayLaterInstalment(purchaseID: purchase.id, number: 2)
        #expect(try repo.payLaterLedger().remainingSen(for: purchase.id) == 30_000)
        #expect(try repo.balanceSen(for: bank.id) == 100_000)
    }

    @Test func deletingACategoryMovesItsPlansSoTheyCanStillBePaid() throws {
        let (repo, _, bank) = try makeRepo()
        let old = try repo.createCategory(name: "Synthetic old"), new = try repo.createCategory(name: "Synthetic new")
        var purchase = try plan(repo, provider: .spaylater, bank: bank)
        purchase.categoryID = old.id
        purchase = try repo.savePayLaterPurchase(purchase)
        #expect(throws: RepositoryError.inUse(0)) { try repo.deleteCategory(id: old.id) }
        try repo.deleteCategory(id: old.id, reassignment: .to(new.id))
        try repo.tickPayLaterInstalment(purchaseID: purchase.id, number: 1)
        #expect(try repo.transactions().map(\.categoryID) == [new.id])
        try repo.deleteCategory(id: new.id, reassignment: .uncategorised)
        try repo.tickPayLaterInstalment(purchaseID: purchase.id, number: 2)
        #expect(try repo.transactions().allSatisfy { $0.categoryID == nil })
    }

    @Test func paidBeforeTrackingAndReminderTicksCreateNoTransactions() throws {
        let (repo, _, bank) = try makeRepo()
        let purchase = try plan(repo, provider: .spaylater, bank: bank, paidBefore: 1, mode: .reminder)
        try repo.tickPayLaterInstalment(purchaseID: purchase.id, number: 2)
        let ledger = try repo.payLaterLedger()
        #expect(ledger.paidCount(for: purchase.id) == 2)
        #expect(ledger.remainingSen(for: purchase.id) == 10_000)
        #expect(try repo.transactions().allSatisfy { $0.type != .transfer })
        #expect(throws: RepositoryError.invalidPayLater(.paidBeforeTracking)) {
            try repo.untickPayLaterInstalment(purchaseID: purchase.id, number: 1)
        }
    }

    @Test func automaticPlansPayOnceFromTheirStartDay() throws {
        let (repo, clock, bank) = try makeRepo()
        let purchase = try plan(repo, provider: .tiktok, bank: bank, mode: .automatic)
        clock.now = day(2027, 2, 11)
        try repo.generateDuePayLaterPayments()
        try repo.generateDuePayLaterPayments()
        #expect(try repo.payLaterLedger().paidCount(for: purchase.id) == 2)
        #expect(try repo.balanceSen(for: bank.id) == 80_000)
    }

    @Test func settleInFullRecordsTheQuoteAndARebate() throws {
        let (repo, clock, bank) = try makeRepo()
        let purchase = try plan(repo, provider: .spaylater, bank: bank)
        clock.now = day(2027, 1, 20)
        try repo.settlePayLaterPurchase(purchaseID: purchase.id, quotedSen: 29_000, date: clock.now, fromAccountID: bank.id)
        #expect(try repo.payLaterLedger().remainingSen(for: purchase.id) == 0)
        #expect(try repo.balanceSen(for: bank.id) == 71_000)
        // Only the quoted amount actually paid counts as spending.
        #expect(Ledger.totals(for: try repo.transactions(), inMonthOf: day(2027, 1, 20)).spendingSen == 29_000)
    }

    @Test func aRefusedSettlementLeavesNothingBehind() throws {
        let (repo, clock, bank) = try makeRepo()
        let purchase = try plan(repo, provider: .spaylater, bank: bank)
        clock.now = day(2027, 1, 20)
        try repo.settlePayLaterPurchase(purchaseID: purchase.id, quotedSen: 29_000, date: clock.now, fromAccountID: bank.id)
        // A second tap: the payment is refused, and so is the fee correction that came with it.
        #expect(throws: RepositoryError.duplicatePayment) {
            try repo.settlePayLaterPurchase(purchaseID: purchase.id, quotedSen: 29_000, date: clock.now, fromAccountID: bank.id)
        }
        let stored = try #require(try repo.payLaterPurchases().first { $0.id == purchase.id })
        #expect(stored.adjustments.map(\.feeDeltaSen) == [-1_000])
        #expect(try repo.payLaterLedger().remainingSen(for: purchase.id) == 0)
        #expect(try repo.balanceSen(for: bank.id) == 71_000)
    }

    @Test func aLateChargeIsAddedOnce() throws {
        let (repo, _, bank) = try makeRepo()
        let purchase = try plan(repo, provider: .spaylater, bank: bank)
        for _ in 0..<2 { try repo.confirmLateCharge(accountID: purchase.accountID, billDueDate: day(2027, 1, 10), amountSen: 1_000) }
        #expect(try repo.payLaterLedger().outstandingSen == 31_000)
    }

    @Test func runningBalanceStatementsAreBillsThatCountOnce() throws {
        let (repo, clock, bank) = try makeRepo()
        let statement = try repo.createRunningBalance(name: "Synthetic postpaid", provider: .grab, balanceSen: 4_500,
                                                      dueDate: day(2027, 1, 15), paidFromAccountID: bank.id,
                                                      tracksInBills: true, paymentMode: .automatic, logo: nil)
        #expect(statement.paymentMode == .onCheck)
        #expect(try repo.payLaterAccounts().first { $0.id == statement.accountID }?.isRunningBalance == true)
        try repo.tickPayLaterInstalment(purchaseID: statement.id, number: 1)
        clock.now = day(2027, 2, 1)
        try repo.addStatement(accountID: statement.accountID, balanceSen: 6_000, dueDate: day(2027, 2, 15),
                              paidFromAccountID: bank.id, tracksInBills: true, paymentMode: .onCheck)
        #expect(try repo.payLaterLedger().outstandingSen(for: statement.accountID) == 6_000)
        #expect(try repo.balanceSen(for: bank.id) == 95_500)
    }

    @Test func movingAPlanToAnotherProviderMovesItsPayments() throws {
        let (repo, clock, bank) = try makeRepo()
        var purchase = try plan(repo, provider: .spaylater, bank: bank)
        clock.now = day(2027, 1, 9)
        try repo.tickPayLaterInstalment(purchaseID: purchase.id, number: 1)
        purchase.accountID = try repo.payLaterAccountID(for: .atome, firstDue: day(2027, 1, 10))
        try repo.savePayLaterPurchase(purchase)
        let ledger = try repo.payLaterLedger()
        #expect(ledger.remainingSen(for: purchase.id) == 20_000)
        #expect(ledger.creditSen.values.reduce(0, +) == 0)
    }
}

@MainActor private var retainedPayLaterContainers: [ModelContainer] = []
