import Foundation
import Testing
@testable import Trekk

private func day(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 0) -> Date {
    Ledger.calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
}

/// The filters of the Transactions tab. Android's TransactionFilterTest has the same cases. All data is synthetic.
@Suite("Transaction filters") struct TransactionFilterTests {
    static let created = day(2026, 1, 1)
    let bank = Account(id: UUID(), name: "Synthetic Bank", provider: .ryt, startingBalanceSen: 0, createdAt: created, updatedAt: created)
    let wallet = Account(id: UUID(), name: "Synthetic Wallet", provider: .tng, startingBalanceSen: 0, createdAt: created, updatedAt: created)
    let cash = Account(id: UUID(), name: "Synthetic Cash", provider: .cash, startingBalanceSen: 0, createdAt: created, updatedAt: created)
    let food = Trekk.Category(id: UUID(), name: "Food", createdAt: created, updatedAt: created)
    let pay = Trekk.Category(id: UUID(), name: "Salary", createdAt: created, updatedAt: created)
    let travel = Trekk.Category(id: UUID(), name: "Transport", createdAt: created, updatedAt: created)
    let now = day(2026, 12, 25, 12)
    let rows: [Transaction]

    init() {
        func row(_ name: String, _ type: TransactionType, _ sen: Int, _ date: Date, _ account: Account, to: Account? = nil, _ category: UUID? = nil,
                 leftOut: Bool? = nil, status: TransactionStatus = .confirmed) -> Transaction {
            Transaction(id: UUID(), type: type, amountSen: sen, occurredAt: date, accountID: account.id, destinationAccountID: to?.id, categoryID: category,
                        merchant: name, source: .manual, status: status, createdAt: date, updatedAt: date, extra: TransactionExtra(leftOut: leftOut))
        }
        rows = [
            row("lunch", .expense, 1_000, day(2026, 12, 25, 9), bank, food.id),
            row("dinner", .expense, 5_000, day(2026, 12, 21), wallet, food.id),
            row("train", .expense, 2_000, day(2026, 12, 20, 23), bank, travel.id),
            row("lunch back", .refund, 400, day(2026, 12, 22), bank, food.id),
            row("salary", .income, 300_000, day(2026, 12, 1), bank, pay.id),
            row("top up", .transfer, 5_000, day(2026, 12, 21), bank, to: wallet),
            row("withdrawal", .transfer, 10_000, day(2026, 11, 30, 23), bank, to: cash),
            row("unknown", .expense, 700, day(2026, 11, 2), cash),
            row("deleted category", .expense, 300, day(2026, 1, 5), cash, UUID()),
            row("lent", .expense, 9_000, day(2026, 12, 3), bank, food.id, leftOut: true),
            row("fixed", .balanceIncrease, 5_000, day(2026, 12, 2), cash),
            row("not confirmed", .expense, 5_000, day(2026, 12, 21), bank, food.id, status: .needsReview),
        ]
    }

    var accounts: [Account] { [bank, wallet, cash] }
    var categories: [Trekk.Category] { [food, pay, travel] }
    func found(_ filter: TransactionFilter) -> [Transaction] { filter.apply(to: rows, accounts: accounts, categories: categories, now: now) }
    func names(_ filter: TransactionFilter) -> Set<String> { Set(found(filter).compactMap(\.merchant)) }

    @Test func eachFilterByItself() {
        #expect(found(TransactionFilter()).count == 11)  // all but the one waiting in Review
        #expect(names(TransactionFilter(types: [.income])) == ["salary"])
        #expect(names(TransactionFilter(types: [.income, .refund])) == ["salary", "lunch back"])
        #expect(names(TransactionFilter(categoryIDs: [food.id])) == ["lunch", "dinner", "lunch back", "lent"])
        #expect(names(TransactionFilter(categoryIDs: [food.id, travel.id])) == ["lunch", "dinner", "lunch back", "lent", "train"])
        // Transfers and corrections never have a category, so they aren't missing one.
        #expect(names(TransactionFilter(noCategory: true)) == ["unknown", "deleted category"])
        #expect(names(TransactionFilter(categoryIDs: [travel.id], noCategory: true)) == ["unknown", "deleted category", "train"])
        // Both sides of a transfer belong to it.
        #expect(names(TransactionFilter(accountIDs: [wallet.id])) == ["dinner", "top up"])
        #expect(names(TransactionFilter(query: " LUNCH ")) == ["lunch", "lunch back"])
    }

