import Foundation
import SwiftData
import Testing
@testable import Trekk

/// When the pages hold their figures, and how a chart gets from the old ones to the new. Made-up payments.
@MainActor
struct PaymentChangeTests {
    @Test func aPageHoldsItsFiguresOnlyWhilePaymentsChange() async throws {
        let container = try Store.container(inMemory: true), context = ModelContext(container), change = PaymentChange()
        context.insert(CategoryModel(Trekk.Category(id: UUID(), name: "Synthetic", createdAt: .now, updatedAt: .now)))
        change.willSave(context)
        #expect(!change.isHeld)
        context.insert(TransactionModel(Transaction(id: UUID(), type: .expense, amountSen: 6_000, occurredAt: .now, source: .manual, status: .confirmed, createdAt: .now, updatedAt: .now)))
        change.willSave(context)
        change.willSave(context)  // a second one before the first was shown
        #expect(change.isHeld)
        for _ in 0..<200 where change.isHeld { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!change.isHeld)
    }

    @Test func aPageBehindAnotherKeepsItsFiguresUntilItsTurn() {
        let resting = Resting<Int>(PaymentChange())  // its own: other tests save payments meanwhile
        #expect(resting.value(1) { 10 } == 10)
        #expect(resting.value(1) { 20 } == 10)
        #expect(resting.value(2) { 20 } == 20)
        #expect(resting.value(nil) { 30 } == 30)
    }

    @Test func figuresMeetHalfwayAlsoWhenADayComesOrGoes() {
        let old = Figures(values: ["Mon": 10.0, "Tue": 4]), new = Figures(values: ["Mon": 20.0, "Wed": 6])
        var way = new - old
        way.scale(by: 0.5)
        let half = old + way
        #expect(half["Mon"] == 15 && half["Tue"] == 2 && half["Wed"] == 3)
    }
}
