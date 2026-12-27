import CoreGraphics
import Foundation
import Testing
@testable import Trekk

private func day(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 0) -> Date {
    Ledger.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
}

/// Reports, the health score, the Money Plan and Net Worth. Android's ReportsTest has the same cases. All data is synthetic.
@Suite("Reports and plans") struct ReportsTests {
    let bank = Account(id: UUID(), name: "Synthetic Bank", provider: .ryt, startingBalanceSen: 0, createdAt: day(2026, 9, 1), updatedAt: day(2026, 9, 1))
    let cash = Account(id: UUID(), name: "Synthetic Cash", provider: .cash, startingBalanceSen: 0, createdAt: day(2026, 9, 1), updatedAt: day(2026, 9, 1))
    let food = Trekk.Category(id: UUID(), name: "Food", createdAt: day(2026, 9, 1), updatedAt: day(2026, 9, 1))
    let fun = Trekk.Category(id: UUID(), name: "Entertainment", createdAt: day(2026, 9, 1), updatedAt: day(2026, 9, 1))
    let other = Trekk.Category(id: UUID(), name: "Synthetic Hobby", createdAt: day(2026, 9, 1), updatedAt: day(2026, 9, 1))
    let today = day(2026, 12, 23, 12)

    func row(_ sen: Int, _ date: Date, _ type: TransactionType = .expense, _ category: Trekk.Category? = nil, shop: String? = nil, detail: String? = nil,
             leftOut: Bool? = nil, status: TransactionStatus = .confirmed, to: UUID? = nil, recorded: Date? = nil) -> Transaction {
        Transaction(id: UUID(), type: type, amountSen: sen, occurredAt: date, accountID: bank.id, destinationAccountID: to, categoryID: category?.id, merchant: shop,
                    source: .manual, status: status, createdAt: recorded ?? date, updatedAt: recorded ?? date, extra: TransactionExtra(leftOut: leftOut, detail: detail))
    }

    var rows: [Transaction] {
        [row(300_000, day(2026, 12, 1), .income), row(1_000, day(2026, 12, 1), .expense, food, shop: "Synthetic Cafe", detail: "Coffee"),
         row(2_500, day(2026, 12, 5), .expense, food, shop: "synthetic cafe"), row(500, day(2026, 12, 6), .refund, food, shop: "Synthetic Cafe"),
         row(4_000, day(2026, 12, 31, 23), .expense, fun, shop: "Synthetic Cinema"), row(700, day(2026, 12, 9)),
         row(9_999, day(2026, 12, 9), .expense, food, leftOut: true), row(8_888, day(2026, 12, 9), .expense, food, status: .needsReview),
         row(50_000, day(2026, 12, 10), .transfer, to: cash.id),
         row(3_000, day(2026, 11, 30, 23), .expense, food), row(1_200, day(2026, 11, 3), .expense, fun), row(6_000, day(2027, 1, 1), .expense, food)]
    }

    func report(_ period: ReportPeriod, _ rows: [Transaction]) -> Report {
        Report(period, transactions: rows, accounts: [bank, cash], categories: [food, fun, other], today: today)
    }