    @Test func amountsAreIncludedOnBothEnds() {
        #expect(names(TransactionFilter(minSen: 5_000, maxSen: 10_000)) == ["dinner", "top up", "withdrawal", "lent", "fixed"])
        #expect(found(TransactionFilter(minSen: 10_000, maxSen: 5_000)) == found(TransactionFilter(minSen: 5_000, maxSen: 10_000)))
        #expect(names(TransactionFilter(maxSen: 400)) == ["lunch back", "deleted category"])
        #expect(names(TransactionFilter(minSen: 300_000)) == ["salary"])
    }

    @Test func periodsFollowTheKualaLumpurCalendar() {
        #expect(DatePeriod.thisWeek.days(at: now) == day(2026, 12, 21)...day(2026, 12, 27))
        #expect(DatePeriod.thisMonth.days(at: now) == day(2026, 12, 1)...day(2026, 12, 31))
        #expect(DatePeriod.lastMonth.days(at: day(2027, 3, 31, 23)) == day(2027, 2, 1)...day(2027, 2, 28))
        #expect(DatePeriod.lastMonth.days(at: day(2027, 1, 1)) == day(2026, 12, 1)...day(2026, 12, 31))
        #expect(DatePeriod.last90Days.days(at: now) == day(2026, 9, 27)...day(2026, 12, 25))
        #expect(DatePeriod.thisYear.days(at: now) == day(2026, 1, 1)...day(2026, 12, 31))
        // The last minutes of a day belong to it.
        #expect(names(TransactionFilter(period: .thisWeek)) == ["lunch", "dinner", "lunch back", "top up"])
        #expect(names(TransactionFilter(period: .lastMonth)) == ["withdrawal", "unknown"])
        #expect(names(TransactionFilter(from: day(2026, 12, 20), to: day(2026, 12, 20))) == ["train"])
        #expect(found(TransactionFilter(from: day(2026, 12, 21), to: day(2026, 12, 20))).count == 3)  // the wrong way round
        // The moving period wins.
        #expect(names(TransactionFilter(period: .lastMonth, from: day(2026, 12, 20), to: day(2026, 12, 20))) == ["withdrawal", "unknown"])
    }

    @Test func combinedFiltersAllHold() {
        let filter = TransactionFilter(types: [.expense, .transfer], categoryIDs: [food.id], accountIDs: [bank.id, wallet.id], minSen: 1_000, maxSen: 5_000, period: .thisMonth)
        #expect(names(filter) == ["lunch", "dinner"])
        // The same rows as each filter alone, intersected.
        let alone = [TransactionFilter(types: filter.types), TransactionFilter(categoryIDs: filter.categoryIDs), TransactionFilter(accountIDs: filter.accountIDs),
                     TransactionFilter(minSen: 1_000, maxSen: 5_000), TransactionFilter(period: .thisMonth)].map(names)
        #expect(names(filter) == alone.dropFirst().reduce(alone[0]) { $0.intersection($1) })
        #expect(found(TransactionFilter(types: [.income], categoryIDs: [food.id])).isEmpty)
    }

