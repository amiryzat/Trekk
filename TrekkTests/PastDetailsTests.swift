import Foundation
import Testing
@testable import Trekk

/// All names and notes are synthetic.
@Suite("Past merchants and notes")
struct PastDetailsTests {
    private func row(_ merchant: String?, note: String? = nil, day: Int, type: TransactionType = .expense,
                     status: TransactionStatus = .confirmed) -> Transaction {
        let date = Date(timeIntervalSince1970: Double(day) * 86_400)
        return Transaction(id: UUID(), type: type, amountSen: 100, occurredAt: date, accountID: UUID(), merchant: merchant,
                           note: note, source: .manual, status: status, createdAt: date, updatedAt: date)
    }

    @Test func listsEachOnceNewestFirstFromTheSameKind() {
        let rows = [row("KEDAI A", day: 1), row(" Kedai A ", day: 5), row("Kedai B", day: 3, type: .refund), row("  ", day: 6), row(nil, note: "Test note", day: 7),
                    row("Test person", day: 8, type: .transfer), row("Test salary", day: 9, type: .income), row("Unread", day: 9, status: .needsReview)]
        #expect(PastDetails.list(rows, for: .expense, \.merchant) == ["Kedai A", "Kedai B"])
        #expect(PastDetails.list(rows, for: .refund, \.merchant) == ["Kedai A", "Kedai B"])
        #expect(PastDetails.list(rows, for: .income, \.merchant) == ["Test salary"])
        #expect(PastDetails.list(rows, for: .expense, \.note) == ["Test note"])
    }

    @Test func matchesStartThenWordThenAnywhere() {
        let past = ["Iced milk", "Almilky", "Milk tea", "Café milo", "Roti"]
        #expect(PastDetails.matches("mil", in: past) == ["Milk tea", "Iced milk", "Café milo", "Almilky"])
        #expect(PastDetails.matches("CAFE", in: past) == ["Café milo"])
        #expect(PastDetails.matches("milk tea", in: past) == ["Milk tea"])  // to fix the capitals
        #expect(PastDetails.matches("Milk tea ", in: past).isEmpty)
        #expect(PastDetails.matches("zzz", in: past).isEmpty)
        #expect(PastDetails.matches(" ", in: past + ["Sixth"]) == past)
    }
}
