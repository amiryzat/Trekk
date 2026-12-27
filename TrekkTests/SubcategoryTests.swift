import Foundation
import Testing
@testable import Trekk

/// Subcategories from the picker to the reports. Android's SubcategoryTest has the same cases. Synthetic data.
@Suite("Subcategories") struct SubcategoryTests {
    let id = UUID(uuidString: "11111111-2222-4333-8444-55555555AAAA")!
    func category(_ name: String, _ extra: CategoryExtra = CategoryExtra()) -> Trekk.Category {
        Trekk.Category(id: id, name: name, createdAt: .distantPast, updatedAt: .distantPast, extra: extra)
    }
    func entry(_ detail: String?, _ sub: UUID? = nil) -> CategoryPick {
        var pick = CategoryPick(main: id)
        (pick.detail, pick.subcategoryID) = (detail, sub)
        return pick
    }

    @Test func idsAreTheSameOnEveryPhone() {
        // Android's test holds the same id.
        #expect(Subcategory.id("fuel", in: id) == UUID(uuidString: "1C6C1049-029F-888C-BDAC-BCF030B9D140"))
        let fuel = category("Transport", CategoryExtra(details: ["Fuel"])).subcategories[0]
        #expect(fuel.id == Subcategory.id("fuel", in: id) && fuel.name == "Fuel")
    }

    @Test func newOnesAreOfferedOnceAndNeverComeBack() {
        let old = category("Transport", CategoryExtra(details: ["Fuel", "Mine"]))
        #expect(old.choices.map(\.name) == ["Fuel", "Mine"] + (CategoryRules.newDetails["transport"] ?? []))
        #expect(old.ownSubcategories.map(\.name) == ["Fuel", "Mine"])
        // A category without subcategories stays without; one of the user's own gets none.
        #expect(category("Transport").choices.isEmpty)
        #expect(category("Synthetic", CategoryExtra(details: ["Mine"])).choices.map(\.name) == ["Mine"])
        var edited = old
        edited.extra.keep(old.subcategories(from: old.choices.filter { $0.name != "Car Loan" }.map { ($0.id, $0.name, $0.symbol) }))
        #expect(!edited.choices.contains { $0.name == "Car Loan" } && edited.choices.count == old.choices.count - 1)
        #expect(edited.extra.details == edited.choices.map(\.name))
    }

    @Test func anOldEntryStaysReadable() throws {
        let start = category("Transport", CategoryExtra(details: ["Fuel", "Toll"]))
        let fuel = try #require(start.choices.first)
        var edited = start
        // Fuel becomes Petrol, Toll goes, a new Fuel arrives.
        edited.extra.keep(start.subcategories(from: [(fuel.id, "Petrol", "drop.fill"), (nil, "Fuel", nil), (nil, " fuel ", nil), (nil, " ", nil)]))
        #expect(edited.choices.map(\.name) == ["Petrol", "Fuel"] && Set(edited.subcategories.map(\.id)).count == edited.subcategories.count)
        #expect(edited.subcategory(of: entry("Fuel", fuel.id))?.name == "Petrol")
        #expect(edited.symbol(of: entry("Fuel", fuel.id)) == "drop.fill")
        #expect(edited.subcategory(of: entry("Toll"))?.isOffered == false && edited.label(of: entry("Toll")) == "Toll")
        #expect(edited.label(of: entry("Never seen", UUID())) == "Never seen")
        #expect(edited.subcategory(of: entry(nil)) == nil && edited.label(of: entry(nil)) == "Transport")
        // Adding a removed one again brings the same one back.
        let toll = Subcategory.id("toll", in: id)
        #expect(edited.subcategories(from: [(nil, "toll", nil)]).first == Subcategory(id: toll, name: "toll"))
    }

    @Test func everySubcategoryHasItsOwnIcon() {
        for starter in CategoryRules.starters {
            let one = category(starter.name, CategoryExtra(details: starter.details))
            let icons = one.choices.map { $0.symbol(in: one) }
            #expect(Set(icons).count == icons.count && !icons.contains(one.displaySymbol), "\(starter.name): \(zip(one.choices.map(\.name), icons).map { "\($0)=\($1)" })")
            #expect(icons.allSatisfy(CategoryRules.detailSymbols.contains), "\(starter.name) \(icons)")
        }
        for (key, names) in CategoryRules.newDetails {
            #expect(CategoryRules.starters.contains { CategoryRules.categoryKey($0.name) == key }, "\(key)")
            #expect(Set(names).count == names.count)
        }
    }

