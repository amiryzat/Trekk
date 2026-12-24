import Foundation
import Testing
@testable import Trekk

/// All names and notes are synthetic.
@Suite("Transaction row title")
struct TransactionRowTitleTests {
    @Test func preservesEnteredCaseAndHandlesMissingFields() {
        let now = Date(timeIntervalSince1970: 0)
        var transaction = Transaction(id: UUID(), type: .expense, amountSen: 100, occurredAt: now,
            accountID: UUID(), merchant: "Test merchant", note: "Test note", source: .manual,
            status: .confirmed, createdAt: now, updatedAt: now)
        #expect(transaction.rowTitle(categoryName: "Test category") == "Test note - Test merchant")
        transaction.note = "  mIxEd CASE  "
        #expect(transaction.rowTitle(categoryName: nil) == "mIxEd CASE - Test merchant")
        for emptyNote in [nil, "", " \n "] as [String?] {
            transaction.note = emptyNote
            #expect(transaction.rowTitle(categoryName: nil) == "Test merchant")
        }
        transaction.note = "Test note"
        transaction.merchant = "  "
        #expect(transaction.rowTitle(categoryName: "Test category") == "Test note")
        transaction.note = nil
        #expect(transaction.rowTitle(categoryName: "Test category") == "Test category")
        transaction.note = "Test note"
        transaction.type = .transfer
        transaction.merchant = nil
        #expect(transaction.rowTitle(categoryName: nil) == "Test note")
        transaction.note = nil
        #expect(transaction.rowTitle(categoryName: nil) == "Transfer")
        transaction.type = .balanceIncrease
        transaction.note = "Test audit reason"
        #expect(transaction.rowTitle(categoryName: nil) == "Balance adjustment")
    }
}
