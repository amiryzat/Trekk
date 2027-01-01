import Foundation
import SwiftData
import Testing
@testable import Trekk

/// One payment to a lender for several instalments, and identical orders. All data is synthetic. Android has the same cases.
@MainActor @Suite("Payments for several instalments")
struct PlanPaymentsTests {
    let clock = Clock(), server = FakeServer()

    @MainActor private struct Setup { let phone: Phone; let bank: Trekk.Account; let big, small: PayLaterPurchase; var repo: Repository { phone.repo } }

    /// Two TikTok plans that fall due together: 100.00 and 2.50 a month.
    private func setUp(mode: SubscriptionPayment = .onCheck, due days: Double = 3) throws -> Setup {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic bank", provider: .ryt, startingBalanceSen: 100_000)
        let category = try #require(try repo.categories().first { $0.name == "Shopping" })
        return Setup(phone: phone, bank: bank, big: try plan(repo, bank, "Synthetic phone", 10_000, category: category.id, mode: mode, due: days),
                     small: try plan(repo, bank, "Synthetic soap", 250, mode: mode, due: days))
    }

    private func plan(_ repo: Repository, _ bank: Trekk.Account, _ name: String, _ monthly: Int, category: UUID? = nil,
                      mode: SubscriptionPayment = .onCheck, due days: Double = 3) throws -> PayLaterPurchase {
        let first = clock.time + days * 86_400
        var plan = PayLaterPurchase(accountID: try repo.payLaterAccountID(for: .tiktok, firstDue: first), item: name, purchaseDate: clock.time)
        plan.originalPriceSen = monthly * 3
        plan.schedule = PayLaterMath.schedule(total: monthly * 3, count: 3, firstDue: first)
        plan.categoryID = category
        plan.paidFromAccountID = bank.id
        plan.tracksInBills = true
        plan.paymentMode = mode
        return try repo.savePayLaterPurchase(plan)
    }

    private func left(_ s: Setup, _ plan: PayLaterPurchase) throws -> [Int] { try s.repo.payLaterLedger().lines(for: plan.id).map(\.remainingSen) }
    private func alert(_ s: Setup, _ sen: Int, _ name: String = "TIKTOK SHOP SYNTHETIC", after days: Double = 0) throws -> Trekk.Transaction {
        try s.phone.bankAlert(s.bank, sen: sen, merchant: name, at: clock.time + days * 86_400)
    }

    @Test func onePaymentTicksEverythingItCovers() throws {
        let s = try setUp()
        let paid = try alert(s, 10_250)
        #expect(try s.repo.combinePlanPayments().count == 1)
        let row = try #require(try s.phone.confirmed().first)
        #expect(try s.phone.confirmed().map(\.id) == [paid.id])
        #expect(row.planParts.reduce(0) { $0 + $1.amountSen } == 10_250 && row.freeSen == 0)
        #expect(try left(s, s.big) == [0, 10_000, 10_000] && left(s, s.small) == [0, 250, 250])
        #expect(row.categoryID == s.big.categoryID && row.categoryIsAutomatic == true)
        #expect(try s.repo.balanceSen(for: s.bank.id) == 89_750)
        #expect(try s.repo.combinePlanPayments().isEmpty)
        #expect(row.duplicate(at: clock.time).extra?.plans == nil)
        withExtendedLifetime(s.phone) {}
    }

    @Test func ticksBeforeTheAlertAreReplaced() throws {
        let s = try setUp()
        try s.repo.tickPayLaterInstalment(purchaseID: s.big.id, number: 1)
        try s.repo.tickPayLaterInstalment(purchaseID: s.small.id, number: 1)
        #expect(try s.phone.confirmed().count == 2)
        let paid = try alert(s, 10_250)
        #expect(try s.repo.combinePlanPayments().first?.replaced.count == 2)
        #expect(try s.phone.confirmed().map(\.id) == [paid.id])
        #expect(try left(s, s.big) == [0, 10_000, 10_000] && left(s, s.small) == [0, 250, 250], "next month's equal bill stays open")
        #expect(try s.repo.balanceSen(for: s.bank.id) == 89_750)
        withExtendedLifetime(s.phone) {}
    }

    @Test func aHalfTickedBillAndAWholeRecordedOneAreReplacedToo() throws {
        let s = try setUp()
        try s.repo.tickPayLaterInstalment(purchaseID: s.big.id, number: 1)
        _ = try alert(s, 10_250)
        try s.repo.combinePlanPayments()
        #expect(try s.phone.confirmed().count == 1)
        #expect(try left(s, s.big) == [0, 10_000, 10_000] && left(s, s.small) == [0, 250, 250])

        clock.time += 31 * 86_400
        try s.repo.recordPayLaterPayment(accountID: s.big.accountID, fromAccountID: s.bank.id, amountSen: 10_250, date: clock.time, note: nil)
        _ = try alert(s, 10_250, after: 1)
        try s.repo.combinePlanPayments()
        #expect(try s.phone.confirmed().count == 2)
        #expect(try left(s, s.big) == [0, 0, 10_000] && left(s, s.small) == [0, 0, 250])
        withExtendedLifetime(s.phone) {}
    }