    @Test func theFilterTakesACategoryOrItsParts() throws {
        let transport = category("Transport", CategoryExtra(details: ["Fuel", "Toll"])), food = Trekk.Category(id: UUID(), name: "Food", createdAt: .now, updatedAt: .now)
        let fuel = Subcategory.id("fuel", in: id)
        func row(_ category: UUID?, _ detail: String?) -> Transaction {
            Transaction(id: UUID(), type: .expense, amountSen: 100, occurredAt: .now, categoryID: category, source: .manual, status: .confirmed, createdAt: .now, updatedAt: .now,
                        extra: TransactionExtra(detail: detail))
        }
        let rows = [row(id, "Fuel"), row(id, "Toll"), row(id, nil), row(food.id, nil), row(nil, nil)]
        func found(_ change: (inout TransactionFilter) -> Void) -> [UUID] {
            var filter = TransactionFilter()
            change(&filter)
            return filter.apply(to: rows, accounts: [], categories: [transport, food], now: .now).map(\.id)
        }
        func ids(_ places: Int...) -> Set<UUID> { Set(places.map { rows[$0].id }) }
        #expect(Set(found { $0.subcategoryIDs = [fuel] }) == ids(0))
        #expect(Set(found { $0.subcategoryIDs = [fuel]; $0.categoryIDs = [food.id] }) == ids(0, 3))
        #expect(Set(found { $0.categoryIDs = [id] }) == ids(0, 1, 2))
        #expect(Set(found { $0.query = "toll" }) == ids(1))
        var filter = TransactionFilter()
        filter.subcategoryIDs = [fuel, UUID()]
        #expect(filter.parts(accounts: [], categories: [transport, food]).map(\.1) == ["Transport: Fuel"])
        #expect(filter.without(missingFrom: [], [transport, food]).subcategoryIDs == [fuel])
        #expect(try JSONDecoder().decode(TransactionFilter.self, from: JSONEncoder().encode(filter)) == filter)
    }

    @MainActor @Test func totalsIncludeSubcategoriesOnce() throws {
        let phone = try Phone(FakeServer(), clock: Clock()), repo = phone.repo
        let account = try repo.createAccount(name: "Synthetic", provider: .cash)
        let transport = try #require(repo.categories().first { $0.name == "Transport" }), fuel = transport.choices[0], toll = transport.choices[1]
        for (sub, sen) in [(nil, 100), (fuel, 250), (toll, 400)] as [(Subcategory?, Int)] {
            var extra = TransactionExtra()
            extra.take(CategoryPick(transport, sub))
            try repo.addTransaction(TransactionDraft(type: .expense, amountSen: sen, occurredAt: repo.now(), accountID: account.id, categoryID: transport.id, extra: extra))
        }
        let rows = try repo.transactions(), categories = try repo.categories(), today = repo.now()
        let budget = Budget(id: UUID(), categoryID: transport.id, limitSen: 1_000, createdAt: today, updatedAt: today)
        #expect(BudgetPlan.status(of: budget, on: today, transactions: rows).spentSen == 750)
        let report = Report(ReportPeriod(.month, containing: today), transactions: rows, accounts: [account], categories: categories, today: today)
        #expect(report.categories.map(\.spendingSen) == [750] && report.totals.spendingSen == 750)
        let parts = Report.details(rows, in: transport)
        #expect(parts.map(\.amountSen) == [400, 250, 100] && parts.map(\.name) == [toll.name, fuel.name, "No subcategory"])
        withExtendedLifetime(phone) {}
    }

    @MainActor @Test func aMerchantRemembersItsSubcategory() throws {
        let phone = try Phone(FakeServer(), clock: Clock()), repo = phone.repo
        let account = try repo.createAccount(name: "Synthetic", provider: .ryt)
        let food = try #require(repo.categories().first { $0.name == "Food" }), sub = food.choices[1]
        // The shop list knows the main category only.
        #expect(try repo.suggestedCategory(for: "MAWAR CAFE UJIAN", type: .expense) == CategoryPick(food))
        let id = try phone.bankAlert(account, sen: 900, merchant: "MAWAR CAFE UJIAN", at: repo.now()).id
        let row = try #require(repo.transactions().first { $0.id == id })
        #expect(row.categoryID == food.id && row.extra.detail == nil)
        var extra = row.extra
        extra.take(CategoryPick(food, sub))
        try repo.updateTransaction(id: id, TransactionDraft(type: .expense, amountSen: 900, occurredAt: row.occurredAt, accountID: account.id, categoryID: food.id,
                                                            merchant: row.merchant, extra: extra))
        #expect(try repo.suggestedCategory(for: "MAWAR CAFE UJIAN", type: .expense) == CategoryPick(food, sub))
        let next = try phone.bankAlert(account, sen: 1_100, merchant: "MAWAR CAFE UJIAN", at: repo.now().addingTimeInterval(3_600))
        #expect(next.extra.subcategoryID == sub.id && next.extra.detail == sub.name)
        // Another category leaves the subcategory behind.
        let other = try #require(repo.categories().first { $0.name == "Other" })
        try repo.updateTransaction(id: id, TransactionDraft(type: .expense, amountSen: 900, occurredAt: row.occurredAt, accountID: account.id, categoryID: other.id, merchant: row.merchant))
        #expect(try #require(repo.transactions().first { $0.id == id }).extra.detail == nil)
        withExtendedLifetime(phone) {}
    }

