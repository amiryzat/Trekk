import Foundation
import Testing
@testable import Trekk

private func day(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 0) -> Date {
    Ledger.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
}

/// The period bar and the figures of Statistics. Android's PeriodBarTest has the same cases. All data is synthetic.
@Suite("Period bar and Statistics") struct PeriodBarTests {
    let now = day(2026, 12, 25, 12)

    @Test func rollingPeriodsEndToday() {
        let starts = DatePeriod.rolling.map { $0.days(at: now).lowerBound }
        #expect(starts == [day(2026, 12, 19), day(2026, 11, 26), day(2026, 10, 3), day(2026, 6, 26), day(2025, 12, 26)])
        #expect(DatePeriod.rolling.allSatisfy { $0.days(at: now).upperBound == day(2026, 12, 25) })
        #expect(DatePeriod.rolling.allSatisfy { TransactionFilter.dates($0).page(at: now) == .rolling })
    }

    @Test func steppingLeavesTheCurrentPeriodAndComesBackToIt() {
        let month = TransactionFilter(accountIDs: [UUID()], period: .thisMonth)
        #expect(month.spanTitle(at: now) == "This month" && month.page(at: now) == .calendar)
        let before = month.moved(by: -1, latest: now, at: now)!
        #expect(before.period == nil && before.from == day(2026, 11, 1) && before.to == day(2026, 11, 30))
        #expect(before.spanTitle(at: now) == "November 2026" && before.page(at: now) == .calendar && before.accountIDs == month.accountIDs)
        #expect(before.moved(by: 1, latest: now, at: now) == month)  // "This month" again, so it moves along with today
        #expect(month.moved(by: 1, latest: now, at: now) == nil)
        #expect(month.moved(by: 1, latest: day(2027, 1, 3), at: now)?.spanTitle(at: now) == "January 2027")  // a payment dated ahead

        #expect(TransactionFilter(period: .today).moved(by: -1, latest: now, at: now)?.spanTitle(at: now) == "24 Dec 2026")
        #expect(TransactionFilter(period: .thisWeek).moved(by: -1, latest: now, at: now)?.spanTitle(at: now) == "14 Dec – 20 Dec 2026")
        #expect(TransactionFilter(period: .thisYear).moved(by: -1, latest: now, at: now)?.spanTitle(at: now) == "2025")
        #expect(ReportPeriod(from: day(2025, 12, 26), to: day(2026, 6, 25)).title == "26 Dec 2025 – 25 Jun 2026")
        #expect(TransactionFilter().spanTitle(at: now) == "All time" && TransactionFilter().page(at: now) == .calendar)
        #expect(TransactionFilter().moved(by: -1, latest: now, at: now) == nil)
        #expect(TransactionFilter(from: day(2026, 12, 3), to: day(2026, 12, 9)).page(at: now) == .custom)
        #expect(TransactionFilter(period: .lastMonth).page(at: now) == .calendar)
    }

