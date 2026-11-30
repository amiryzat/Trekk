import Foundation
import SwiftData
import Testing
@testable import Trekk

/// All data here is synthetic.
@MainActor
@Suite("Basic MVP")
struct BasicMVPTests {
    @Test func categoryAppearanceAndBudgetPersist() throws {
        let (repo, _) = try makeRepo()
        let category = try repo.createCategory(name: "Synthetic", symbolName: "star", colorHex: 0x60A5FA)
        let budget = try repo.setBudget(categoryID: category.id, limitSen: 25_000)

        #expect(try repo.categories().first?.symbolName == "star")
        #expect(try repo.categories().first?.colorHex == 0x60A5FA)
        #expect(try repo.budgets().first == budget)
    }

    @Test func recurringItemGeneratesOnlyOncePerDueMonth() throws {
        let (repo, now) = try makeRepo()
        let account = try repo.createAccount(name: "Synthetic card", provider: .creditCard)
        _ = try repo.createRecurringTransaction(type: .expense, amountSen: 1_500, accountID: account.id,
            categoryID: nil, merchant: "Synthetic subscription", note: nil, firstDueDate: now)

        try repo.generateDueRecurringTransactions()
        try repo.generateDueRecurringTransactions()

        #expect(try repo.transactions().count == 1)
        #expect((try repo.recurringTransactions().first?.nextDueDate ?? now) > now)
    }

    @Test func savingsGoalPersistsAndUpdates() throws {
        let (repo, _) = try makeRepo()
        let goal = try repo.saveGoal(name: "Synthetic goal", targetSen: 100_000, savedSen: 25_000)
        try repo.saveGoal(id: goal.id, name: goal.name, targetSen: goal.targetSen, savedSen: 50_000)
        #expect(try repo.goals().first?.savedSen == 50_000)
    }

    @Test func dayGroupsCanSortOldestFirst() {
        let early = Date(timeIntervalSince1970: 1_700_000_000)
        let late = early.addingTimeInterval(86_400)
        let groups = Ledger.groupedByDay([transaction(at: late), transaction(at: early)], newestFirst: false)
        #expect(groups.map(\.day) == groups.map(\.day).sorted())
    }

    private func makeRepo() throws -> (Repository, Date) {
        let container = try Store.container(inMemory: true)
        retainedMVPContainers.append(container)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return (Repository(context: container.mainContext, now: { now }), now)
    }

    private func transaction(at date: Date) -> Transaction {
        Transaction(id: UUID(), type: .expense, amountSen: 100, occurredAt: date, accountID: UUID(),
                    source: .manual, status: .confirmed, createdAt: date, updatedAt: date)
    }
}

@MainActor private var retainedMVPContainers: [ModelContainer] = []
