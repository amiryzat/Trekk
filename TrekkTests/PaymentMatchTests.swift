import Foundation
import SwiftData
import Testing
@testable import Trekk

/// Balances set exactly, payments already logged by a bank alert, and bills that change. All data is synthetic.
@MainActor @Suite("Payment matching and exact balances")
struct PaymentMatchTests {
    let clock = Clock()

    private func setUp(mode: SubscriptionPayment = .onCheck) throws -> (phone: Phone, bank: Trekk.Account, plan: PayLaterPurchase) {
        let phone = try Phone(FakeServer(), clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic bank", provider: .ryt, startingBalanceSen: 100_000)
        let later = try repo.payLaterAccountID(for: .atome, firstDue: clock.time)
        var plan = PayLaterPurchase(accountID: later, item: "Synthetic plan", purchaseDate: clock.time)
        plan.originalPriceSen = 30_000
        plan.schedule = PayLaterMath.schedule(total: 30_000, count: 3, firstDue: clock.time)
        plan.paidFromAccountID = bank.id
        plan.tracksInBills = true
        plan.paymentMode = mode
        return (phone, bank, try repo.savePayLaterPurchase(plan))
    }

    @Test func aBalanceIsExactEvenWithAPaymentFromAPhoneWhoseClockIsAhead() throws {
        let phone = try Phone(FakeServer(), clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic bank", provider: .ryt, startingBalanceSen: 10_000)
        clock.time += 600
        _ = try phone.bankAlert(bank, sen: 1_000, merchant: "Synthetic shop", at: clock.time)
        clock.time -= 600
        try repo.setOpeningBalance(accountID: bank.id, to: 5_000)
        #expect(try repo.balanceSen(for: bank.id) == 5_000)
        try repo.adjustBalance(accountID: bank.id, to: 7_000)
        #expect(try repo.balanceSen(for: bank.id) == 7_000)
        _ = try phone.bankAlert(bank, sen: 300, merchant: "Synthetic shop", at: clock.time)
        #expect(try repo.balanceSen(for: bank.id) == 6_700)
        withExtendedLifetime(phone) {}
    }

    @Test func tickingOffersTheLoggedPaymentAndUndoKeepsIt() throws {
        let (phone, bank, plan) = try setUp(), repo = phone.repo
        let logged = try phone.bankAlert(bank, sen: 10_000, merchant: "Synthetic lender", at: clock.time - 2 * 86_400)
        let found = #expect(throws: LoggedPaymentFound.self) {
            try repo.tickPayLaterInstalment(purchaseID: plan.id, number: 2, logged: .ask)
        }
        #expect(found?.payments.map(\.id) == [logged.id])
        #expect(try repo.payLaterLedger().paidCount(for: plan.id) == 0, "asking changes nothing")

        try repo.tickPayLaterInstalment(purchaseID: plan.id, number: 2, logged: .this(logged.id))
        #expect(try phone.confirmed().map(\.id) == [logged.id])
        #expect(try repo.balanceSen(for: bank.id) == 90_000)
        #expect(try repo.payLaterLedger().lines(for: plan.id).map(\.remainingSen) == [10_000, 0, 10_000])
        // App versions before this delete a payment that has an instalment here when it is undone.
        #expect(try phone.confirmed().first?.payLaterInstalment == nil)

        try repo.untickPayLaterInstalment(purchaseID: plan.id, number: 2)
        #expect(try phone.confirmed().map(\.id) == [logged.id])
        #expect(try phone.confirmed().first?.extra == TransactionExtra())
        #expect(try repo.payLaterLedger().paidCount(for: plan.id) == 0)

        try repo.tickPayLaterInstalment(purchaseID: plan.id, number: 2, logged: .another)
        #expect(try phone.confirmed().count == 2)
        withExtendedLifetime(phone) {}
    }

    @Test func onlyAPaymentThatFitsIsOffered() throws {
        let (phone, bank, plan) = try setUp(), repo = phone.repo
        let other = try repo.createAccount(name: "Synthetic other", provider: .gxbank)
        _ = try phone.bankAlert(bank, sen: 10_001, merchant: "Synthetic shop", at: clock.time)
        _ = try phone.bankAlert(other, sen: 10_000, merchant: "Synthetic shop", at: clock.time)
        _ = try phone.bankAlert(bank, sen: 10_000, merchant: "Synthetic shop", at: clock.time - 8 * 86_400)
        _ = try phone.bankAlert(bank, sen: 10_000, .income, merchant: "Synthetic shop", at: clock.time)
        try repo.tickPayLaterInstalment(purchaseID: plan.id, number: 1, logged: .ask)
        try repo.tickPayLaterInstalment(purchaseID: plan.id, number: 2, logged: .ask)
        #expect(try repo.payLaterLedger().paidCount(for: plan.id) == 2, "a recorded instalment isn't offered for the next")
        withExtendedLifetime(phone) {}
    }

    @Test func settlingAsksBeforeItChangesThePlan() throws {
        let (phone, bank, plan) = try setUp(), repo = phone.repo
        let logged = try phone.bankAlert(bank, sen: 29_000, merchant: "Synthetic lender", at: clock.time)
        #expect(throws: LoggedPaymentFound.self) {
            try repo.settlePayLaterPurchase(purchaseID: plan.id, quotedSen: 29_000, date: clock.time, fromAccountID: bank.id, logged: .ask)
        }
        #expect(try repo.payLaterLedger().remainingSen(for: plan.id) == 30_000)
        try repo.settlePayLaterPurchase(purchaseID: plan.id, quotedSen: 29_000, date: clock.time, fromAccountID: bank.id, logged: .this(logged.id))
        #expect(try repo.payLaterLedger().remainingSen(for: plan.id) == 0)
        #expect(try repo.balanceSen(for: bank.id) == 71_000)
        try repo.reversePayLaterPayment(id: logged.id)
        #expect(try phone.confirmed().map(\.id) == [logged.id])
        withExtendedLifetime(phone) {}
    }

