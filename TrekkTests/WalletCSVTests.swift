import Foundation
import SwiftData
import Testing
@testable import Trekk

/// Synthetic fixtures only; no user CSV data is bundled.
@Suite("Wallet CSV")
struct WalletCSVTests {
    private func file(amount: String = "-12.34", type: String = "Expenses", date: String = "2026-10-04 13:14:15",
                      note: String = "Synthetic; note\nwith \"quotes\"", currency: String = "MYR") -> String {
        let fields = ["Test account", "Test custom", currency, amount, type, "DEBIT_CARD", note, date, "false", "Test payee", "test,label", "true"]
        return "\u{FEFF}account;category;currency;amount;type;payment_type;note;date;transfer;payee;labels;custom_category\r\n"
            + fields.map(WalletCSV.escape).joined(separator: ";") + "\r\n"
    }

    @Test func readsQuotedBOMAndExactAmountsAndDates() throws {
        let row = try #require(WalletCSV.parse(file()).first)
        #expect(row.amountSen == 1234)
        #expect(row.type == .expense)
        #expect(row.paymentMethod == .debitCard)
        #expect(row.fields["note"] == "Synthetic; note\nwith \"quotes\"")
        #expect(row.fields["labels"] == "test,label")
        #expect(WalletCSV.formatter().string(from: row.date) == "2026-10-04 13:14:15")
        let income = try #require(WalletCSV.parse(file(amount: "45.67", type: "Income")).first)
        #expect(income.amountSen == 4567)
        #expect(income.type == .income)
    }

    @Test func optionalFieldsAndPaymentMethods() throws {
        let methods: [(String, PaymentMethod)] = [("DEBIT_CARD", .debitCard), ("MOBILE_PAYMENT", .mobilePayment),
            ("TRANSFER", .bankTransfer), ("WEB_PAYMENT", .webPayment), ("VOUCHER", .voucher)]
        for (code, method) in methods {
            let row = try #require(WalletCSV.parse(file(note: "").replacingOccurrences(of: "DEBIT_CARD", with: code)).first)
            #expect(row.paymentMethod == method)
            #expect(row.fields["note"] == "")
        }
        let minimal = "account;currency;amount;type;date\nTest account;MYR;1.00;Income;2026-10-04 13:14:15"
        let row = try #require(WalletCSV.parse(minimal).first)
        #expect(row.category.isEmpty)
        #expect(row.paymentMethod == nil)
    }

    @Test func rejectsMalformedOrInconsistentRows() {
        for text in [file(amount: "12.34"), file(amount: "-12.345"), file(amount: "0"),
                     file(date: "2026-02-30 12:00:00"), file(currency: "USD"),
                     file(type: "Unknown"), file() + "\"unclosed", file() + "wrong;columns"] {
            #expect(throws: CSVImportError.self) { try WalletCSV.parse(text) }
        }
    }

    /// "Ryt Bank" in a file once made a second account beside "RYT", and November's payments moved the total.
    @MainActor @Test func aBanksNameGoesToTheAccountAtThatBank() throws {
        let container = try Store.container(inMemory: true)
        let day = try #require(WalletCSV.formatter().date(from: "2026-11-01 00:00:00"))
        let repo = Repository(context: container.mainContext, now: { day })
        let mine = try repo.createAccount(name: "RYT", provider: .ryt)
        try repo.setOpeningBalance(accountID: mine.id, to: 50_000)
        func rows(_ name: String, _ date: String = "2026-10-04 13:14:15") throws -> [WalletCSVRow] {
            try WalletCSV.parse(file(date: date).replacingOccurrences(of: "Test account", with: name))
        }
        let old = try rows("Ryt Bank")
        let preview = try repo.previewCSV(old)
        #expect(preview.newAccounts.isEmpty)
        #expect(preview.matchedAccounts == ["Ryt Bank → RYT"])
        _ = try repo.importCSV(old)
        #expect(try repo.transactions().first?.accountID == mine.id)
        #expect(try repo.balanceSen(for: mine.id) == 50_000)
        #expect(try repo.previewCSV(old).rows.isEmpty)
        #expect(try repo.previewCSV(rows("RYT")).rows.isEmpty)
        _ = try repo.importCSV(rows("ryt bank", "2026-11-02 10:00:00"))
        #expect(try repo.balanceSen(for: mine.id) == 50_000 - 1234)
        // Not a bank's plain name, or two accounts at the bank: no guess.
        #expect(try repo.previewCSV(rows("Ryt Savings")).newAccounts == ["Ryt Savings"])
        _ = try repo.createAccount(name: "RYT joint", provider: .ryt)
        #expect(try repo.previewCSV(rows("Ryt Bank", "2026-10-05 10:00:00")).newAccounts == ["Ryt Bank"])
    }

    @MainActor @Test func importsAtomicallyDeduplicatesAndRoundTripsMetadata() throws {
        let container = try Store.container(inMemory: true)
        let repo = Repository(context: container.mainContext)
        let rows = try WalletCSV.parse(file())
        let preview = try repo.previewCSV(rows + rows)
        #expect(preview.rows.count == 1)
        #expect(preview.skipped == 1)
        #expect(preview.newAccounts == ["Test account"])
        #expect(preview.newCategories == ["Test custom"])
        _ = try repo.importCSV(rows + rows)
        #expect(try repo.importCSV(rows).rows.isEmpty)
        let tx = try #require(repo.transactions().first)
        #expect(tx.paymentMethod == .debitCard)
        #expect(try repo.balanceSen(for: #require(tx.accountID)) == -1234)
        let exported = try WalletCSV.parse(repo.exportCSV())
        #expect(exported.count == 1)
        #expect(exported[0].fields["note"] == rows[0].fields["note"])
        #expect(exported[0].fields["labels"] == "test,label")
        #expect(exported[0].fields["custom_category"] == "true")
        #expect(exported[0].key == rows[0].key)
        #expect(try repo.previewCSV(exported).rows.isEmpty)
        try repo.updateTransaction(id: tx.id, TransactionDraft(type: tx.type, amountSen: tx.amountSen,
            occurredAt: tx.occurredAt, accountID: tx.accountID, categoryID: tx.categoryID,
            merchant: tx.merchant, note: tx.note, source: .csv))
        let edited = try #require(WalletCSV.parse(repo.exportCSV()).first)
        #expect(edited.paymentMethod == nil)
        #expect(edited.fields["payment_type"] == "")
        #expect(edited.fields["labels"] == "test,label")
        var invalid = rows[0]
        invalid.fields["account"] = "Another synthetic account"
        invalid.amountSen = 0
        #expect(throws: RepositoryError.self) { try repo.importCSV([invalid]) }
        #expect(try repo.accounts().count == 1)
        #expect(try repo.transactions().count == 1)
    }

    @MainActor @Test func matchesExistingTransactionsWithoutImportMetadata() throws {
        let container = try Store.container(inMemory: true)
        let repo = Repository(context: container.mainContext)
        let account = try repo.createAccount(name: "Test account", provider: .other)
        let row = try #require(WalletCSV.parse(file()).first)
        _ = try repo.addTransaction(TransactionDraft(type: .expense, amountSen: row.amountSen,
            occurredAt: row.date, accountID: account.id, merchant: row.fields["payee"], note: row.fields["note"]))
        #expect(try repo.previewCSV([row]).rows.isEmpty)
    }
}
