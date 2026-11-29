import Foundation
import Testing
@testable import Trekk

/// All data here is synthetic.
@Suite("Ledger")
struct LedgerTests {
    static func kl(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0, _ s: Int = 0) -> Date {
        Ledger.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min, second: s))!
    }

    func tx(_ type: TransactionType?, _ sen: Int?, _ date: Date?, status: TransactionStatus = .confirmed) -> Transaction {
        Transaction(id: UUID(), type: type, amountSen: sen, occurredAt: date, accountID: UUID(),
                    source: .manual, status: status, createdAt: date ?? .now, updatedAt: date ?? .now)
    }

    let nov = LedgerTests.kl(2026, 11, 15)

    @Test func transferThenPaymentCountsOnlyPayment() {
        let t = [tx(.transfer, 5000, nov), tx(.expense, 1200, nov)]
        #expect(Ledger.totals(for: t, inMonthOf: nov) == MonthTotals(spendingSen: 1200, incomeSen: 0))
    }

    @Test func twoIdenticalPurchasesBothCount() {
        let t = [tx(.expense, 1200, nov), tx(.expense, 1200, nov)]
        #expect(Ledger.totals(for: t, inMonthOf: nov).spendingSen == 2400)
    }

    @Test func refundReducesSpendingAndCanGoNegative() {
        let t = [tx(.expense, 1000, nov), tx(.refund, 1500, nov)]
        #expect(Ledger.totals(for: t, inMonthOf: nov).spendingSen == -500)
    }

    @Test func incomeIsSeparate() {
        let t = [tx(.income, 300_000, nov), tx(.expense, 1000, nov)]
        #expect(Ledger.totals(for: t, inMonthOf: nov) == MonthTotals(spendingSen: 1000, incomeSen: 300_000))
    }

    @Test func onlyConfirmedAndCompleteCount() {
        let t = [
            tx(.expense, 1000, nov, status: .needsReview), tx(.expense, 1000, nov, status: .discarded),
            tx(.expense, nil, nov), tx(nil, 1000, nov), tx(.expense, 1000, nil),
        ]
        #expect(Ledger.totals(for: t, inMonthOf: nov) == MonthTotals(spendingSen: 0, incomeSen: 0))
    }

    @Test func monthBoundaryUsesKualaLumpur() {
        let lastSecondOct = Self.kl(2026, 10, 31, 23, 59, 59)
        let firstSecondNov = Self.kl(2026, 11, 1, 0, 0, 0)
        let lastSecondNov = Self.kl(2026, 11, 30, 23, 59, 59)
        let firstSecondDec = Self.kl(2026, 12, 1, 0, 0, 0)
        let t = [tx(.expense, 100, lastSecondOct), tx(.expense, 200, firstSecondNov),
                 tx(.expense, 400, lastSecondNov), tx(.expense, 800, firstSecondDec)]
        #expect(Ledger.totals(for: t, inMonthOf: nov).spendingSen == 600)
        // 2026-10-31 16:00 UTC is already 1 Nov 00:00 in KL (UTC+8).
        let utcInstant = Date(timeIntervalSince1970: 1_793_462_400)  // 2026-10-31T16:00:00Z
        #expect(Ledger.totals(for: [tx(.expense, 100, utcInstant)], inMonthOf: nov).spendingSen == 100)
    }

    @Test func totalsIgnoreDeviceTimeZone() {
        let saved = NSTimeZone.default
        defer { NSTimeZone.default = saved }
        NSTimeZone.default = TimeZone(identifier: "America/Los_Angeles")!
        let t = [tx(.expense, 100, Self.kl(2026, 11, 1, 0, 30))]
        #expect(Ledger.totals(for: t, inMonthOf: nov).spendingSen == 100)
    }

    @Test func groupsByKLDayNewestFirst() {
        let a = tx(.expense, 1, Self.kl(2026, 11, 2, 0, 5))
        let b = tx(.expense, 2, Self.kl(2026, 11, 2, 23, 55))
        let c = tx(.expense, 3, Self.kl(2026, 11, 1, 23, 59, 59))
        let undated = tx(.expense, 4, nil)
        let groups = Ledger.groupedByDay([a, c, b, undated])
        #expect(groups.count == 2)
        #expect(groups[0].transactions.map(\.id) == [b.id, a.id])
        #expect(groups[1].transactions.map(\.id) == [c.id])
        #expect(groups[0].day == Ledger.calendar.startOfDay(for: b.occurredAt!))
    }
}
