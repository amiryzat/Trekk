import Foundation
import Testing
@testable import Trekk

/// The same cases as LoggedNewsTest.kt. All data is synthetic.
@Suite("Newly logged payments")
struct LoggedNewsTests {
    private func at(_ day: Double, _ seconds: Double = 0) -> Date { Date(timeIntervalSince1970: day * 86_400 + seconds) }
    private func row(_ createdAt: Date, _ source: TransactionSource = .notification, _ status: TransactionStatus = .confirmed) -> Transaction {
        Transaction(id: UUID(), type: .expense, amountSen: 100, occurredAt: createdAt, accountID: UUID(), source: source, status: status,
                    createdAt: createdAt, updatedAt: createdAt)
    }

    @Test func onlyWhatWasLoggedByItselfSinceThen() {
        let alert = row(at(11)), pay = row(at(12), .wallet)
        let rows = [row(at(5)), alert, pay, row(at(13), .manual), row(at(14), .csv), row(at(15), .notification, .needsReview), row(at(16), .notification, .discarded)]
        #expect(LoggedNews.list(rows, .init(since: at(10))) == [alert, pay])
    }

    @Test func aLatePaymentFromAnotherPhoneIsStillNew() {
        let here = row(at(20)), there = row(at(20, -1))  // logged earlier, synced later
        let seen = LoggedNews.mark([here.id], in: [here], .init(since: at(10)), now: at(20, 5))
        #expect(LoggedNews.list([here], seen).isEmpty)
        #expect(LoggedNews.list([here, there], seen) == [there])
    }

    @Test func forgetsAfterAWeekWithoutShowingItAgain() {
        let old = row(at(20)), recent = row(at(26))
        let seen = LoggedNews.mark([old.id, recent.id], in: [old, recent], .init(since: at(10)), now: at(28))
        #expect(seen == .init(since: at(21), ids: [recent.id]))
        #expect(LoggedNews.list([old, recent], seen).isEmpty)
    }

    @Test func countsInWords() {
        #expect(LoggedNews.title(1) == "Logged 1 new transaction")
        #expect(LoggedNews.title(2) == "Logged 2 new transactions")
    }
}