    @Test func theNewPeriodsAreSavedAndUnknownOnesSkipped() throws {
        let filter = TransactionFilter(name: "x", period: .last12Weeks)
        #expect(try JSONDecoder().decode(TransactionFilter.self, from: JSONEncoder().encode(filter)) == filter)
        let later = Data(#"{"id":"\#(UUID().uuidString)","period":"nextCentury"}"#.utf8)
        #expect(try JSONDecoder().decode(TransactionFilter.self, from: later).period == nil)
    }

    @Test func changesInPercent() {
        #expect(Report.percent(112, 100) == "+12%" && Report.percent(50, 100) == "-50%" && Report.percent(100, 100) == "0%")
        #expect(Report.percent(5, 0) == nil && Report.percent(5, nil) == nil && Report.percent(5, -3) == nil)
        #expect(Report.percent(1_000_000, 1) == "+999%" && Report.percent(-100, 100) == "-200%")
    }

    let created = day(2026, 1, 1)
    func account(_ sen: Int, set: Date? = nil, _ provider: Provider = .ryt) -> Account {
        Account(id: UUID(), name: "Synthetic", provider: provider, startingBalanceSen: sen, createdAt: created, updatedAt: created, balanceBaselineAt: set)
    }
    func row(_ type: TransactionType, _ sen: Int, _ date: Date, _ account: Account, to: Account? = nil, _ category: UUID? = nil) -> Transaction {
        Transaction(id: UUID(), type: type, amountSen: sen, occurredAt: date, accountID: account.id, destinationAccountID: to?.id, categoryID: category,
                    source: .manual, status: .confirmed, createdAt: date, updatedAt: date)
    }

    @Test func balancesEndAtWhatHomeShows() {
        let bank = account(10_000), cash = account(0, .cash), card = account(0, .creditCard)
        let rows = [row(.expense, 1_000, day(2026, 12, 23, 9), bank), row(.transfer, 2_000, day(2026, 12, 24, 9), bank, to: cash),
                    row(.expense, 500, day(2026, 12, 24, 10), card), row(.income, 300, day(2026, 12, 28), cash)]  // dated ahead
        let mine = BalanceHistory.accounts([bank, cash, card], chosen: [])
        #expect(mine.map(\.id) == [bank.id, cash.id])
        let days = (21...31).map { day(2026, 12, $0) }
        let all = BalanceHistory(accounts: mine, transactions: rows, days: days, end: day(2027, 1, 1), now: now)
        #expect(all.points.map(\.amountSen) == [10_000, 10_000, 9_000, 9_000, 9_300])
        #expect(all.sen == mine.reduce(0) { $0 + Ledger.balanceSen(for: $1, transactions: rows) })
        // One account, on a day that is over.
        let one = BalanceHistory(accounts: BalanceHistory.accounts([bank, cash, card], chosen: [bank.id]), transactions: rows, days: [day(2026, 12, 24)], end: day(2026, 12, 25), now: now)
        #expect(one.sen == 7_000)
        #expect(BalanceHistory(accounts: [], transactions: rows, days: days, end: day(2027, 1, 1), now: now).sen == nil)
    }

    @Test func nothingIsSaidAboutTheTimeBeforeABalanceWasSet() {
        let bank = account(5_000, set: day(2026, 12, 24, 15))
        let rows = [row(.expense, 900, day(2026, 12, 20), bank), row(.expense, 100, day(2026, 12, 25, 9), bank)]
        let days = (23...25).map { day(2026, 12, $0) }
        let history = BalanceHistory(accounts: [bank], transactions: rows, days: days, end: day(2026, 12, 26), now: now)
        #expect(history.points == [DailySpend(day: day(2026, 12, 24), amountSen: 5_000), DailySpend(day: day(2026, 12, 25), amountSen: 4_900)])
        #expect(BalanceHistory(accounts: [bank], transactions: rows, days: [day(2026, 11, 1)], end: day(2026, 12, 1), now: now).sen == nil)
    }

    @Test func incomeHasItsOwnBarsAndCategories() {
        let bank = account(0), pay = Trekk.Category(id: UUID(), name: "Salary", createdAt: created, updatedAt: created)
        let rows = [row(.income, 700, day(2026, 12, 2), bank, pay.id), row(.income, 50, day(2026, 12, 2, 5), bank), row(.expense, 90, day(2026, 12, 3), bank)]
        let report = Report(TransactionFilter(period: .thisMonth).reportPeriod(rows, at: now), transactions: rows, accounts: [bank], categories: [pay], today: now)
        #expect(report.incomeCategories.map(\.incomeSen) == [700, 50] && report.incomeCategories.map(\.name) == ["Salary", "Uncategorised"])
        #expect(report.incomeBars.count == 31 && report.incomeBars[1].amountSen == 750 && report.bars[2].amountSen == 90)
        // All time reaches from the first payment to today.
        let ever = TransactionFilter().reportPeriod(rows, at: now)
        #expect(ever.start == day(2026, 12, 2) && ever.lastDay == day(2026, 12, 25))
    }
}