    @Test func totalsFollowTheRowsAndCountTransfersOnce() {
        // Both accounts of the transfer are chosen: one row, once, and neither spending nor income.
        let both = TransactionFilter(accountIDs: [bank.id, wallet.id], period: .thisMonth)
        let rows = found(both)
        #expect(rows.filter { $0.type == .transfer }.count == 1)
        #expect(both.result(rows) == "7 transactions · Income RM3,000.00 · Transfers RM50.00")
        let spending = Ledger.categorySpending(for: rows, categories: categories)
        #expect(spending.totalNetSen == 1_000 + 5_000 + 2_000 - 400)  // without what was lent
        #expect(spending.totalNetSen == rows.reduce(0) { $0 + $1.spendingSen })
        #expect(spending.slices.map(\.amountSen) == [5_600, 2_000])

        let income = TransactionFilter(types: [.income, .transfer])
        #expect(income.breakdown == .income && income.result(found(income)) == "3 transactions · Transfers RM150.00")
        let received = Ledger.categorySpending(for: found(income), categories: categories, of: .income)
        #expect(received.totalNetSen == 300_000 && received.slices.map(\.name) == ["Salary"])
        #expect(TransactionFilter(types: [.transfer]).breakdown == nil)
        #expect(TransactionFilter().breakdown == .spending && TransactionFilter(types: [.refund]).breakdown == .spending)
        #expect(TransactionFilter(types: [.income]).result(found(TransactionFilter(types: [.income]))) == "1 transaction")
    }

    /// Tapping a part of the ring has to find exactly the money it stands for, also in "Other".
    @Test func everyPartOfTheRingFindsItsOwnMoney() {
        let many = (0..<8).map { Trekk.Category(id: UUID(), name: "Synthetic \($0)", createdAt: Self.created, updatedAt: Self.created) }
        var spent = many.enumerated().map { i, category in
            Transaction(id: UUID(), type: .expense, amountSen: 100 * (i + 1), occurredAt: now, accountID: bank.id, categoryID: category.id, source: .manual, status: .confirmed,
                        createdAt: now, updatedAt: now)
        }
        spent.append(Transaction(id: UUID(), type: .expense, amountSen: 50, occurredAt: now, accountID: bank.id, source: .manual, status: .confirmed, createdAt: now, updatedAt: now))
        let ring = Ledger.categorySpending(for: spent, categories: many)
        #expect(ring.slices.count == 5 && ring.slices.last?.name == "Other")
        for slice in ring.slices {
            let filter = TransactionFilter(categoryIDs: Set(slice.categoryIDs.compactMap(\.self)), noCategory: slice.categoryIDs.contains(nil))
            #expect(filter.apply(to: spent, accounts: [bank], categories: many, now: now).reduce(0) { $0 + $1.spendingSen } == slice.amountSen, "\(slice.name)")
        }
    }