    /// An app version before this counts the payment towards the first unpaid instalment, and would pay number 2 itself.
    @Test func anAutomaticPlanOnlyMatchesItsNextInstalment() throws {
        let (phone, bank, plan) = try setUp(mode: .automatic), repo = phone.repo
        let logged = try phone.bankAlert(bank, sen: 10_000, merchant: "Synthetic lender", at: clock.time)
        #expect(throws: RepositoryError.notFound) { try repo.tickPayLaterInstalment(purchaseID: plan.id, number: 2, logged: .this(logged.id)) }
        try repo.tickPayLaterInstalment(purchaseID: plan.id, number: 1, logged: .this(logged.id))
        try repo.generateDuePayLaterPayments()
        #expect(try phone.confirmed().count == 1)
        withExtendedLifetime(phone) {}
    }

    @Test func aLinkedPaymentIsNotPairedOrDroppedForTheOtherPhonesCopy() {
        let at = clock.time, bank = UUID(), other = UUID(), plan = UUID()
        func row(_ type: TransactionType, _ account: UUID, by phone: String, created: Date) -> Trekk.Transaction {
            Trekk.Transaction(id: UUID(), type: type, amountSen: 10_000, occurredAt: at, accountID: account, merchant: "Synthetic lender",
                              source: .notification, status: .confirmed, paymentMethod: .bankTransfer, createdAt: created, updatedAt: created, loggedBy: phone)
        }
        var linked = row(.expense, bank, by: "a", created: at + 5)
        linked.payLaterPurchaseID = plan
        let copy = row(.expense, bank, by: "b", created: at)
        #expect(CrossPhone.resolve(incoming: [copy], existing: [linked]).discard == [copy.id])
        #expect(CrossPhone.resolve(incoming: [linked], existing: [copy]).discard == [copy.id])
        #expect(CrossPhone.resolve(incoming: [row(.income, other, by: "b", created: at)], existing: [linked]) == .init())
        let draft = TransactionDraft(type: .income, amountSen: 10_000, occurredAt: at, accountID: other, source: .notification, paymentMethod: .bankTransfer)
        #expect(TransferMatcher.match(draft, against: [linked]) == .none)
    }

