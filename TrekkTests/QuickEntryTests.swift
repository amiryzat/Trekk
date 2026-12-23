import Foundation
import Testing
@testable import Trekk

/// Typed sentences, templates and subcategories. Synthetic data.
@Suite("Sentence entry") struct QuickEntryTests {
    /// Wednesday 23 December 2026, 12:30 in Kuala Lumpur.
    let now = Ledger.calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12, minute: 30))!

    func read(_ sentence: String) -> String {
        func account(_ name: String, _ provider: Provider) -> Account {
            Account(id: UUID(), name: name, provider: provider, startingBalanceSen: 0, createdAt: now, updatedAt: now)
        }
        let accounts = [account("Maybank", .maybank), account("Reload", .tng), account("Purse", .cash), account("Daily", .ryt), account("Holiday", .ryt), account("Grab", .other), account("SPayLater", .paylater)]
        let categories = ["Food", "Groceries", "Transport", "Bills", "Shopping", "Salary", "Other"].map { Category(id: UUID(), name: $0, createdAt: now, updatedAt: now) }
        let draft = QuickEntry.read(sentence, now: now, accounts: accounts, categories: categories) { shop in
            categories.first { $0.name == CategoryRules.categoryName(forMerchant: shop) ?? "Other" }?.id
        }
        let parts = draft.occurredAt.map { Ledger.calendar.dateComponents([.day, .month, .hour, .minute], from: $0) }
        return [draft.type?.rawValue, draft.amountSen.map(String.init), parts.map { "\($0.day!)/\($0.month!) \($0.hour!):\($0.minute!)" },
                draft.merchant, draft.note, categories.first { $0.id == draft.categoryID }?.name,
                accounts.first { $0.id == draft.accountID }?.name, accounts.first { $0.id == draft.destinationAccountID }?.name]
            .map { $0 ?? "-" }.joined(separator: "|")
    }

    /// The same table is in Android's QuickEntryTest: type | sen | when | shop | note | category | account | to.
    @Test(arguments: [
        ("lunch 15 at mamak", "-|1500|-|Mamak|Lunch|Food|-|-"),
        ("lunch 15 at", "-|1500|-|-|Lunch|Food|-|-"),
        ("grab 12.50 semalam", "-|1250|22/12 12:30|Grab|-|Transport|-|-"),
        ("grab to klcc 15", "-|1500|-|Grab|To klcc|Transport|-|-"),
        ("gaji 3000", "income|300000|-|-|Gaji|Salary|-|-"),
        ("bayar gaji 500", "-|50000|-|-|Gaji|-|-|-"),
        ("transfer 50 to tng", "transfer|5000|-|-|-|-|-|Reload"),
        ("top up tng 20 dari maybank untuk tol", "transfer|2000|-|-|Tol|-|Maybank|Reload"),
        ("transfer 50 maybank tng", "transfer|5000|-|-|Maybank tng|-|-|-"),
        ("transfer 50 to ali", "-|5000|-|Ali|-|Other|-|-"),
        ("dinner rm18 yesterday maybank", "-|1800|22/12 12:30|-|Dinner|Food|Maybank|-"),
        ("paid 50 to maybank", "-|5000|-|Maybank|-|Other|-|-"),
        ("ryt 20 lunch", "-|2000|-|Ryt lunch|-|Food|-|-"),
        ("refund shopee 30", "refund|3000|-|Shopee|-|Shopping|-|-"),
        ("2 kopi 8", "-|-|-|-|2 kopi 8|Food|-|-"),
        ("2 kopi rm8", "-|800|-|-|2 kopi|Food|-|-"),
        ("rm5 lunch rm6", "-|-|-|Rm5 lunch rm6|-|Food|-|-"),
        ("7 eleven 12", "-|1200|-|7 eleven|-|Food|-|-"),
        ("99 speedmart 20.50 tunai", "-|2050|-|99 Speedmart|-|Groceries|Purse|-"),
        ("RM1,250.00 sewa", "-|125000|-|-|Sewa|Bills|-|-"),
        ("parking 50 sen", "-|50|-|-|Parking|Transport|-|-"),
        ("lunch 15.505", "-|-|-|Lunch 15.505|-|Food|-|-"),
        ("10% off shoes 90", "-|9000|-|10% off shoes|-|Shopping|-|-"),
        ("lunch 12 15 dec", "-|1200|15/12 12:30|-|Lunch|Food|-|-"),
        ("lunch 12 5/1", "-|1200|5/1 12:30|-|Lunch|Food|-|-"),
        ("dinner 40 friday", "-|4000|18/12 12:30|-|Dinner|Food|-|-"),
        ("dinner 40 last wednesday", "-|4000|16/12 12:30|-|Dinner|Food|-|-"),
        ("kopi 8 am 5", "-|500|23/12 8:0|-|Kopi|Food|-|-"),
        ("makan pukul 8 malam 12", "-|1200|-|-|Makan|Food|-|-"),
        ("", "-|-|-|-|-|-|-|-"),
    ]) func reads(_ sentence: String, _ expected: String) {
        #expect(read(sentence) == expected, "\(sentence)")
    }

    @Test func keepsWhatTheUserTyped() {
        #expect(QuickEntry.follow("", new: "1.00", old: nil, empty: "") == "1.00")
        #expect(QuickEntry.follow("1.00", new: nil, old: "1.00", empty: "") == "")
        #expect(QuickEntry.follow("9.00", new: nil, old: "1.00", empty: "") == "9.00")
        #expect(QuickEntry.follow("9.00", new: "1.00", old: "1.00", empty: "") == "9.00")
    }

    // MARK: Subcategories and templates

    /// Another account and another category hold rows that must stay as they are.
    @MainActor @Test func subcategoriesFollowTheirRows() throws {
        let phone = try Phone(FakeServer(), clock: Clock()), repo = phone.repo
        let account = try repo.createAccount(name: "Synthetic", provider: .cash)
        let old = try repo.createCategory(name: "Synthetic car", extra: CategoryExtra(details: ["Petrol", "Toll"], isNeed: true))
        let new = try repo.createCategory(name: "Synthetic travel", extra: CategoryExtra(details: ["Toll", "Hotel"]))
        func row(_ category: Trekk.Category, _ detail: String) throws -> UUID {
            try repo.addTransaction(TransactionDraft(type: .expense, amountSen: 100, occurredAt: .now, accountID: account.id, categoryID: category.id,
                extra: TransactionExtra(leftOut: true, detail: detail, splitID: old.id, items: [ReceiptLine(name: "Synthetic", amountSen: 100)]))).id
        }
        let mine = try row(old, "Petrol"), other = try row(new, "Petrol")
        let template = Template(name: "Synthetic", type: .expense, categoryID: old.id, detail: "Petrol")
        try repo.save(template)
        func extra(_ id: UUID) throws -> TransactionExtra { try #require(repo.transactions().first { $0.id == id }).extra }

        try repo.updateCategory(id: old.id, name: old.name, extra: CategoryExtra(details: ["Fuel", "Toll"], isNeed: true), renamed: ["Petrol": "Fuel"])
        #expect(try extra(mine).detail == "Fuel" && extra(mine).items?.count == 1 && extra(mine).leftOut == true)
        #expect(try extra(other).detail == "Petrol")
        #expect(try repo.items(Template.self).first?.detail == "Fuel")

        try repo.deleteCategory(id: old.id, reassignment: .to(new.id))
        #expect(try repo.categories().first { $0.id == new.id }?.extra == CategoryExtra(details: ["Toll", "Hotel", "Fuel"]))
        #expect(try extra(mine).detail == "Fuel")
        #expect(try repo.items(Template.self).first?.categoryID == new.id)

        try repo.deleteCategory(id: new.id, reassignment: .uncategorised)
        #expect(try extra(mine).detail == nil && extra(mine).splitID == old.id && extra(mine).items?.count == 1)
        withExtendedLifetime(phone) {}
    }

    /// The same text is in Android's QuickEntryTest.
    @Test func templateJSON() throws {
        let id = UUID(uuidString: "11111111-2222-4333-8444-55555555AAAA")!
        let template = Template(id: id, name: "Synthetic", type: .expense, amountSen: 1250, accountID: id, categoryID: id, detail: "Fuel", merchant: "Synthetic shop", paymentMethod: .bankTransfer)
        let wire = #"{"accountID":"11111111-2222-4333-8444-55555555AAAA","amountSen":1250,"categoryID":"11111111-2222-4333-8444-55555555AAAA","detail":"Fuel","id":"11111111-2222-4333-8444-55555555AAAA","merchant":"Synthetic shop","name":"Synthetic","paymentMethod":"bankTransfer","type":"expense"}"#
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(decoding: try encoder.encode(template), as: UTF8.self) == wire)
        #expect(try JSONDecoder().decode(Template.self, from: Data(wire.utf8)) == template)
    }
}