    @Test func sortedByAmount() {
        let expenses = found(TransactionFilter(types: [.expense], period: .thisMonth))
        #expect(Ledger.byAmount(expenses, highestFirst: true).map(\.merchant) == ["lent", "dinner", "train", "lunch"])
        #expect(Ledger.byAmount(expenses, highestFirst: false).map(\.merchant) == ["lunch", "train", "dinner", "lent"])
        // Among equals the newest is first, both ways.
        let equals = found(TransactionFilter(minSen: 5_000, maxSen: 5_000)).filter { $0.merchant != "top up" }
        for way in [true, false] { #expect(Ledger.byAmount(equals, highestFirst: way).map(\.merchant) == ["dinner", "fixed"]) }
    }

    @Test func partsNameWhatIsOnAndSwitchOffAlone() {
        let filter = TransactionFilter(query: "lunch", types: [.refund, .expense], categoryIDs: [food.id], noCategory: true, accountIDs: [bank.id],
                                       minSen: 1_000, period: .thisMonth, sort: .highest)
        let parts = filter.parts(accounts: accounts, categories: categories)
        #expect(parts.map(\.label) == ["Expense", "Refund", "Food", "No category", "Synthetic Bank", "RM10.00 or more", "“lunch”", "This month", "Highest amount"])
        for (part, label) in parts {
            #expect(filter.removing(part).parts(accounts: accounts, categories: categories).map(\.label) == parts.map(\.label).filter { $0 != label })
        }
        var empty = parts.reduce(filter) { $0.removing($1.part) }
        #expect(!empty.isOn && empty.summary(accounts: accounts, categories: categories).isEmpty)
        empty.sort = .lowest
        #expect(!empty.isOn)  // sorting hides nothing
        #expect(TransactionFilter(maxSen: 5_000).summary(accounts: [], categories: []) == "RM50.00 or less")
        #expect(TransactionFilter(minSen: 5_000, maxSen: 1_000).summary(accounts: [], categories: []) == "RM10.00 – RM50.00")
        // A deleted account must not leave an empty list behind.
        #expect(TransactionFilter(accountIDs: [UUID()]).apply(to: rows, accounts: accounts, categories: categories, now: now).count == 11)
    }

    /// The same text is in Android's TransactionFilterTest: both apps must read and write it alike.
    static let wire = #"{"accountIDs":["11111111-2222-4333-8444-55555555AAAA"],"categoryIDs":["11111111-2222-4333-8444-55555555BBBB","11111111-2222-4333-8444-55555555CCCC"],"id":"11111111-2222-4333-8444-555555550000","maxSen":5000,"minSen":1000,"name":"Synthetic","noCategory":true,"period":"lastMonth","query":"kopi","sort":"highest","types":["expense","refund"]}"#
    /// Saved by build 90 or older.
    static let old = #"{"accountID":"11111111-2222-4333-8444-55555555AAAA","categoryID":"11111111-2222-4333-8444-55555555BBBB","from":819820800,"id":"11111111-2222-4333-8444-555555550000","name":"Old","to":819820800,"type":"expense"}"#

    @Test func storedTheSameOnBothPhones() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        func id(_ end: String) -> UUID { UUID(uuidString: "11111111-2222-4333-8444-55555555" + end)! }
        let filter = TransactionFilter(id: id("0000"), name: "Synthetic", query: "kopi", types: [.refund, .expense], categoryIDs: [id("CCCC"), id("BBBB")], noCategory: true,
                                       accountIDs: [id("AAAA")], minSen: 1_000, maxSen: 5_000, period: .lastMonth, sort: .highest)
        #expect(String(decoding: try encoder.encode(filter), as: UTF8.self) == Self.wire)
        #expect(try JSONDecoder().decode(TransactionFilter.self, from: Data(Self.wire.utf8)) == filter)

        let old = try JSONDecoder().decode(TransactionFilter.self, from: Data(Self.old.utf8))
        #expect(old == TransactionFilter(id: id("0000"), name: "Old", types: [.expense], categoryIDs: [id("BBBB")], accountIDs: [id("AAAA")],
                                         from: day(2026, 12, 25), to: day(2026, 12, 25)))
        // Something a later version adds must not lose the whole filter.
        let later = try JSONDecoder().decode(TransactionFilter.self, from: Data(#"{"id":"11111111-2222-4333-8444-555555550000","name":"Later","period":"nextCentury","sort":"random","types":["expense","barter"]}"#.utf8))
        #expect(later.types == [.expense] && later.period == nil && later.sort == .newest)
    }

    @Test func fastWithManyTransactions() {
        let many: [Transaction] = (0..<20_000).map { (i: Int) -> Transaction in
            let moved = i % 5 == 0
            return Transaction(id: UUID(), type: moved ? .transfer : .expense, amountSen: i, occurredAt: now - TimeInterval(i * 3_600), accountID: bank.id,
                               destinationAccountID: moved ? wallet.id : nil, categoryID: moved ? nil : food.id, merchant: "Synthetic", source: .manual, status: .confirmed,
                               createdAt: now, updatedAt: now)
        }
        let filter = TransactionFilter(types: [.expense], categoryIDs: [food.id], accountIDs: [bank.id], minSen: 100, maxSen: 1_000_000, period: .thisYear)
        let clock = ContinuousClock()
        let time = clock.measure { #expect(!filter.apply(to: many, accounts: accounts, categories: categories, now: now).isEmpty) }
        #expect(time < .milliseconds(500), "\(time)")
    }
}