    @MainActor @Test func aFileKeepsAndFindsSubcategories() throws {
        let phone = try Phone(FakeServer(), clock: Clock()), repo = phone.repo
        let account = try repo.createAccount(name: "Synthetic", provider: .cash)
        let transport = try #require(repo.categories().first { $0.name == "Transport" })
        var extra = TransactionExtra()
        extra.take(CategoryPick(transport, transport.choices[0]))
        try repo.addTransaction(TransactionDraft(type: .expense, amountSen: 500, occurredAt: repo.now(), accountID: account.id, categoryID: transport.id, extra: extra))
        let file = try WalletCSV.parse(repo.exportCSV())
        #expect(file[0].subcategory == transport.choices[0].name)

        let second = try Phone(FakeServer(), clock: Clock()), copy = second.repo
        _ = try copy.importCSV(file)
        let there = try #require(copy.categories().first { $0.name == "Transport" }), row = try #require(copy.transactions().first)
        #expect(there.label(of: row.extra) == transport.choices[0].name && row.categoryID == there.id)

        // Another app's category that is a subcategory here isn't made again.
        var foreign = file[0]
        foreign.fields["subcategory"] = nil
        foreign.fields["category"] = transport.choices[0].name
        let preview = try copy.previewCSV([foreign])
        #expect(preview.newCategories.isEmpty)
        #expect(foreign.pick(in: try copy.categories())?.categoryID == there.id)
        withExtendedLifetime((phone, second)) {}
    }

    @MainActor @Test func twoPhonesAgree() async throws {
        let server = FakeServer(), clock = Clock()
        let a = try Phone(server, clock: clock), b = try Phone(server, clock: clock)
        try await a.logIn(); try await b.logIn(); await a.engine.sync()
        let account = try a.repo.createAccount(name: "Synthetic", provider: .cash)
        let transport = try #require(a.repo.categories().first { $0.name == "Transport" }), fuel = transport.choices[0]
        var extra = TransactionExtra()
        extra.take(CategoryPick(transport, fuel))
        let id = try a.repo.addTransaction(TransactionDraft(type: .expense, amountSen: 500, occurredAt: a.repo.now(), accountID: account.id, categoryID: transport.id, extra: extra)).id
        await a.engine.sync(); await b.engine.sync()
        #expect(try b.repo.categories().map(\.name).sorted() == a.repo.categories().map(\.name).sorted())
        func label(_ phone: Phone) throws -> String? {
            let row = try #require(phone.repo.transactions().first { $0.id == id })
            return try phone.repo.categories().first { $0.id == row.categoryID }?.label(of: row.extra)
        }
        #expect(try label(b) == fuel.name)

        // The other phone renames it with an icon of its own, and removes another one.
        let there = try #require(b.repo.categories().first { $0.id == transport.id })
        var changed = there.extra
        changed.keep(there.subcategories(from: there.choices.dropLast().map { ($0.id, $0.id == fuel.id ? "Petrol" : $0.name, $0.id == fuel.id ? "drop.fill" : nil) }))
        try b.repo.updateCategory(id: there.id, name: there.name, symbolName: there.symbolName, colorHex: there.colorHex, extra: changed)
        await b.engine.sync(); await a.engine.sync()
        #expect(try label(a) == "Petrol")
        let here = try #require(a.repo.categories().first { $0.id == transport.id })
        #expect(here.choices.count == transport.choices.count - 1 && here.choices.first?.symbol == "drop.fill")
        #expect(try a.repo.transactions().first { $0.id == id }?.extra.detail == "Petrol")
    }

    @MainActor @Test func recurringAndSubscriptionsPassItOn() throws {
        let phone = try Phone(FakeServer(), clock: Clock()), repo = phone.repo
        let account = try repo.createAccount(name: "Synthetic", provider: .cash)
        let home = try #require(repo.categories().first { $0.name == "Home" }), rent = home.choices[0], pick = CategoryPick(home, rent)
        let now = repo.now()
        var item = RecurringTransaction(id: UUID(), type: .expense, amountSen: 700, accountID: account.id, categoryID: home.id, dayOfMonth: Ledger.calendar.component(.day, from: now),
                                        nextDueDate: Ledger.calendar.startOfDay(for: now), isActive: true, createdAt: now, updatedAt: now)
        item.extra.take(pick)
        try repo.saveRecurring(item)
        try repo.generateDueRecurringTransactions()
        #expect(CategoryPick(home.id, try #require(repo.transactions().first).extra) == pick)
        withExtendedLifetime(phone) {}
    }
}
