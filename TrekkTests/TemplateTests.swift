import Foundation
import Testing
@testable import Trekk

/// Templates and subcategories. Synthetic data.
@Suite("Templates") struct TemplateTests {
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

        var renamed = old.extra
        renamed.keep(old.subcategories(from: old.choices.map { ($0.id, $0.name == "Petrol" ? "Fuel" : $0.name, nil) }))
        try repo.updateCategory(id: old.id, name: old.name, extra: renamed)
        #expect(try extra(mine).detail == "Fuel" && extra(mine).items?.count == 1 && extra(mine).leftOut == true)
        #expect(try extra(other).detail == "Petrol")
        #expect(try repo.items(Template.self).first?.detail == "Fuel")

        try repo.deleteCategory(id: old.id, reassignment: .to(new.id))
        #expect(try repo.categories().first { $0.id == new.id }?.extra.details == ["Toll", "Hotel", "Fuel"])
        #expect(try extra(mine).detail == "Fuel")
        #expect(try repo.items(Template.self).first?.categoryID == new.id)

        try repo.deleteCategory(id: new.id, reassignment: .uncategorised)
        #expect(try extra(mine).detail == nil && extra(mine).splitID == old.id && extra(mine).items?.count == 1)
        withExtendedLifetime(phone) {}
    }

    /// Android writes the same.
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