    @Test func totalsEqualHomeAndTransactions() {
        let rows = rows  // one set: every read makes new ids
        let report = report(ReportPeriod(.month, containing: today), rows)
        #expect(report.totals == Ledger.totals(for: rows, inMonthOf: today))
        #expect(report.totals == MonthTotals(spendingSen: 7_700, incomeSen: 300_000))
        let spending = Ledger.categorySpending(for: rows, categories: [food, fun, other], inMonthOf: today)
        #expect(spending.totalNetSen == report.totals.spendingSen)
        #expect(report.categories.map(\.spendingSen) == [4_000, 3_000, 700] && report.categories.map(\.name) == ["Entertainment", "Food", "Uncategorised"])
        #expect(Dictionary(uniqueKeysWithValues: spending.slices.map { ($0.name, $0.amountSen) }) == Dictionary(uniqueKeysWithValues: report.categories.map { ($0.name, $0.spendingSen) }))
        // Chosen days show the same rows as the date filter in Transactions.
        let dates = ReportPeriod(from: day(2026, 12, 31), to: day(2026, 12, 1))
        let listed = Ledger.filter(rows, query: "", dateRange: day(2026, 12, 1)...day(2026, 12, 31), accounts: [bank, cash], categories: [food, fun, other])
        #expect(Set(self.report(dates, rows).rows.map(\.id)) == Set(listed.map(\.id)) && listed.count == 8)
        // Every part adds up to the total.
        for lines in [report.categories, report.accounts] { #expect(lines.reduce(0) { $0 + $1.spendingSen } == 7_700) }
        #expect(report.bars.reduce(0) { $0 + $1.amountSen } == 7_700 && report.bars.count == 31)
        #expect(report.barParts.map { $0.values.reduce(0, +) } == report.bars.map(\.amountSen))
        #expect(report.incomeBarParts.map { $0.values.reduce(0, +) } == report.incomeBars.map(\.amountSen))
        for line in report.categories + report.accounts + report.shops {
            #expect(Report.totals(report.rows(for: line.id, accounts: [bank, cash], categories: [food, fun, other])).spendingSen == line.spendingSen)
        }
        #expect(report.shops.map(\.spendingSen) == [4_000, 3_000] && report.biggest.first?.spendingSen == 4_000)
        #expect(Report.details(report.rows.filter { $0.categoryID == food.id && $0.spendingSen != 0 }, in: food) == [CategorySpend(name: "No subcategory", amountSen: 2_000), CategorySpend(name: "Coffee", amountSen: 1_000)])
        let year = self.report(ReportPeriod(.year, containing: today), rows)
        #expect(year.barsAreMonths && year.bars.count == 12 && year.bars.reduce(0) { $0 + $1.amountSen } == year.totals.spendingSen)
    }

    @Test func comparesTheSameNumberOfDays() {
        let running = ReportPeriod(.month, containing: today).comparison(today: today)
        #expect(running.now.days == 23 && running.before.title == "1 Nov – 23 Nov 2026")
        let ended = ReportPeriod(.month, containing: day(2026, 11, 5)).comparison(today: today)
        #expect(ended.now.title == "November 2026" && ended.before.title == "October 2026")
        // 30 days into March there is no 30th day of February to stop at.
        #expect(ReportPeriod(.month, containing: day(2026, 3, 30)).comparison(today: day(2026, 3, 30)).before.title == "February 2026")
        let week = ReportPeriod(.week, containing: today)
        #expect(week.title == "21 Dec – 27 Dec 2026" && week.moved(by: -1).title == "14 Dec – 20 Dec 2026")
        let dates = ReportPeriod(from: day(2026, 12, 1), to: day(2026, 12, 10))
        #expect(dates.days == 10 && dates.moved(by: -1).title == "21 Nov – 30 Nov 2026")
        let report = report(ReportPeriod(.month, containing: today), rows)
        #expect(report.soFar.spendingSen == 3_700 && report.before?.spendingSen == 1_200) // neither 31 Dec nor 30 Nov
        #expect(report.change(3_700, 1_200) == "RM25.00 more than 1 Nov – 23 Nov 2026")
    }

    func monthly(_ rows: [Transaction], accounts: [Account], budgets: [Budget] = []) -> MonthlyReport {
        MonthlyReport(ReportPeriod(.month, containing: day(2026, 11, 1)), transactions: rows, accounts: accounts, categories: [food, fun], budgets: budgets, subscriptions: [],
                      ledger: PayLaterLedger(purchases: [], payments: []), plansInBills: [], today: today)
    }

    @Test func scoreLeavesOutPartsWithoutData() {
        let kept = Budget(id: UUID(), categoryID: food.id, limitSen: 20_000, createdAt: day(2026, 11, 2), updatedAt: day(2026, 11, 2))
        let late = Budget(id: UUID(), categoryID: fun.id, limitSen: 1, createdAt: day(2026, 12, 2), updatedAt: day(2026, 12, 2))
        let rows = [row(100_000, day(2026, 11, 1), .income), row(10_000, day(2026, 11, 2), .expense, food), row(80_000, day(2026, 11, 30, 23), .expense, fun)]
        #expect(MonthlyReport.months(rows, today: today).map(\.title) == ["November 2026"])
        let full = monthly(rows, accounts: [bank, cash], budgets: [kept, late])
        // 10% left is half of the points; RM100.00 covers 3 days at RM30.00; the later budget doesn't count.
        #expect(full.parts.map(\.points) == [50, 3, 100, nil])
        #expect(full.score == 51) // (30×50 + 25×3 + 25×100) ÷ 80
        #expect(full.budgets.map(\.kept) == [true])

        // A balance set in December says nothing about the end of November.
        var set = bank
        set.balanceBaselineAt = day(2026, 12, 4); set.startingBalanceSen = 900_000
        let unknown = monthly(rows, accounts: [set])
        #expect(unknown.parts.map(\.points) == [50, nil, nil, nil] && unknown.score == nil)
        #expect(monthly([], accounts: []).score == nil)
    }

    @Test func planSharesOutIncome() throws {
        #expect(MoneyPlan.current([]) == MoneyPlan())
        let own = MoneyPlan(needsPercent: 60, wantsPercent: 20), stray = MoneyPlan(id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, needsPercent: 10, wantsPercent: 10, savingsPercent: 80)
        #expect(MoneyPlan.current([stray, own]) == own && MoneyPlan.current([own, stray]) == own)
        #expect(!MoneyPlan(needsPercent: 60).isValid && !MoneyPlan(needsPercent: 130, wantsPercent: -50).isValid)

        let rows = rows + [row(100, day(2026, 12, 2), .expense, other)]
        let month = MoneyPlanMonth(MoneyPlan(), month: today, transactions: rows, categories: [food, fun, other])
        let parts: [Int?] = [month.needsSen, month.wantsSen, month.undecidedSen, month.savedSen]
        #expect(parts == [3_000, 4_000, 800, 292_200])
        var hobby = other
        hobby.extra.isNeed = false
        let odd = MoneyPlanMonth(MoneyPlan(incomeSen: 101), month: today, transactions: rows, categories: [food, fun, hobby])
        #expect(odd.wantsSen == 4_100 && [odd.needsTargetSen, odd.wantsTargetSen, odd.savingsTargetSen] == [50, 30, 21])
    }

    func worth(_ accounts: [Account], _ rows: [Transaction], purchases: [PayLaterPurchase] = [], payLater: Set<UUID> = [], assets: [Asset] = [], debts: [Debt] = []) -> NetWorth {
        NetWorth(accounts: accounts, transactions: rows, purchases: purchases, payments: PayLaterLedger.payments(from: rows, purchases: purchases, accountIDs: payLater),
                 payLaterIDs: payLater, assets: assets, debts: debts, today: today)
    }

    @Test func historyStopsWhereABalanceIsUnknown() {
        let rows = [row(10_000, day(2026, 9, 10), .income), row(2_000, day(2026, 11, 10)), row(1_000, day(2026, 12, 10))]
        let plain = worth([bank, cash], rows)
        #expect(plain.points.map(\.sen) == [10_000, 10_000, 8_000, 7_000] && plain.totalSen == 7_000)
        #expect(plain.points.first?.day == day(2026, 9, 30))
        var set = bank
        set.balanceBaselineAt = day(2026, 11, 5); set.startingBalanceSen = 50_000
        #expect(worth([set, cash], rows).points.map(\.sen) == [48_000, 47_000]) // October isn't known
        var hidden = set
        hidden.extra.leftOutOfNetWorth = true
        let left = worth([hidden, cash], rows)
        #expect(left.totalSen == 0 && left.leftOut.map(\.sen) == [47_000])

        var car = Asset(name: "Synthetic Car")
        car.set(900_000, on: day(2026, 12, 1)); car.set(1_000_000, on: day(2026, 10, 15)); car.set(950_000, on: day(2026, 10, 15))
        #expect(car.values.map(\.amountSen) == [950_000, 900_000])
        #expect(worth([bank], rows, assets: [car]).points.map(\.sen) == [960_000, 958_000, 907_000])
        car.isDebt = true
        #expect(worth([bank], rows, assets: [car]).totalSen == 7_000 - 900_000)
    }

    @Test func plansAndPeopleCountAsTheyStoodThen() {
        let later = Account(id: UUID(), name: "Synthetic Later", provider: .paylater, startingBalanceSen: 0, createdAt: day(2026, 9, 1), updatedAt: day(2026, 9, 1))
        var plan = PayLaterPurchase(accountID: later.id, item: "Synthetic Item", purchaseDate: day(2026, 10, 5), originalPriceSen: 3_000, tenure: 3,
                                    schedule: PayLaterMath.schedule(total: 3_000, count: 3, firstDue: day(2026, 11, 5)), createdAt: day(2026, 10, 5), updatedAt: day(2026, 10, 5))
        plan.reminderPaidNumbers = [1]
        var paid = row(1_000, day(2026, 12, 5))
        paid.payLaterPurchaseID = plan.id
        let rows = [row(10_000, day(2026, 9, 10), .income), paid]
        let result = worth([bank, later], rows, purchases: [plan], payLater: [later.id])
        #expect(result.points.map(\.sen) == [10_000, 7_000, 8_000, 8_000])
        #expect(result.owe.map(\.sen) == [1_000] && result.own.map(\.sen) == [9_000])

        let debt = Debt(person: "Synthetic Friend", direction: .lent, amountSen: 4_000, date: day(2026, 10, 20))
        var lent = row(4_000, day(2026, 10, 20), leftOut: true), back = row(1_500, day(2026, 12, 2), .income, leftOut: true)
        lent.extra.debtID = debt.id; back.extra.debtID = debt.id
        let people = worth([bank], [rows[0], lent, back], debts: [debt])
        #expect(people.points.map(\.sen) == [10_000, 10_000, 10_000, 10_000]) // lending moves money, it isn't lost
        #expect(people.own.map(\.sen) == [7_500, 2_500])
    }

    @Test func sameJSONAsAndroid() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var asset = Asset(id: UUID(uuidString: "11111111-2222-4333-8444-55555555AAAA")!, name: "Synthetic Car")
        asset.set(900_000, on: day(2026, 12, 25))
        #expect(String(decoding: try encoder.encode(asset), as: UTF8.self)
            == #"{"id":"11111111-2222-4333-8444-55555555AAAA","isDebt":false,"name":"Synthetic Car","values":[{"amountSen":900000,"date":819820800}]}"#)
        #expect(String(decoding: try encoder.encode(MoneyPlan(id: asset.id, incomeSen: 500)), as: UTF8.self)
            == #"{"id":"11111111-2222-4333-8444-55555555AAAA","incomeSen":500,"needsPercent":50,"savingsPercent":20,"wantsPercent":30}"#)
    }