    @Test func undoingOneLeavesThePaymentAndTheOther() throws {
        let s = try setUp()
        let paid = try alert(s, 10_250)
        try s.repo.combinePlanPayments()
        try s.repo.untickPayLaterInstalment(purchaseID: s.small.id, number: 1)
        #expect(try s.phone.confirmed().map(\.id) == [paid.id])
        #expect(try left(s, s.big) == [0, 10_000, 10_000] && left(s, s.small) == [250, 250, 250])
        try s.repo.untickPayLaterInstalment(purchaseID: s.big.id, number: 1)
        #expect(try s.repo.combinePlanPayments().isEmpty, "what the user took out stays out")
        try s.repo.tickPayLaterInstalment(purchaseID: s.big.id, number: 1, logged: .this(paid.id))
        #expect(try left(s, s.big) == [0, 10_000, 10_000])
        try s.repo.deleteTransaction(id: paid.id)
        #expect(try left(s, s.big) == [10_000, 10_000, 10_000])
        withExtendedLifetime(s.phone) {}
    }

    @Test func aPaymentWithMoreInItIsOfferedForEachTick() throws {
        let s = try setUp()
        let paid = try alert(s, 15_000)
        #expect(try s.repo.combinePlanPayments().isEmpty)
        for plan in [s.big, s.small] {
            let found = #expect(throws: LoggedPaymentFound.self) { try s.repo.tickPayLaterInstalment(purchaseID: plan.id, number: 1, logged: .ask) }
            #expect(found?.payments.map(\.id) == [paid.id])
            try s.repo.tickPayLaterInstalment(purchaseID: plan.id, number: 1, logged: .this(paid.id))
        }
        let row = try #require(try s.phone.confirmed().first)
        #expect(try s.phone.confirmed().count == 1)
        #expect(row.freeSen == 4_750 && row.sen(for: s.small.id) == 250)
        #expect(try left(s, s.big) == [0, 10_000, 10_000] && left(s, s.small) == [0, 250, 250])
        // Not enough left for another month of the phone, so it is recorded.
        try s.repo.tickPayLaterInstalment(purchaseID: s.big.id, number: 2, logged: .ask)
        #expect(try s.phone.confirmed().count == 2)
        try s.repo.reversePayLaterPayment(id: paid.id, plan: s.small.id)
        #expect(try left(s, s.small) == [250, 250, 250] && left(s, s.big) == [0, 0, 10_000])
        withExtendedLifetime(s.phone) {}
    }

    @Test func recordAnotherIsRespected() throws {
        let s = try setUp()
        _ = try alert(s, 10_250)
        try s.repo.tickPayLaterInstalment(purchaseID: s.big.id, number: 1, logged: .another)
        #expect(try s.repo.combinePlanPayments().isEmpty)
        #expect(try s.phone.confirmed().count == 2)
        withExtendedLifetime(s.phone) {}
    }

