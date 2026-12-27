import Foundation
import Testing
@testable import Trekk

/// Android's SearchTest has the same cases. All data is synthetic.
@Suite("Search") struct SearchTests {
    static func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        Ledger.calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
    static let created = at(1, 1, 0, 0)
    let bank = Account(id: UUID(), name: "Main", provider: .ryt, startingBalanceSen: 0, createdAt: created, updatedAt: created)
    let other = Account(id: UUID(), name: "Tabung", provider: .aeon, startingBalanceSen: 0, createdAt: created, updatedAt: created)
    let life = Trekk.Category(id: UUID(), name: "Life & Entertainment", createdAt: created, updatedAt: created,
                              extra: CategoryExtra(details: ["Haircut", "Skincare"], starters: 1))
    let food = Trekk.Category(id: UUID(), name: "Food", createdAt: created, updatedAt: created)

    var rows: [Transaction] {
        func row(_ type: TransactionType, _ sen: Int, _ date: Date, _ merchant: String?, note: String? = nil, to: Account? = nil,
                 _ category: Trekk.Category? = nil, method: PaymentMethod? = nil, _ extra: TransactionExtra = TransactionExtra()) -> Transaction {
            Transaction(id: UUID(), type: type, amountSen: sen, occurredAt: date, accountID: bank.id, destinationAccountID: to?.id, categoryID: category?.id,
                        merchant: merchant, note: note, source: .manual, status: .confirmed, paymentMethod: method, createdAt: date, updatedAt: date, extra: extra)
        }
        return [
            row(.expense, 3_000, Self.at(12, 25, 14, 11), "Kedai Ujian", note: "Potong rambut", life, TransactionExtra(detail: "Haircut")),
            row(.expense, 12_500, Self.at(12, 20, 9, 5), "McContoh’s Café", food, method: .debitCard,
                TransactionExtra(items: [ReceiptLine(name: "Teh ais", amountSen: 300)], detected: "MCCONTOHS SDN BHD")),
            row(.transfer, 123_456, Self.at(11, 25, 0, 30), nil, to: other),
            row(.expense, 700, Self.at(11, 2, 12, 0), "7-Contoh"),
            row(.balanceIncrease, 5_000, Self.at(10, 1, 8, 0), nil),
        ]
    }

    /// The places in `rows` of what a search finds.
    func found(_ query: String) -> [Int] {
        let rows = rows, all = Ledger.filter(rows, query: query, dateRange: nil, accounts: [bank, other], categories: [life, food])
        return all.compactMap { one in rows.firstIndex { $0.createdAt == one.createdAt } }
    }

    @Test func findsEveryDetail() {
        #expect(CategoryRules.mergedName(of: "Haircut", in: CategoryRules.categoryKey(life.name)) == "Wellness, beauty")
        for (query, places) in [
            // The subcategory as the row shows it, as it was stored, and its category.
            ("wellness", [0]), ("beauty", [0]), ("Wellness, beauty", [0]), ("wellness beauty", [0]), ("haircut", [0]), ("life & entertainment", [0]),
            ("rambut", [0]), ("ujian", [0]), ("teh ais", [1]), ("sdn bhd", [1]), ("debit card", [1]), ("uncategorised", [3]), ("adjustment", [4]),
            // Accounts by their name and their bank.
            ("tabung", [2]), ("aeon", [2]), ("ryt bank", [0, 1, 2, 3, 4]), ("transfer", [2]),
            // Amounts as typed or as shown.
            ("30.00", [0]), ("RM30", [0]), ("-RM30.00", [0]), ("1234.56", [2]), ("1,234.56", [2]),
            // Spelling.
            ("mccontoh's cafe", [1]), ("MCCONTOHS", [1]), ("7 contoh", [3]), ("7-contoh", [3]),
            // Several details at once, in any order.
            ("ryt wellness", [0]), ("food wellness", []), ("rambut december", [0]),
            // Dates and times. A day beside a month isn't an amount.
            ("december", [0, 1]), ("dec", [0, 1]), ("25 december", [0]), ("nov 25", [2]), ("25 december 2026", [0]), ("friday", [0]), ("25/12", [0]), ("25/12/2026", [0]), ("25/12/25", []),
            ("2:11 pm", [0]), ("14:11", [0]), ("12:30 am", [2]),
            ("", [0, 1, 2, 3, 4]), ("   ", [0, 1, 2, 3, 4]), ("&", [0]), ("not there", []),
        ] {
            #expect(found(query) == places, "\(query)")
        }
    }

    @Test func staysQuickWithManyPayments() {
        let rows = rows, many = (0..<2_000).flatMap { _ in rows }, clock = ContinuousClock()
        let time = clock.measure { _ = Ledger.filter(many, query: "wellness ryt", dateRange: nil, accounts: [bank, other], categories: [life, food]) }
        print("search in \(many.count): \(time)")
        #expect(time < .seconds(2))
    }
}
