import Foundation
import Testing
@testable import Trekk

@Suite("Receipt suggestions — synthetic samples")
struct ReceiptParsingTests {
    @Test func extractsLabelledTotalAndDate() {
        let draft = ReceiptParser.draft(from: "SYNTHETIC CAFE\n30/11/2026\nSubtotal 10.00\nTOTAL RM 12.50", source: .receipt)
        #expect(draft?.amountSen == 1250)
        #expect(draft?.merchant == "SYNTHETIC CAFE")
        #expect(draft?.occurredAt == Ledger.calendar.date(from: DateComponents(year: 2026, month: 11, day: 30)))
        #expect(draft?.source == .receipt)
    }

    @Test func conflictingTotalsAndMissingDatesStayEmpty() {
        let draft = ReceiptParser.draft(from: "SYNTHETIC SHOP\nTOTAL 10.00\nTOTAL 12.00", source: .screenshot)
        #expect(draft?.amountSen == nil)
        #expect(draft?.occurredAt == nil)
    }

    @Test func discardsVerificationCodes() {
        #expect(ReceiptParser.draft(from: "Verification code 123456", source: .receipt) == nil)
    }
}
