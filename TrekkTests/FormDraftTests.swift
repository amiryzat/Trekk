import Foundation
import Testing
@testable import Trekk

/// What was typed into a form comes back after iOS ended Trekk, and only for the same person and the same record. Synthetic data.
@MainActor @Suite("Form drafts") struct FormDraftTests {
    private let defaults = UserDefaults(suiteName: "trekk.tests.\(UUID().uuidString)")!

    @Test func everyFieldComesBack() {
        var typed = Subscription(name: "Test Stream", amountSen: 1290, cycle: .yearly, showsInBills: true, payment: .onCheck, accountID: UUID())
        typed.logo = Data([1, 2, 3]); typed.extra.isBill = true
        let draft = FormDraft("subscription", in: defaults)
        draft.keep(typed, "subscription")
        draft.keep("12.9", "amountText")
        draft.keep(UUID?.none, "categoryID")
        draft.keep(Set([1, 7]), "days")

        let again = FormDraft("subscription", in: defaults)
        #expect(again.value("subscription") == typed)  // with its id, so saving it can't make a second one
        #expect(again.value("amountText") == "12.9")
        #expect(again.value("days") == Set([1, 7]))
        let category: UUID?? = again.value("categoryID")
        #expect(category == .some(nil))  // chosen: none
        let untouched: String? = again.value("name")
        #expect(untouched == nil)

        again.clear()
        let gone: String? = draft.value("amountText")
        #expect(gone == nil)
    }

    @Test func aDraftBelongsToOneRecordAsItWas() {
        let bill = Subscription(name: "Test Power", amountSen: 100)
        FormDraft("bill", bill.id.uuidString, of: bill, in: defaults).keep("5", "amountText")
        func kept(_ bill: Subscription) -> String? { FormDraft("bill", bill.id.uuidString, of: bill, in: defaults).value("amountText") }
        #expect(kept(bill) == "5")
        #expect(kept(Subscription(name: "Test Power", amountSen: 100)) == nil)
        // Paid in the meantime: the old date must not come back with the draft.
        var paid = bill
        paid.nextBillingDate = paid.nextBillingDate.addingTimeInterval(31 * 86_400)
        #expect(kept(paid) == nil)
        let new: String? = FormDraft("bill", in: defaults).value("amountText")
        #expect(new == nil)
    }

    @Test func noDraftReachesAnotherPerson() async throws {
        let server = FakeServer(), a = try Phone(server, clock: Clock())
        try await a.logIn()
        let first = a.repo
        FormDraft("transaction", in: first.defaults).keep("Test Shop", "merchant")
        await a.engine.signOut()
        server.tables = [:]
        try await a.logIn("user-b", email: "b@example.com")
        let theirs: String? = FormDraft("transaction", in: a.repo.defaults).value("merchant")
        #expect(a.repo !== first && theirs == nil)
        let own: String? = FormDraft("transaction", in: first.defaults).value("merchant")
        #expect(own == "Test Shop")
    }
}
