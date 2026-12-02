import Foundation
import Testing
@testable import Trekk

// All details below are synthetic.
@Suite("Card Payment Duplicate")
struct CardPaymentDuplicateTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let account = UUID()

    private func logged(source: TransactionSource, method: PaymentMethod?, merchant: String,
                        sen: Int = 1500, account: UUID? = nil, at: Date? = nil,
                        type: TransactionType = .expense) -> Transaction {
        Transaction(id: UUID(), type: type, amountSen: sen, occurredAt: at ?? now,
                    accountID: account ?? self.account, merchant: merchant, source: source,
                    status: .confirmed, paymentMethod: method, createdAt: now, updatedAt: now)
    }

    private func draft(source: TransactionSource, method: PaymentMethod?, merchant: String,
                       sen: Int = 1500, account: UUID? = nil, at: Date? = nil) -> TransactionDraft {
        TransactionDraft(type: .expense, amountSen: sen, occurredAt: at ?? now,
                         accountID: account ?? self.account, merchant: merchant,
                         source: source, paymentMethod: method)
    }

    @Test func bankNotificationAfterWalletIsDuplicate() {
        let wallet = logged(source: .wallet, method: nil, merchant: "Mcdonald's-R&r Tapah")
        let bank = draft(source: .notification, method: .card, merchant: "MCDONALD'S-R&R TAPAH",
                         at: now.addingTimeInterval(40))
        #expect(CardPaymentDuplicate.find(bank, in: [wallet]) == wallet)
    }

    @Test func walletAfterBankNotificationIsDuplicate() {
        let bank = logged(source: .notification, method: .card, merchant: "MCDONALD'S-R&R TAPAH")
        let wallet = draft(source: .wallet, method: nil, merchant: "Mcdonald's-R&r Tapah",
                           at: now.addingTimeInterval(-90))
        #expect(CardPaymentDuplicate.find(wallet, in: [bank]) == bank)
    }

    @Test func sameAmountOutsideWindowIsLoggedNormally() {
        let wallet = logged(source: .wallet, method: nil, merchant: "Shop")
        let later = draft(source: .notification, method: .card, merchant: "SHOP",
                          at: now.addingTimeInterval(CardPaymentDuplicate.window + 1))
        #expect(CardPaymentDuplicate.find(later, in: [wallet]) == nil)
    }

    @Test func differentAmountOrAccountIsNotDuplicate() {
        let wallet = logged(source: .wallet, method: nil, merchant: "Shop")
        #expect(CardPaymentDuplicate.find(draft(source: .notification, method: .card, merchant: "SHOP", sen: 1600), in: [wallet]) == nil)
        #expect(CardPaymentDuplicate.find(draft(source: .notification, method: .card, merchant: "SHOP", account: UUID()), in: [wallet]) == nil)
    }

    @Test func singleSourceAndNonCardNotificationsAreUntouched() {
        let wallet = logged(source: .wallet, method: nil, merchant: "Shop")
        // Same channel twice (two real purchases) and a bank transfer of the same amount are not card duplicates.
        #expect(CardPaymentDuplicate.find(draft(source: .wallet, method: nil, merchant: "Shop"), in: [wallet]) == nil)
        #expect(CardPaymentDuplicate.find(draft(source: .notification, method: .bankTransfer, merchant: "FRIEND"), in: [wallet]) == nil)
        #expect(CardPaymentDuplicate.find(draft(source: .notification, method: .card, merchant: "SHOP"), in: []) == nil)
    }
}
