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

    @Test func dailySpendingNetsRefundsAndIgnoresNonSpending() {
        let first = Self.kl(2026, 11, 1, 10)
        let second = Self.kl(2026, 11, 2, 18)
        let transactions = [
            tx(.expense, 2_000, first),
            tx(.refund, 500, first),
            tx(.expense, 750, second),
            tx(.income, 99_000, second),
            tx(.expense, 1_000, second, status: .needsReview),
        ]

        #expect(Ledger.dailySpending(for: transactions, inMonthOf: nov) == [
            DailySpend(day: Ledger.calendar.startOfDay(for: first), amountSen: 1_500),
            DailySpend(day: Ledger.calendar.startOfDay(for: second), amountSen: 750),
        ])
    }

    @Test func spendingTrendFillsEmptyBucketsUpToNow() {
        // 2026-11-04 is a Wednesday; the KL week starts Monday 2026-11-02.
        let now = Self.kl(2026, 11, 4, 12)
        let transactions = [
            tx(.expense, 1_000, Self.kl(2026, 11, 2, 9)),
            tx(.refund, 200, Self.kl(2026, 11, 2, 10)),
            tx(.expense, 500, Self.kl(2026, 11, 4, 8)),
            tx(.expense, 9_999, Self.kl(2026, 11, 1, 8)),  // Sunday before: outside the week
            tx(.expense, 7_000, Self.kl(2026, 10, 30, 8)),
        ]
        let week = Ledger.spendingTrend(for: transactions, range: .week, containing: now)
        #expect(week.map(\.amountSen) == [800, 0, 500])
        #expect(week.first?.day == Ledger.calendar.startOfDay(for: Self.kl(2026, 11, 2, 9)))

        let month = Ledger.spendingTrend(for: transactions, range: .month, containing: now)
        #expect(month.map(\.amountSen) == [9_999, 800, 0, 500])

        let year = Ledger.spendingTrend(for: transactions, range: .year, containing: now)
        #expect(year.count == 11)  // Jan...Nov
        #expect(year[9].amountSen == 7_000)  // Oct
        #expect(year[10].amountSen == 11_299)  // Nov
        #expect(year[0].amountSen == 0)
    }

    @Test func spendingTrendIncludesTomorrowWhenItHasSpending() {
        // Monday 2026-11-30 is "now"; an expense dated Tuesday 2026-12-01 is allowed (any date is).
        let now = Self.kl(2026, 11, 30, 16)
        let transactions = [
            tx(.expense, 2_000, Self.kl(2026, 11, 30, 16)),
            tx(.expense, 500, Self.kl(2026, 12, 1, 16)),
        ]
        let week = Ledger.spendingTrend(for: transactions, range: .week, containing: now)
        #expect(week.map(\.amountSen) == [2_000, 500])
    }

    @Test func balanceIgnoresTransactionsRecordedBeforeTheBaseline() {
        let t0 = Self.kl(2026, 11, 30, 12)
        var account = Account(id: UUID(), name: "Test", provider: .gxbank, startingBalanceSen: 9_801, createdAt: t0, updatedAt: t0)
        let old = tx(.expense, 25_500, Self.kl(2026, 11, 30, 10))
        // Dated in the future but recorded before the baseline: still already included.
        var futureDated = tx(.expense, 7_000, Self.kl(2026, 12, 2, 10))
        futureDated.createdAt = Self.kl(2026, 11, 30, 11)
        let later = tx(.expense, 500, Self.kl(2026, 12, 1, 10))
        var withAccount = [old, futureDated, later].map { t -> Transaction in var t = t; t.accountID = account.id; return t }
        #expect(Ledger.balanceSen(for: account, transactions: withAccount) == 9_801 - 25_500 - 7_000 - 500)
        account.balanceBaselineAt = Self.kl(2026, 11, 30, 12)
        #expect(Ledger.balanceSen(for: account, transactions: withAccount) == 9_801 - 500)
        withAccount.removeAll()
        #expect(Ledger.balanceSen(for: account, transactions: withAccount) == 9_801)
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

    @Test func filterByQueryAndDateRange() {
        let acct = Account(id: UUID(), name: "Maybank MAE", provider: .maybank, startingBalanceSen: 0, createdAt: nov, updatedAt: nov)
        let food = Category(id: UUID(), name: "Food", createdAt: nov, updatedAt: nov)
        let d1 = Self.kl(2026, 11, 10, 9, 0)
        let d2 = Self.kl(2026, 11, 15, 14, 0)
        let d3 = Self.kl(2026, 11, 20, 23, 59)

        var t1 = tx(.expense, 1250, d1)
        t1.merchant = "Kopi Shop"
        t1.accountID = acct.id
        t1.categoryID = food.id

        var t2 = tx(.expense, 5000, d2)
        t2.merchant = "Bookstore"
        t2.accountID = acct.id

        var t3 = tx(.expense, 900, d3)
        t3.merchant = "Kopi Night"
        t3.accountID = acct.id

        let draft = tx(.expense, 1250, d2, status: .needsReview)

        let byQuery = Ledger.filter([t1, t2, t3, draft], query: "kopi", dateRange: nil, accounts: [acct], categories: [food])
        #expect(byQuery.map(\.id) == [t1.id, t3.id])

        let byCategory = Ledger.filter([t1, t2], query: "food", dateRange: nil, accounts: [acct], categories: [food])
        #expect(byCategory.map(\.id) == [t1.id])

        let byRange = Ledger.filter([t1, t2, t3], query: "", dateRange: Self.kl(2026, 11, 12)...Self.kl(2026, 11, 20), accounts: [acct], categories: [food])
        #expect(byRange.map(\.id) == [t2.id, t3.id])
    }

    @Test func categorySpendingNetAndGrouping() {
        let cats = (1...6).map { Category(id: UUID(), name: "Cat\($0)", createdAt: nov, updatedAt: nov) }
        let other = Category(id: UUID(), name: "Other", createdAt: nov, updatedAt: nov)
        let allCats = cats + [other]

        var txs: [Transaction] = []
        for (i, c) in cats.enumerated() {
            var t = tx(.expense, (7 - i) * 1000, nov)
            t.categoryID = c.id
            txs.append(t)
        }
        var tOther = tx(.expense, 5000, nov)
        tOther.categoryID = other.id
        txs.append(tOther)

        // Refund reduces Cat1 (7000 - 1500 = 5500); transfer and income are excluded.
        var refund = tx(.refund, 1500, nov)
        refund.categoryID = cats[0].id
        txs.append(refund)
        txs.append(tx(.transfer, 9999, nov))
        txs.append(tx(.income, 8888, nov))

        let summary = Ledger.categorySpending(for: txs, categories: allCats)
        #expect(summary.totalNetSen == 7000 + 6000 + 5000 + 4000 + 3000 + 2000 + 5000 - 1500)
        // Top 4 are Cat2(6000), Cat1(5500), Cat3(5000), Other(5000); Cat4(4000) + Cat5(3000) + Cat6(2000) merge into Other(14000) -> 4 slices total
        #expect(summary.slices.map(\.name) == ["Cat2", "Cat1", "Cat3", "Other"])
        #expect(summary.slices.first(where: { $0.name == "Other" })?.amountSen == 14000)
        #expect(summary.slices.first(where: { $0.name == "Cat1" })?.amountSen == 5500)
        #expect(summary.slices.reduce(0) { $0 + $1.amountSen } == summary.totalNetSen)
    }

    @Test func categorySpendingMonthUsesKualaLumpurBoundaries() {
        let previous = tx(.expense, 90_000, Self.kl(2026, 10, 31, 23, 59, 59))
        let start = tx(.expense, 2_000, Self.kl(2026, 11, 1, 0))
        let last = tx(.expense, 3_000, Self.kl(2026, 11, 30, 23, 59, 59))
        let next = tx(.expense, 80_000, Self.kl(2026, 12, 1, 0))
        let month = Ledger.categorySpending(for: [previous, start, last, next], categories: [], inMonthOf: nov)
        #expect(month.totalNetSen == 5_000)
        #expect(month.slices.map(\.amountSen) == [5_000])
        let empty = Ledger.categorySpending(for: [previous, next], categories: [], inMonthOf: nov)
        #expect(empty.totalNetSen == 0)
        #expect(empty.slices.isEmpty)
    }

    @Test func categorySpendingRanksBySpendAndKeepsFiveCategoriesSeparate() {
        let cats = (1...5).map { Category(id: UUID(), name: "Cat\($0)", createdAt: nov, updatedAt: nov) }
        // Cat5 spends the most, Cat1 the least: the order follows spending, not name or creation order.
        let txs = cats.enumerated().map { i, c -> Transaction in
            var t = tx(.expense, (i + 1) * 1000, nov)
            t.categoryID = c.id
            return t
        }
        let summary = Ledger.categorySpending(for: txs, categories: cats)
        #expect(summary.slices.map(\.name) == ["Cat5", "Cat4", "Cat3", "Cat2", "Cat1"])  // 5 categories: no "Other"
    }

    @Test func startOfMonthUsesKualaLumpurFirstDay() {
        // 2026-11-30 17:00 UTC is already 1 Dec in Kuala Lumpur.
        let late = Date(timeIntervalSince1970: 1_796_058_000)
        #expect(Ledger.startOfMonth(containing: late) == Self.kl(2026, 12, 1, 0))
        #expect(Ledger.startOfMonth(containing: Self.kl(2026, 12, 3)) == Self.kl(2026, 12, 1, 0))
    }

    @Test func balanceAdjustmentsChangeBalanceButNotSpendingOrIncome() {
        let account = Account(id: UUID(), name: "Test", provider: .cash,
                              startingBalanceSen: 10_000, createdAt: nov, updatedAt: nov)
        var expense = tx(.expense, 2_500, nov)
        expense.accountID = account.id
        var increase = tx(.balanceIncrease, 400, nov)
        increase.accountID = account.id
        var decrease = tx(.balanceDecrease, 1_000, nov)
        decrease.accountID = account.id
        let transactions = [expense, increase, decrease]

        #expect(Ledger.balanceSen(for: account, transactions: transactions) == 6_900)
        #expect(Ledger.totals(for: transactions, inMonthOf: nov) ==
                MonthTotals(spendingSen: 2_500, incomeSen: 0))
        #expect(Ledger.categorySpending(for: transactions, categories: []).totalNetSen == 2_500)
    }
}
