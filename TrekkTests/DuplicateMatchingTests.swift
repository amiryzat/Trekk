import Foundation
import Testing
@testable import Trekk

// All transaction details below are synthetic.
@Suite("Duplicate Matching")
struct DuplicateMatchingTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let accountID = UUID()

    @Test func sameReferenceAccountAndTypeIsExact() {
        let existing = transaction(reference: " test-ref-123 ")
        let draft = TransactionDraft(
            type: .expense, amountSen: 999, occurredAt: now,
            accountID: accountID, merchant: "Other Merchant", source: .notification,
            providerReference: "TEST-REF-123")

        #expect(DuplicateMatcher.match(draft, against: [existing]) == .exactReference(existing))
    }

    @Test func referenceNeedsSameAccountAndType() {
        let existing = transaction(reference: "TEST-REF-123")
        var otherAccount = TransactionDraft(
            type: .expense, amountSen: 100, occurredAt: now,
            accountID: UUID(), merchant: "Test Shop", source: .notification,
            providerReference: "TEST-REF-123")
        #expect(DuplicateMatcher.match(otherAccount, against: [existing]) == .none)

        otherAccount.accountID = accountID
        otherAccount.type = .income
        #expect(DuplicateMatcher.match(otherAccount, against: [existing]) == .none)
    }

    @Test func matchingFieldsInsideWindowArePossibleDuplicate() {
        let existing = transaction()
        let draft = TransactionDraft(
            type: .expense, amountSen: 100,
            occurredAt: now.addingTimeInterval(30), accountID: accountID,
            merchant: "  test   shop  ", source: .wallet)

        #expect(DuplicateMatcher.match(draft, against: [existing]) == .possible(existing))
    }

    @Test func distinctMerchantOrTimeRemainsSeparate() {
        let existing = transaction()
        var draft = TransactionDraft(
            type: .expense, amountSen: 100, occurredAt: now,
            accountID: accountID, merchant: "Other Shop", source: .notification)
        #expect(DuplicateMatcher.match(draft, against: [existing]) == .none)

        draft.merchant = "Test Shop"
        draft.occurredAt = now.addingTimeInterval(DuplicateMatcher.window + 1)
        #expect(DuplicateMatcher.match(draft, against: [existing]) == .none)
    }

    @Test func delayedTransferLegMatchesCollapsedTransfer() {
        let destinationID = UUID()
        var existing = transaction()
        existing.type = .transfer
        existing.destinationAccountID = destinationID
        let repeatedIncome = TransactionDraft(
            type: .income, amountSen: 100, occurredAt: now.addingTimeInterval(30),
            accountID: destinationID, merchant: "Test Shop", source: .notification)

        #expect(DuplicateMatcher.match(repeatedIncome, against: [existing]) == .possible(existing))
    }

    private func transaction(reference: String? = nil) -> Transaction {
        Transaction(
            id: UUID(), type: .expense, amountSen: 100, occurredAt: now,
            accountID: accountID, merchant: "Test Shop", source: .notification,
            status: .confirmed, providerReference: reference,
            createdAt: now, updatedAt: now)
    }
}
