import Foundation
import Testing
@testable import Trekk

@Suite("Validation")
struct ValidationTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let a = UUID(), b = UUID()

    func expense() -> TransactionDraft {
        TransactionDraft(type: .expense, amountSen: 1200, occurredAt: now, accountID: a)
    }

    @Test func validExpense() { #expect(expense().validate(now: now).isEmpty) }

    @Test func emptyDraftReportsRequiredFields() {
        let errors = TransactionDraft().validate(now: now)
        #expect(Set(errors) == [.missingType, .missingAmount, .missingDate, .missingAccount])
    }

    @Test func amountBounds() {
        var d = expense()
        d.amountSen = 0
        #expect(d.validate(now: now) == [.amountNotPositive])
        d.amountSen = -1
        #expect(d.validate(now: now) == [.amountNotPositive])
        d.amountSen = Money.maxSen
        #expect(d.validate(now: now).isEmpty)
        d.amountSen = Money.maxSen + 1
        #expect(d.validate(now: now) == [.amountTooLarge])
    }

    @Test func anyDateIsAllowed() {
        var d = expense()
        d.occurredAt = now.addingTimeInterval(-5 * 365 * 24 * 60 * 60)
        #expect(d.validate(now: now).isEmpty)
        d.occurredAt = now.addingTimeInterval(400 * 24 * 60 * 60)
        #expect(d.validate(now: now).isEmpty)
        d.occurredAt = nil
        #expect(d.validate(now: now) == [.missingDate])
    }

    @Test func transferRules() {
        var d = expense()
        d.type = .transfer
        #expect(d.validate(now: now) == [.missingDestination])
        d.destinationAccountID = a
        #expect(d.validate(now: now) == [.sameAccount])
        d.destinationAccountID = b
        #expect(d.validate(now: now).isEmpty)
        d.categoryID = UUID()
        #expect(d.validate(now: now) == [.categoryNotAllowedOnTransfer])
    }

    @Test func destinationOnlyForTransfers() {
        for type in [TransactionType.expense, .income, .refund] {
            var d = expense()
            d.type = type
            d.destinationAccountID = b
            #expect(d.validate(now: now) == [.destinationNotAllowed])
        }
    }

    @Test func incomeAndRefundAreValid() {
        for type in [TransactionType.income, .refund] {
            var d = expense()
            d.type = type
            #expect(d.validate(now: now).isEmpty)
        }
    }

    @Test func names() {
        #expect(NameRules.validate("  Food ", existing: []) == .success("Food"))
        #expect(NameRules.validate("   ", existing: []) == .failure(.empty))
        #expect(NameRules.validate(String(repeating: "a", count: 61), existing: []) == .failure(.tooLong))
        #expect(NameRules.validate(String(repeating: "a", count: 60), existing: []) == .success(String(repeating: "a", count: 60)))
        #expect(NameRules.validate("food", existing: ["Food"]) == .failure(.duplicate))
        #expect(NameRules.validate(" FOOD ", existing: ["Food"]) == .failure(.duplicate))
        #expect(NameRules.validate("Food", existing: ["Foods"]) == .success("Food"))
    }
}
