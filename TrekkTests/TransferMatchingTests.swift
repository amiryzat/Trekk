import Foundation
import Testing
@testable import Trekk

// All notification details below are synthetic.
@Suite("Transfer Matching")
struct TransferMatchingTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let source = UUID()
    let destination = UUID()

    @Test func uniqueOppositeLegMatchesWithinWindow() {
        let existing = transaction(type: .expense, accountID: source, merchant: "TEST USER")
        let incoming = TransactionDraft(
            type: .income, amountSen: 100, occurredAt: now.addingTimeInterval(60),
            accountID: destination, merchant: "TEST USER", source: .notification,
            paymentMethod: .bankTransfer)

        #expect(TransferMatcher.match(incoming, against: [existing]) == .matched(existing))
    }

    @Test func ambiguousAmountsUseMatchingName() {
        let matching = transaction(type: .expense, accountID: source, merchant: "TEST USER")
        let other = transaction(type: .expense, accountID: UUID(), merchant: "OTHER USER")
        let incoming = TransactionDraft(
            type: .income, amountSen: 100, occurredAt: now,
            accountID: destination, merchant: "test user", source: .notification,
            paymentMethod: .bankTransfer)

        #expect(TransferMatcher.match(incoming, against: [matching, other]) == .matched(matching))
    }

    @Test func unclearMatchIsAmbiguous() {
        let first = transaction(type: .expense, accountID: source, merchant: "FIRST USER")
        let second = transaction(type: .expense, accountID: UUID(), merchant: "SECOND USER")
        let incoming = TransactionDraft(
            type: .income, amountSen: 100, occurredAt: now,
            accountID: destination, merchant: "THIRD USER", source: .notification,
            paymentMethod: .bankTransfer)

        #expect(TransferMatcher.match(incoming, against: [first, second]) == .ambiguous)
    }

    @Test func outsideWindowDoesNotMatch() {
        let existing = transaction(type: .expense, accountID: source, merchant: "TEST USER")
        let incoming = TransactionDraft(
            type: .income, amountSen: 100,
            occurredAt: now.addingTimeInterval(TransferMatcher.window + 1),
            accountID: destination, merchant: "TEST USER", source: .notification,
            paymentMethod: .bankTransfer)

        #expect(TransferMatcher.match(incoming, against: [existing]) == .none)
    }

    private func transaction(type: TransactionType, accountID: UUID, merchant: String) -> Transaction {
        Transaction(
            id: UUID(), type: type, amountSen: 100, occurredAt: now,
            accountID: accountID, merchant: merchant, source: .notification,
            status: .confirmed, paymentMethod: .bankTransfer,
            createdAt: now, updatedAt: now)
    }
}
