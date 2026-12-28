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

    /// The values are kept between drawings, so a change that went unnoticed would leave an old amount on every page.
    @Test func keptValuesNeverOutliveAChange() throws {
        let context = ModelContext(try Store.container(inMemory: true)), kept = PaymentValues()
        func payment(_ sen: Int) -> TransactionModel {
            TransactionModel(Transaction(id: UUID(), type: .expense, amountSen: sen, occurredAt: .now, source: .manual, status: .confirmed, createdAt: .now, updatedAt: .now))
        }
        func shown() throws -> [Int] {
            let models = try context.fetch(FetchDescriptor<TransactionModel>(sortBy: [SortDescriptor(\.amountSen)]))
            let values = kept.of(models)
            #expect(values == models.map(\.value))
            return values.compactMap(\.amountSen)
        }
        final class Told: @unchecked Sendable { var isTold = false }
        let first = payment(100), second = payment(200)
        context.insert(first); context.insert(second)
        try context.save()
        #expect(try shown() == [100, 200])
        #expect(try shown() == [100, 200])
        // A page that only got the kept values is still told about the next change.
        let told = Told()
        _ = withObservationTracking { kept.of([first, second]) } onChange: { told.isTold = true }
        first.amountSen = 150
        #expect(told.isTold)
        #expect(try shown() == [150, 200])
        first.merchant = "Synthetic"
        #expect(try shown() == [150, 200])
        context.rollback()
        #expect(try shown() == [100, 200])
        context.insert(payment(300))
        #expect(try shown() == [100, 200, 300])
        context.delete(second)
        try context.save()
        #expect(try shown() == [100, 300])
    }

    @Test func figuresMeetHalfwayAlsoWhenADayComesOrGoes() {
        let old = Figures(values: ["Mon": 10.0, "Tue": 4]), new = Figures(values: ["Mon": 20.0, "Wed": 6])
        var way = new - old
        way.scale(by: 0.5)
        let half = old + way
        #expect(half["Mon"] == 15 && half["Tue"] == 2 && half["Wed"] == 3)
    }
}