    @MainActor @Test func pdfFitsOnTwoPages() throws {
        let many = (0..<60).map { row(1_000 + $0, day(2026, 12, 1 + $0 % 20), .expense, shop: "Synthetic Shop With A Very Long Name That Has To Be Cut Somewhere \($0)") }
        let document = try #require(CGPDFDocument(CGDataProvider(data: ReportPDF.data(report(ReportPeriod(.month, containing: today), many)) as CFData)!))
        #expect((1...2).contains(document.numberOfPages))
    }
}

/// Through the store: the switch, the choice and the plan, and what an edit must keep.
@MainActor @Suite("Plans in the store") struct PlanStoreTests {
    @Test func detailsAreSavedAndKept() throws {
        let phone = try Phone(FakeServer(), clock: Clock())
        try withExtendedLifetime(phone) {
            let repo = phone.repo
            let account = try repo.createAccount(name: "Synthetic Child", provider: .cash, extra: AccountExtra(leftOutOfNetWorth: true, note: "Synthetic", order: 3))
            try repo.updateAccount(id: account.id, name: "Synthetic Child 2", provider: .cash)
            #expect(try repo.accounts().first { $0.id == account.id }?.extra == AccountExtra(leftOutOfNetWorth: true, note: "Synthetic", order: 3))
            let category = try repo.createCategory(name: "Synthetic Hobby")
            try repo.setNeed(true, categoryID: category.id)
            #expect(try repo.categories().first { $0.id == category.id }?.countsAsNeed == true)
            try repo.setNeed(nil, categoryID: category.id)
            #expect(try repo.categories().first { $0.id == category.id }?.countsAsNeed == nil)
            try repo.save(MoneyPlan(needsPercent: 60, wantsPercent: 20))
            try repo.save(MoneyPlan(needsPercent: 70, wantsPercent: 10))
            #expect(try repo.items(MoneyPlan.self) == [MoneyPlan(needsPercent: 70, wantsPercent: 10)])
        }
    }
}