    @Test func onlyTheLendersNameAndTheExactAmountCount() throws {
        let s = try setUp()
        _ = try alert(s, 10_250, "Synthetic shop")
        _ = try alert(s, 10_249)
        _ = try alert(s, 10_000)  // one of two plans due on the same day
        try s.repo.addTransaction(TransactionDraft(type: .expense, amountSen: 10_250, occurredAt: clock.time, accountID: s.bank.id, merchant: "TikTok"))
        #expect(try s.repo.combinePlanPayments().isEmpty)
        for name in ["TikTok Shop", "TIKTOKSHOP", "Tik Tok Shop", "PAYMENT TIKTOK"] { #expect(PayLaterProvider.tiktok.isNamed(in: name), "\(name)") }
        for name in ["Synthetic shop", "Shopee", "", "TIK"] { #expect(!PayLaterProvider.tiktok.isNamed(in: name), "\(name)") }
        #expect(!PayLaterProvider.custom.isNamed(in: "TikTok") && !PayLaterProvider.tiktok.isNamed(in: nil))
        withExtendedLifetime(s.phone) {}
    }

    @Test func theOldestOverdueBillGoesFirst() throws {
        let s = try setUp(due: -33)
        _ = try alert(s, 10_250)
        try s.repo.combinePlanPayments()
        #expect(try left(s, s.big) == [0, 10_000, 10_000])
        _ = try alert(s, 20_500, after: 1)
        try s.repo.combinePlanPayments()
        #expect(try left(s, s.big) == [0, 0, 0] && left(s, s.small) == [0, 0, 0])
        withExtendedLifetime(s.phone) {}
    }

    @Test func changingOrDeletingWhatItPaid() throws {
        let s = try setUp()
        let paid = try alert(s, 10_250)
        try s.repo.combinePlanPayments()
        try s.repo.deletePayLaterPurchase(id: s.small.id)
        #expect(try left(s, s.big) == [0, 10_000, 10_000])
        #expect(try s.phone.confirmed().first?.planParts.count == 1)
        func edit(_ sen: Int) throws {
            try s.repo.updateTransaction(id: paid.id, TransactionDraft(type: .expense, amountSen: sen, occurredAt: clock.time, accountID: s.bank.id, merchant: "TikTok", extra: TransactionExtra()))
        }
        try edit(10_100)
        #expect(try left(s, s.big) == [0, 10_000, 10_000])
        try edit(9_000)
        #expect(try left(s, s.big) == [10_000, 10_000, 10_000])
        withExtendedLifetime(s.phone) {}
    }

    @Test func aPlanAddedLaterExplainsThePayment() throws {
        let s = try setUp()
        let paid = try alert(s, 10_650)
        #expect(try s.repo.combinePlanPayments().isEmpty)
        _ = try plan(s.repo, s.bank, "Synthetic cable", 400)
        #expect(try s.phone.confirmed().map(\.id) == [paid.id])
        #expect(try s.phone.confirmed().first?.planParts.count == 3)
        withExtendedLifetime(s.phone) {}
    }

    @Test func automaticPlansDontPayTwice() throws {
        let s = try setUp(mode: .automatic, due: 0)
        try s.repo.generateDuePayLaterPayments()
        #expect(try s.phone.confirmed().count == 2)
        let paid = try alert(s, 10_250)
        try s.repo.combinePlanPayments()
        try s.repo.generateDuePayLaterPayments()
        #expect(try s.phone.confirmed().map(\.id) == [paid.id])
        withExtendedLifetime(s.phone) {}
    }

    @Test func bothPhonesComeToTheSame() async throws {
        let s = try setUp()
        try s.repo.tickPayLaterInstalment(purchaseID: s.big.id, number: 1)
        let other = try Phone(server, clock: clock)
        try await s.phone.logIn()
        try await other.logIn()
        try await settle(s.phone, other)
        #expect(try other.confirmed().count == 1 && other.repo.payLaterLedger().outstandingSen == 20_750)
        _ = try alert(s, 10_250)
        try s.repo.combinePlanPayments()
        try await settle(s.phone, other)
        for phone in [s.phone, other] {
            #expect(try phone.confirmed().count == 1)
            #expect(try phone.confirmed().first?.planParts.count == 2)
            #expect(try phone.repo.payLaterLedger().outstandingSen == 20_500)
        }
        withExtendedLifetime(s.phone) {}
    }

    private func settle(_ a: Phone, _ b: Phone) async throws {
        for _ in 0..<3 { await a.engine.sync(); await b.engine.sync() }
        #expect(a.engine.status == .idle && b.engine.status == .idle)
    }

    @Test func identicalOrdersAreMultipliedNotSplitAgain() throws {
        var one = PayLaterPurchase(accountID: UUID(), item: "Synthetic biscuit")
        one.originalPriceSen = 1_000
        one.schedule = PayLaterMath.schedule(total: 1_000, count: 6, firstDue: clock.time)
        #expect(one.schedule.map(\.amountSen) == [166, 166, 166, 166, 166, 170])
        let two = one.times(2)
        #expect(two.schedule.map(\.amountSen) == [332, 332, 332, 332, 332, 340])
        #expect(two.originalPriceSen == 2_000 && two.quantity == 2 && two.title == "2× Synthetic biscuit")
        #expect(two.single == one && one.single == one && one.times(1) == one && one.title == one.item)
        let extra = try JSONDecoder().decode(PayLaterExtra.self, from: Data(#"{"detail":"Synthetic"}"#.utf8))
        #expect(extra.quantity == nil)

        let phone = try Phone(server, clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic bank", provider: .ryt, startingBalanceSen: 100_000)
        var saved = two
        saved.accountID = try repo.payLaterAccountID(for: .tiktok, firstDue: clock.time)
        saved.paidFromAccountID = bank.id
        saved = try repo.savePayLaterPurchase(saved)
        try repo.tickPayLaterInstalment(purchaseID: saved.id, number: 1)
        #expect(try phone.confirmed().map(\.amountSen) == [332])
        #expect(try repo.payLaterPurchases().first?.quantity == 2)
        withExtendedLifetime(phone) {}
    }
}