    @Test func editingARunningBalanceBillKeepsItsPayment() throws {
        let phone = try Phone(FakeServer(), clock: clock), repo = phone.repo
        let bank = try repo.createAccount(name: "Synthetic bank", provider: .ryt, startingBalanceSen: 100_000)
        let bill = try repo.createRunningBalance(name: "Synthetic postpaid", provider: .grab, balanceSen: 4_500, dueDate: clock.time,
                                                 paidFromAccountID: bank.id, tracksInBills: true, paymentMode: .onCheck, logo: nil)
        try repo.tickPayLaterInstalment(purchaseID: bill.id, number: 1)
        let paid = try #require(try phone.confirmed().first)
        // The user's own category on the payment stays: a bill has none.
        let food = try #require(try repo.categories().first)
        try repo.updateTransaction(id: paid.id, TransactionDraft(type: .expense, amountSen: 4_500, occurredAt: paid.occurredAt, accountID: bank.id,
                                                                 categoryID: food.id, merchant: paid.merchant))

        let edited = try repo.addStatement(accountID: bill.accountID, balanceSen: 6_000, dueDate: clock.time + 86_400 * 40,
                                           paidFromAccountID: nil, tracksInBills: bill.tracksInBills, paymentMode: bill.paymentMode, editing: bill)
        #expect(edited.id == bill.id && edited.purchaseDate == bill.purchaseDate && edited.item != bill.item)
        #expect(try repo.payLaterPurchases().count == 1)
        #expect(try repo.payLaterLedger().remainingSen(for: bill.id) == 1_500)
        #expect(try phone.confirmed().map(\.categoryID) == [food.id])
        withExtendedLifetime(phone) {}
    }

    @Test func parsersTakeTheAmountInTheirOwnWording() {
        for (provider, text, sen) in [
            (Provider.ryt, "Balance RM500.00. You've sent RM10.00 to SYNTHETIC PERSON on 1 Jan.", 1_000),
            (.gxbank, "Balance RM500.00. You've received RM10.00 from SYNTHETIC PERSON.", 1_000),
            (.tng, "Balance RM500.00. You have successfully transferred RM10.00 to SYNTHETIC PERSON.", 1_000),
            (.maybank, "Balance RM500.00. You've just received RM10.00 in your account", 1_000),
            (.aeon, "Balance RM500.00. You have performed a transaction amounting to RM10.00", 1_000),
        ] {
            guard case .parsed(let result) = NotificationParser.parse(provider: provider, text: text) else { Issue.record("\(provider)"); continue }
            #expect(result.amountSen == sen, "\(provider)")
        }
    }

    @Test func shortBankNamesAreWholeWords() {
        for name in ["Everything", "Maestro", "Berytech", "Touch Golf"] { #expect(Provider.from(appName: name) == nil, "\(name)") }
        for (name, provider) in ["Ryt Bank": Provider.ryt, "RytBank": .ryt, "MAE": .maybank, "MAE by Maybank2u": .maybank, "Maybank2u": .maybank,
                                 "TNG eWallet": .tng, "Touch 'n Go eWallet": .tng, "Touch ‘n Go": .tng, "GXBank": .gxbank, "AEON Bank": .aeon] {
            #expect(Provider.from(appName: name) == provider, "\(name)")
        }
        #expect(Provider.infer(fromNotificationText: "RM1.00 from SYNTHETIC ISMAEL") == nil)
        #expect(Provider.infer(fromNotificationText: "MAE: RM1.00") == .maybank)
    }
}
