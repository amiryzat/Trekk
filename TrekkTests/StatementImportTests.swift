import Foundation
import PDFKit
import Testing
import UIKit
@testable import Trekk

/// Made-up statements in no bank's layout. Every name and amount is synthetic. Android's StatementTest has the same samples.
@MainActor @Suite("Statement import and item prices") struct StatementImportTests {
    let server = FakeServer()
    let clock = Clock()

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { Ledger.calendar.date(from: DateComponents(year: y, month: m, day: d))! }

    /// "2026-11-01 -1250 NAME", with "?" when the direction is a guess.
    private func read(_ text: String, today: Date? = nil) -> [String] {
        StatementParser.read(text, today: today ?? day(2026, 12, 23)).rows.map { row in
            let p = Ledger.calendar.dateComponents([.year, .month, .day], from: row.date)
            return "\(p.year!)-\(p.month!)-\(p.day!) \(row.isIncoming ? "+" : "-")\(row.amountSen)\(row.isGuess ? "?" : "") \(row.text)"
        }
    }

    @Test func runningBalanceProvesAmountAndDirection() {
        #expect(read("""
        Statement date: 30/11/2026
        Date Description Debit Credit Balance
        Opening balance 1,000.00
        01/11 SYNTHETIC CAFE 12.50 987.50
        CARD PAYMENT 1234
        02/11 99 SPEEDTEST MART 7.00 980.50
        03/11 SYNTHETIC PAY 2,000.00 2,980.50
        03/11 TOPUP RM10 10.00 2,970.50
        Closing balance 2,970.50
        Total debit 29.50
        """) == ["2026-11-1 -1250 SYNTHETIC CAFE CARD PAYMENT 1234", "2026-11-2 -700 99 SPEEDTEST MART",
                 "2026-11-3 +200000 SYNTHETIC PAY", "2026-11-3 -1000 TOPUP"])
        #expect(read("12 Dec 2026 SYNTHETIC B 5.00 95.00\n11 Dec 2026 SYNTHETIC A 40.00 100.00\n10 Dec 2026 SYNTHETIC C 1.00 60.00")
            == ["2026-12-12 -500 SYNTHETIC B", "2026-12-11 +4000 SYNTHETIC A", "2026-12-10 -100? SYNTHETIC C"])
    }

    @Test func missingYearsTwoDatesAndForeignAmounts() {
        #expect(read("""
        Statement date 05 Jan 2027
        28 Dec 30 Dec 99 SYNTHETIC 45.90
        25 Dec 26 Dec SYNTHETIC MARKET ST 5.00
        02 Jan 03 Jan PAYMENT THANK YOU 500.00 CR
        03 Jan 03 Jan SYNTHETIC USD 5.00 23.50
        """, today: day(2027, 1, 6)) == ["2026-12-28 -4590 99 SYNTHETIC", "2026-12-25 -500 SYNTHETIC MARKET ST",
                                         "2027-1-2 +50000 PAYMENT THANK YOU", "2027-1-3 -2350 SYNTHETIC"])
        #expect(read("24/12 SYNTHETIC 1.00") == ["2025-12-24 -100? SYNTHETIC"], "Most recent one that is past")
    }

    @Test func screenshotsAndWrappedLines() {
        #expect(read("Balance RM 1,000.00\n12 Disember 2026\nSYNTHETIC CAFE -RM12.00\nSYNTHETIC FRIEND +RM 5\nFriday, 11 Dec 2026\nSYNTHETIC SHOP - RM 1,200.00")
            == ["2026-12-12 -1200 SYNTHETIC CAFE", "2026-12-12 +500 SYNTHETIC FRIEND", "2026-12-11 -120000 SYNTHETIC SHOP"])
        #expect(read("SYNTHETIC A RM12.00\n12 Dec 2026, 2:14 PM\nSYNTHETIC B RM1.00-\n11/12/2026 14:02") == ["2026-12-12 -1200? SYNTHETIC A", "2026-12-11 -100 SYNTHETIC B"])
        let wrapped = StatementParser.read("01/12/2026 PAYMENT TO\nSYNTHETIC HOLDINGS 12.00\nLOOSE LINE\nNO DATE 5.00\n31/02/2026 BAD DATE 5.00", today: day(2026, 12, 23))
        #expect(wrapped.rows.map(\.text) == ["PAYMENT TO SYNTHETIC HOLDINGS LOOSE LINE"])
        #expect(wrapped.undated == 2)
    }

    /// Two equal payments on the statement and one in Trekk: only one of them is already there.
    @Test func eachRecordExplainsOneRow() {
        let account = UUID(), other = UUID(), date = day(2026, 12, 10)
        func tx(_ type: TransactionType, _ sen: Int, _ at: Date, _ from: UUID, to: UUID? = nil) -> Trekk.Transaction {
            Transaction(id: UUID(), type: type, amountSen: sen, occurredAt: at, accountID: from, destinationAccountID: to, source: .manual,
                        status: .confirmed, createdAt: at, updatedAt: at)
        }
        let rows = [StatementRow(id: 0, date: date, text: "A", amountSen: 500), StatementRow(id: 1, date: date, text: "A", amountSen: 500),
                    StatementRow(id: 2, date: date, text: "B", amountSen: 700, isIncoming: true), StatementRow(id: 3, date: date, text: "C", amountSen: 900)]
        let saved = [tx(.expense, 500, date + 3600, account), tx(.transfer, 700, date - 3600, other, to: account), tx(.expense, 900, date, other),
                     tx(.income, 900, date, account), tx(.expense, 900, date + 2 * 86_400, account)]
        #expect(StatementParser.known(rows, in: saved, accountID: account) == [0, 2])
    }

    @Test func savesEveryRowOrNone() throws {
        let phone = try Phone(server, clock: clock), repo = phone.repo
        let account = try repo.createAccount(name: "Synthetic", provider: .cash, startingBalanceSen: 10_000)
        try repo.setOpeningBalance(accountID: account.id, to: 20_000)
        let before = clock.time - 5 * 86_400, after = clock.time + 86_400
        var rows = [StatementRow(id: 0, date: before, text: "SYNTHETIC PARKING", amountSen: 500), StatementRow(id: 1, date: before, text: "SYNTHETIC PARKING", amountSen: 500),
                    StatementRow(id: 2, date: after, text: "SYNTHETIC", amountSen: 300, isIncoming: true)]
        try repo.importStatement(rows, accountID: account.id)
        let saved = try repo.transactions()
        #expect(saved.map(\.amountSen) == [500, 500, 300], "Equal rows are separate payments")
        #expect(try repo.balanceSen(for: account.id) == 20_300, "Payments from before the balance was set are part of it")
        #expect(saved.allSatisfy { $0.categoryIsAutomatic == true && $0.csvMetadata == nil && $0.rawNotificationText == nil })
        rows[1].amountSen = Money.maxSen + 1
        #expect(throws: RepositoryError.self) { try repo.importStatement(rows, accountID: account.id) }
        #expect(try repo.transactions().count == 3)
        withExtendedLifetime(phone) {}
    }

    /// Columns drawn apart become one line again, and a password is needed when there is one.
    @Test func readsAPDF() throws {
        func pdf(_ options: [String: Any]) -> Data {
            let format = UIGraphicsPDFRendererFormat()
            format.documentInfo = options
            return UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842), format: format).pdfData { context in
                context.beginPage()
                let font = [NSAttributedString.Key.font: UIFont.systemFont(ofSize: 10)]
                for (row, cells) in [["01/12/2026", "SYNTHETIC CAFE", "12.50", "987.50"], ["02/12/2026", "SYNTHETIC PAY", "100.00", "1,087.50"]].enumerated() {
                    for (x, cell) in zip([40, 120, 400, 500], cells) { cell.draw(at: CGPoint(x: x, y: 100 + row * 20), withAttributes: font) }
                }
            }
        }
        let expected = ["2026-12-1 -1250? SYNTHETIC CAFE", "2026-12-2 +10000 SYNTHETIC PAY"]
        #expect(read(try StatementFile.text(inPDF: pdf([:]), password: nil)) == expected)
        let locked = pdf([kCGPDFContextUserPassword as String: "synthetic", kCGPDFContextOwnerPassword as String: "owner"])
        #expect(throws: StatementFile.Failure.locked) { try StatementFile.text(inPDF: locked, password: nil) }
        #expect(throws: StatementFile.Failure.locked) { try StatementFile.text(inPDF: locked, password: "wrong") }
        #expect(read(try StatementFile.text(inPDF: locked, password: "synthetic")) == expected)
    }

    // MARK: Receipts and prices

    @Test func receiptLines() {
        let draft = ReceiptParser.draft(from: """
        SYNTHETIC MART
        30/11/2026 14:22
        9551234567890 SYNTHETIC MILK 2 6.50 13.00 SR
        2 x Teh Ais 5.00
        100 PLUS 2.50
        BREAD
        2 X 3.20 6.40
        EGGS
        9551234 2 x 6.00
        RICE 10.00
        2 x 5.00
        CARROT
        0.525 kg x 8.00 4.20
        Member discount 1.00
        SST 6% 1.20
        TOTAL RM 60.40
        CASH 100.00
        """, source: .receipt)
        #expect(draft?.amountSen == 6040)
        #expect(draft?.extra?.items == [
            ReceiptLine(name: "SYNTHETIC MILK", amountSen: 1300, quantity: 2), ReceiptLine(name: "Teh Ais", amountSen: 500, quantity: 2),
            ReceiptLine(name: "100 PLUS", amountSen: 250), ReceiptLine(name: "BREAD", amountSen: 640, quantity: 2),
            ReceiptLine(name: "EGGS", amountSen: 1200, quantity: 2), ReceiptLine(name: "RICE", amountSen: 1000, quantity: 2),
            ReceiptLine(name: "CARROT", amountSen: 420), ReceiptLine(name: "Member discount", amountSen: -100)])
        #expect(ReceiptParser.draft(from: "SYNTHETIC SHOP\nTOTAL 10.00", source: .receipt)?.extra == nil)
        #expect(TextPiece.rows([TextPiece(x: 0.8, y: 0.101, height: 0.02, text: "5.00"), TextPiece(x: 0.1, y: 0.13, height: 0.02, text: "TOTAL"),
                                TextPiece(x: 0.1, y: 0.1, height: 0.02, text: "TEA")]) == "TEA 5.00\nTOTAL")
    }

    @Test func pricesPerPieceAndCopies() {
        func bought(_ days: Double, _ shop: String, _ items: [ReceiptLine], _ type: TransactionType = .expense) -> Trekk.Transaction {
            Transaction(id: UUID(), type: type, amountSen: 100, occurredAt: day(2026, 12, 1) + days * 86_400, source: .receipt, status: .confirmed,
                        merchant: shop, createdAt: .now, updatedAt: .now, items: items)
        }
        let prices = ItemPrices.list([
            bought(0, "Synthetic A", [ReceiptLine(name: "Milk ", amountSen: 1000, quantity: 3)]),
            bought(2, "Synthetic B", [ReceiptLine(name: "MILK", amountSen: 400), ReceiptLine(name: "Discount", amountSen: -50)]),
            bought(1, "Synthetic C", [ReceiptLine(name: "milk", amountSen: 300)]),
            bought(3, "Synthetic D", [ReceiptLine(name: "milk", amountSen: 1)], .refund)])
        #expect(prices.map(\.name) == ["MILK"])
        #expect(prices.first?.purchases.map(\.unitSen) == [400, 300, 333])
        #expect(prices.first?.lowest.shop == "Synthetic C")
        #expect(prices.first?.highest.shop == "Synthetic B")

        var lent = bought(0, "Synthetic A", [])
        lent.source = .notification
        lent.rawNotificationText = "synthetic"
        lent.extra = TransactionExtra(leftOut: true, detail: "Fuel", debtID: UUID(), splitID: UUID())
        let copy = lent.duplicate(at: day(2026, 12, 9))
        #expect(copy.source == .manual)
        #expect(copy.occurredAt == day(2026, 12, 9))
        #expect(copy.extra == TransactionExtra(detail: "Fuel"))
    }
}

private extension Trekk.Transaction {
    init(id: UUID, type: TransactionType, amountSen: Int, occurredAt: Date, accountID: UUID? = nil, destinationAccountID: UUID? = nil, source: TransactionSource,
         status: TransactionStatus, merchant: String? = nil, createdAt: Date, updatedAt: Date, items: [ReceiptLine]? = nil) {
        self.init(id: id, type: type, amountSen: amountSen, occurredAt: occurredAt, accountID: accountID, destinationAccountID: destinationAccountID,
                  categoryID: nil, merchant: merchant, note: nil, source: source, status: status, paymentMethod: nil, createdAt: createdAt, updatedAt: updatedAt,
                  extra: TransactionExtra(items: items))
    }
}
