import Foundation
import SwiftData
import Testing
@testable import Trekk

/// All data here is synthetic.
@MainActor
@Suite("Repository")
struct RepositoryTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func addToGoalAccumulatesAndRejectsBadAmounts() throws {
        let repo = try makeRepo()
        let goal = try repo.saveGoal(name: "Test goal", targetSen: 100_000, savedSen: 4_000)
        #expect(try repo.addToGoal(id: goal.id, amountSen: 1_050).savedSen == 5_050)
        #expect(throws: RepositoryError.self) { try repo.addToGoal(id: goal.id, amountSen: 0) }
        #expect(throws: RepositoryError.self) { try repo.addToGoal(id: UUID(), amountSen: 100) }
        #expect(try repo.goals().first?.savedSen == 5_050)
    }

    func makeRepo() throws -> Repository {
        let container = try Store.container(inMemory: true)
        let suite = "trekk.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        // Keep the container alive for the repo's lifetime.
        retained.append(container)
        return Repository(context: container.mainContext, now: { [now] in now }, defaults: defaults)
    }

    func expense(_ account: UUID, sen: Int = 1200, category: UUID? = nil) -> TransactionDraft {
        TransactionDraft(type: .expense, amountSen: sen, occurredAt: now, accountID: account, categoryID: category)
    }

    // MARK: seeding

    @Test func seedsDefaultsOnceEvenAfterDeletingAll() throws {
        let repo = try makeRepo()
        try repo.seedDefaultCategoriesIfNeeded()
        try repo.seedDefaultCategoriesIfNeeded()
        let cats = try repo.categories()
        #expect(Set(cats.map(\.name)) == Set(Repository.defaultCategoryNames))
        #expect(cats.count == Repository.defaultCategoryNames.count)
        for c in cats { try repo.deleteCategory(id: c.id) }
        try repo.seedDefaultCategoriesIfNeeded()
        #expect(try repo.categories().isEmpty)
    }

    @Test func addsSubscriptionsOnceToExistingInstall() throws {
        let repo = try makeRepo()
        try repo.createCategory(name: "Food")  // an install that already has categories
        try repo.seedDefaultCategoriesIfNeeded()
        let subs = try repo.categories().filter { $0.name == "Subscriptions" }
        #expect(subs.count == 1)
        try repo.deleteCategory(id: subs[0].id)
        try repo.seedDefaultCategoriesIfNeeded()
        #expect(try repo.categories().filter { $0.name == "Subscriptions" }.isEmpty)
    }

    @Test func existingDataGetsTheNewCategoriesOnce() throws {
        let repo = try makeRepo()
        let education = try repo.createCategory(name: "Education, development")
        let food = try repo.createCategory(name: "Food")
        try repo.updateCategory(id: food.id, name: "Food", extra: CategoryExtra(details: ["Mine"], isNeed: true))
        try repo.updateCategory(id: education.id, name: education.name, extra: CategoryExtra(isNeed: true))
        try repo.seedDefaultCategoriesIfNeeded()
        let all = try repo.categories()
        #expect(all.first { $0.id == food.id }?.extra.details == ["Mine"])
        #expect(all.first { $0.id == education.id }?.extra == CategoryExtra(details: ["Fees", "Courses", "Books", "Stationery"], isNeed: true))
        #expect(!all.contains { $0.name == "Education" } && !all.contains { $0.name == "Shopping" })  // a match, and an old one the user had deleted
        let care = try #require(all.first { $0.name == "Personal Care" })
        #expect(care.id == UUID(stable: "category|personal care") && care.extra.details?.first == "Haircut")
        try repo.deleteCategory(id: care.id)
        try repo.seedDefaultCategoriesIfNeeded()
        // The same for a phone that signs in later.
        repo.defaults.removeObject(forKey: Repository.laterStartersKey)
        try repo.seedDefaultCategoriesIfNeeded()
        #expect(try repo.categories().count == all.count - 1)
    }

    @Test func incomeIsNeverSortedByTheShopList() throws {
        let repo = try makeRepo()
        try repo.seedDefaultCategoriesIfNeeded()
        let all = try repo.categories()
        #expect(try repo.suggestedCategory(for: "Mawar Hair Studio", type: .income)?.categoryID == all.first { $0.name == "Income" }?.id)
        #expect(try repo.suggestedCategory(for: "Mawar Hair Studio", type: .expense)?.categoryID == all.first { $0.name == "Personal Care" }?.id)
    }

    // MARK: names

    @Test func accountNameRules() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "  Maybank  ", provider: .maybank)
        #expect(a.name == "Maybank")
        #expect(throws: RepositoryError.invalidName(.duplicate)) { try repo.createAccount(name: "maybank", provider: .other) }
        #expect(throws: RepositoryError.invalidName(.empty)) { try repo.createAccount(name: " ", provider: .other) }
        try repo.updateAccount(id: a.id, name: "MAYBANK", provider: .cash)  // own name is not a duplicate
        #expect(try repo.accounts().first?.provider == .cash)
        #expect(throws: RepositoryError.notFound) { try repo.updateAccount(id: UUID(), name: "x", provider: .other) }
    }

    @Test func categoryNameRules() throws {
        let repo = try makeRepo()
        let c = try repo.createCategory(name: "Food")
        #expect(throws: RepositoryError.invalidName(.duplicate)) { try repo.createCategory(name: "food") }
        try repo.updateCategory(id: c.id, name: "FOOD")
        #expect(try repo.categories().first?.name == "FOOD")
    }

    @Test func mergingLegacyCategoryPreservesReferencesAndHistory() throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let repo = Repository(context: context, now: { [now] in now })
        let health = try repo.createCategory(name: "Health")
        let legacy = Category(id: UUID(), name: "Health & Beauty", createdAt: now, updatedAt: now)
        context.insert(CategoryModel(legacy))
        try context.save()
        let account = try repo.createAccount(name: "Synthetic account", provider: .cash)
        var draft = expense(account.id, category: legacy.id)
        draft.note = "Synthetic expense"
        let original = try repo.addTransaction(draft)
        let budget = try repo.setBudget(categoryID: legacy.id, limitSen: 5_000)

        try repo.mergeDuplicateCategories()
        try repo.mergeDuplicateCategories()

        var expected = original
        expected.categoryID = health.id
        #expect(try repo.categories().map(\.id) == [health.id])
        #expect(try repo.transactions() == [expected])
        #expect(try repo.budgets().first?.id == budget.id)
        #expect(try repo.budgets().first?.categoryID == health.id)
    }

    @Test func confirmedMerchantCategoryOverridesKeywordsAndIgnoresAutomaticHistory() throws {
        let repo = try makeRepo()
        let account = try repo.createAccount(name: "Synthetic account", provider: .cash)
        let other = try repo.createCategory(name: "Other")
        let custom = try repo.createCategory(name: "Synthetic category")
        var draft = expense(account.id)
        draft.merchant = "Synthétique Café"
        draft.source = .wallet

        let first = try repo.addTransaction(draft, automaticallyCategorize: true)
        #expect(first.categoryID == other.id)
        #expect(first.categoryIsAutomatic == true)
        let food = try repo.createCategory(name: "Food")
        #expect(try repo.suggestedCategory(for: draft.merchant, type: .expense)?.categoryID == food.id)

        draft.categoryID = custom.id
        try repo.updateTransaction(id: first.id, draft)
        #expect(try repo.transactions().first?.categoryIsAutomatic == false)

        draft.categoryID = nil
        draft.merchant = "SYNTHETIQUE-CAFE"
        let next = try repo.addTransaction(draft, automaticallyCategorize: true)
        #expect(next.categoryID == custom.id)
        #expect(next.categoryIsAutomatic == true)
        #expect(try repo.suggestedCategory(for: "Synthetic unknown merchant", type: .expense)?.categoryID == other.id)
        #expect(try repo.suggestedCategory(for: "Synthetic unknown merchant", type: .transfer) == nil)
        #expect(try repo.suggestedCategory(for: " ", type: .expense) == nil)
    }

    @Test func backgroundCategoryOnlyFillsUntouchedLoggedExpenses() throws {
        let container = try Store.container(inMemory: true)
        retained.append(container)
        var clock = now
        let repo = Repository(context: container.mainContext, now: { clock })
        let account = try repo.createAccount(name: "Synthetic account", provider: .cash)
        let other = try repo.createCategory(name: "Other")
        let food = try repo.createCategory(name: "Food")
        var draft = expense(account.id)
        draft.merchant = "Synthetic Unknown Shop"
        draft.source = .notification
        let logged = try repo.addTransaction(draft, automaticallyCategorize: true)  // lands in Other
        let edited = try repo.addTransaction(draft, automaticallyCategorize: true)
        draft.source = .manual
        _ = try repo.addTransaction(draft)  // typed by hand: never touched

        clock = now.addingTimeInterval(60)
        var edit = draft
        edit.source = .notification
        edit.categoryID = other.id
        try repo.updateTransaction(id: edited.id, edit)  // the user kept Other on purpose

        #expect(try repo.loggedExpensesNeedingCategory().map(\.id) == [logged.id])
        try repo.setAutomaticCategory(CategoryPick(food), for: edited.id)
        try repo.setAutomaticCategory(CategoryPick(food), for: logged.id)
        let rows = try repo.transactions()
        #expect(rows.first { $0.id == logged.id }?.categoryID == food.id)
        #expect(rows.first { $0.id == logged.id }?.categoryIsAutomatic == true)
        #expect(rows.first { $0.id == edited.id }?.categoryID == other.id)
        #expect(try repo.loggedExpensesNeedingCategory().isEmpty)
    }

    @Test func automaticLogsKeepTheShortNameAndOldHistoryStillMatches() throws {
        let container = try Store.container(inMemory: true)
        retained.append(container)
        let repo = Repository(context: container.mainContext, now: { [now] in now })
        let account = try repo.createAccount(name: "Synthetic account", provider: .cash)
        _ = try repo.createCategory(name: "Food")
        let chosen = try repo.createCategory(name: "Synthetic choice")
        var draft = expense(account.id)
        draft.merchant = "7-ELEVEN MALAYSIA SDN BHD"
        draft.categoryID = chosen.id
        let typed = try repo.addTransaction(draft)
        #expect(typed.merchant == "7-ELEVEN MALAYSIA SDN BHD")  // typed names stay as typed

        draft.categoryID = nil
        draft.source = .notification
        let logged = try repo.addTransaction(draft, automaticallyCategorize: true)
        #expect(logged.merchant == "7E")
        #expect(logged.categoryID == chosen.id)
    }

    @Test func subscriptionTicksSaveOneExpenseAndKeepTheBillingDay() throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let repo = Repository(context: context, now: { [now] in now })
        let account = try repo.createAccount(name: "Synthetic account", provider: .cash)
        let category = try repo.createCategory(name: "Subscriptions")
        let jan = try #require(Ledger.calendar.date(from: DateComponents(year: 2027, month: 1, day: 31)))
        let feb = try #require(Ledger.calendar.date(from: DateComponents(year: 2027, month: 2, day: 28)))
        let mar = try #require(Ledger.calendar.date(from: DateComponents(year: 2027, month: 3, day: 31)))
        var bill = Subscription(name: "Synthetic subscription", amountSen: 1_200, nextBillingDate: jan,
                                showsInBills: true, payment: .onCheck, accountID: account.id,
                                paymentMethod: .card, categoryID: category.id)

        try repo.saveSubscription(bill)
        try repo.tickSubscriptionBill(id: bill.id, billingDate: jan)
        try repo.tickSubscriptionBill(id: bill.id, billingDate: jan)

        let transactions = try repo.transactions()
        #expect(transactions.count == 1)
        #expect(transactions.first?.accountID == account.id)
        #expect(transactions.first?.categoryID == category.id)
        #expect(transactions.first?.paymentMethod == .card)
        #expect(transactions.first?.amountSen == 1_200)
        let model = try #require(try context.fetch(FetchDescriptor<SubscriptionModel>()).first)
        #expect(model.value.nextBillingDate == feb)

        bill = model.value
        bill.payment = .reminder
        try repo.saveSubscription(bill, editing: true)
        try repo.tickSubscriptionBill(id: bill.id, billingDate: feb)
        #expect(model.value.nextBillingDate == mar)
        #expect(try repo.transactions().count == 1)
        #expect(Subscription.monthlyTotal(for: [
            Subscription(amountSen: 100, cycle: .weekly),
            Subscription(amountSen: 300, cycle: .quarterly),
            Subscription(amountSen: 1_200, cycle: .yearly),
        ]) == 633)
    }

    @Test func movingCategoryPreservesItsBudgetAndRejectsConflictingLimits() throws {
        let repo = try makeRepo()
        let account = try repo.createAccount(name: "Synthetic account", provider: .cash)
        let source = try repo.createCategory(name: "Synthetic source")
        let target = try repo.createCategory(name: "Synthetic destination")
        var draft = expense(account.id, category: source.id)
        draft.note = "Synthetic note"
        let transaction = try repo.addTransaction(draft)
        let budget = try repo.setBudget(categoryID: source.id, limitSen: 5_000)
        let conflict = try repo.setBudget(categoryID: target.id, limitSen: 9_000)

        #expect(throws: RepositoryError.categoryBudgetConflict) {
            try repo.deleteCategory(id: source.id, reassignment: .to(target.id))
        }
        #expect(try repo.transactions() == [transaction])
        #expect(try repo.budgets().count == 2)

        try repo.deleteBudget(id: conflict.id)
        try repo.deleteCategory(id: source.id, reassignment: .to(target.id))
        var expected = transaction
        expected.categoryID = target.id
        #expect(try repo.transactions() == [expected])
        #expect(try repo.categories().map(\.id) == [target.id])
        #expect(try repo.budgets().first?.id == budget.id)
        #expect(try repo.budgets().first?.categoryID == target.id)
        #expect(try repo.budgets().first?.limitSen == budget.limitSen)
    }

    @Test func deletingAnOlderSubscriptionPaymentReopensOnlyItsCycle() throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let repo = Repository(context: context, now: { [now] in now })
        let account = try repo.createAccount(name: "Synthetic subscription account", provider: .cash)
        let jan = try #require(Ledger.calendar.date(from: DateComponents(year: 2027, month: 1, day: 31)))
        let feb = try #require(Ledger.calendar.date(from: DateComponents(year: 2027, month: 2, day: 28)))
        let mar = try #require(Ledger.calendar.date(from: DateComponents(year: 2027, month: 3, day: 31)))
        let subscription = Subscription(name: "Synthetic monthly service", amountSen: 1_200, nextBillingDate: jan,
                                        showsInBills: true, payment: .onCheck, accountID: account.id)
        try repo.saveSubscription(subscription)
        let model = try #require(try context.fetch(FetchDescriptor<SubscriptionModel>()).first)

        let accidental = try #require(try repo.tickSubscriptionBill(id: subscription.id, billingDate: jan))
        #expect(accidental.subscriptionPayment?.billingDate == jan)
        #expect(model.value.nextBillingDate == feb)
        #expect(try repo.balanceSen(for: account.id) == -1_200)
        try repo.deleteTransaction(id: accidental.id)
        #expect(model.value.nextBillingDate == jan)
        #expect(try repo.balanceSen(for: account.id) == 0)

        let older = try #require(try repo.tickSubscriptionBill(id: subscription.id, billingDate: jan))
        let latest = try #require(try repo.tickSubscriptionBill(id: subscription.id, billingDate: feb))
        try repo.deleteTransaction(id: older.id)
        #expect(model.value.nextBillingDate == jan)
        #expect(model.latestPaymentID == latest.id)
        #expect(try repo.transactions().map(\.id) == [latest.id])
        #expect(try repo.balanceSen(for: account.id) == -1_200)
        let january = BillsMonth(containing: jan, subscriptions: [model.value], transactions: try repo.transactions())
        let february = BillsMonth(containing: feb, subscriptions: [model.value], transactions: try repo.transactions())
        #expect(january.remainingSen == 1_200)
        #expect(february.paidSen == 1_200)

        let replacement = try #require(try repo.tickSubscriptionBill(id: subscription.id, billingDate: jan))
        #expect(model.value.nextBillingDate == mar)
        try repo.deleteTransaction(id: latest.id)
        #expect(model.value.nextBillingDate == feb)
        try repo.deleteTransaction(id: replacement.id)
        #expect(model.value.nextBillingDate == jan)
        #expect(model.latestPaymentID == nil)
        #expect(try repo.balanceSen(for: account.id) == 0)
    }

    @Test func automaticBillsCatchUpOnceAndStayUnpaidAfterUndo() throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let due = try #require(Ledger.calendar.date(from: DateComponents(year: 2027, month: 1, day: 31)))
        let feb = try #require(Ledger.calendar.date(from: DateComponents(year: 2027, month: 2, day: 28)))
        var clock = due.addingTimeInterval(-1)
        let repo = Repository(context: context, now: { clock })
        let account = try repo.createAccount(name: "Synthetic automatic account", provider: .cash)
        var bill = Subscription(name: "Synthetic automatic bill", amountSen: 2_000, nextBillingDate: due,
                                showsInBills: true, payment: .automatic)
        try repo.saveSubscription(bill)
        clock = feb
        try repo.generateDueSubscriptionPayments()
        #expect(try repo.transactions().isEmpty)

        bill.accountID = account.id
        try repo.saveSubscription(bill, editing: true)
        try repo.generateDueSubscriptionPayments()
        let paid = try repo.transactions().sorted { ($0.occurredAt ?? .distantPast) < ($1.occurredAt ?? .distantPast) }
        #expect(paid.map(\.occurredAt) == [due, feb])
        #expect(paid.allSatisfy { $0.subscriptionPayment?.automatic == true })
        try repo.deleteTransaction(id: paid[0].id)
        try repo.generateDueSubscriptionPayments()
        #expect(try repo.transactions().map(\.id) == [paid[1].id])
        let model = try #require(try context.fetch(FetchDescriptor<SubscriptionModel>()).first)
        #expect(model.value.nextBillingDate == due)
        #expect(model.reopenedDates == [due])
        #expect(try repo.balanceSen(for: account.id) == -2_000)
    }

    @Test func monthlyBillsShowRemindersAndSeparateAccountTransfersFromOverallMoneyIn() throws {
        let container = try Store.container(inMemory: true)
        let context = container.mainContext
        let due = try #require(Ledger.calendar.date(from: DateComponents(year: 2027, month: 1, day: 29)))
        let repo = Repository(context: context, now: { due })
        let source = try repo.createAccount(name: "Synthetic source", provider: .cash)
        let destination = try repo.createAccount(name: "Synthetic destination", provider: .cash)
        try repo.addTransaction(TransactionDraft(type: .income, amountSen: 5_500, occurredAt: due, accountID: source.id))
        try repo.addTransaction(TransactionDraft(type: .transfer, amountSen: 1_000, occurredAt: due,
                                                 accountID: source.id, destinationAccountID: destination.id))
        let bill = Subscription(name: "Synthetic reminder", amountSen: 1_500, nextBillingDate: due,
                                showsInBills: true, payment: .reminder, accountID: destination.id)
        try repo.saveSubscription(bill)
        try repo.tickSubscriptionBill(id: bill.id, billingDate: due)
        let reloaded = ModelContext(container)
        let model = try #require(try reloaded.fetch(FetchDescriptor<SubscriptionModel>()).first)
        let paid = BillsMonth(containing: due, subscriptions: [model.value], transactions: try repo.transactions())
        #expect(paid.paidSen == 1_500)
        #expect(paid.remainingSen == 0)
        #expect(paid.moneyInSen == 5_500)
        #expect(paid.coverage.first?.moneyInSen == 1_000)
        #expect(try repo.transactions().count == 2)

        try repo.untickSubscriptionReminder(id: bill.id, billingDate: due)
        let updated = try #require(try context.fetch(FetchDescriptor<SubscriptionModel>()).first)
        #expect(updated.value.nextBillingDate == due)
        #expect(BillsMonth(containing: due, subscriptions: [updated.value], transactions: []).remainingSen == 1_500)
        try repo.deleteSubscription(id: bill.id)
        #expect(try context.fetch(FetchDescriptor<SubscriptionModel>()).isEmpty)
    }

    // MARK: transactions

    @Test func addsAndReadsBackExactly() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "A", provider: .tng)
        var d = expense(a.id, sen: 1250)
        d.merchant = "  Kopi  "
        d.note = "   "
        let tx = try repo.addTransaction(d)
        let read = try #require(try repo.transactions().first)
        #expect(read == tx)
        #expect(read.amountSen == 1250)
        #expect(read.merchant == "Kopi")
        #expect(read.note == nil)
        #expect(read.status == .confirmed)
        #expect(read.source == .manual)
    }

    @Test func rejectsInvalidAndDanglingDrafts() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "A", provider: .cash)
        #expect(throws: RepositoryError.invalid([.amountNotPositive])) { try repo.addTransaction(expense(a.id, sen: 0)) }
        #expect(throws: RepositoryError.missingReference) { try repo.addTransaction(expense(UUID())) }
        #expect(throws: RepositoryError.missingReference) { try repo.addTransaction(expense(a.id, category: UUID())) }
        var t = expense(a.id)
        t.type = .transfer
        t.destinationAccountID = UUID()
        #expect(throws: RepositoryError.missingReference) { try repo.addTransaction(t) }
        #expect(try repo.transactions().isEmpty)
    }

    @Test func updatesAndDeletes() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "A", provider: .cash)
        let b = try repo.createAccount(name: "B", provider: .cash)
        let tx = try repo.addTransaction(expense(a.id))
        var edit = expense(a.id, sen: 999)
        edit.type = .transfer
        edit.destinationAccountID = b.id
        try repo.updateTransaction(id: tx.id, edit)
        let read = try #require(try repo.transactions().first)
        #expect(read.type == .transfer && read.amountSen == 999 && read.destinationAccountID == b.id)
        #expect(read.createdAt == tx.createdAt)
        #expect(throws: RepositoryError.invalid([.sameAccount])) {
            var bad = edit; bad.destinationAccountID = a.id
            try repo.updateTransaction(id: tx.id, bad)
        }
        #expect(try repo.transactions().first?.destinationAccountID == b.id)  // failed edit changed nothing
        try repo.deleteTransaction(id: tx.id)
        #expect(try repo.transactions().isEmpty)
        #expect(throws: RepositoryError.notFound) { try repo.deleteTransaction(id: tx.id) }
    }

    // MARK: delete rules

    @Test func accountInUseNeedsReassignment() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "A", provider: .cash)
        let b = try repo.createAccount(name: "B", provider: .cash)
        try repo.addTransaction(expense(a.id))
        try repo.addTransaction(expense(a.id))
        #expect(throws: RepositoryError.inUse(2)) { try repo.deleteAccount(id: a.id) }
        #expect(throws: RepositoryError.invalidReassignment) { try repo.deleteAccount(id: a.id, reassignTo: a.id) }
        #expect(throws: RepositoryError.invalidReassignment) { try repo.deleteAccount(id: a.id, reassignTo: UUID()) }
        try repo.deleteAccount(id: a.id, reassignTo: b.id)
        #expect(try repo.accounts().map(\.id) == [b.id])
        #expect(try repo.transactions().allSatisfy { $0.accountID == b.id })
    }

    @Test func accountUsedAsTransferDestinationIsReassigned() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "A", provider: .cash)
        let b = try repo.createAccount(name: "B", provider: .cash)
        let c = try repo.createAccount(name: "C", provider: .cash)
        var t = expense(a.id); t.type = .transfer; t.destinationAccountID = b.id
        try repo.addTransaction(t)
        #expect(throws: RepositoryError.inUse(1)) { try repo.deleteAccount(id: b.id) }
        try repo.deleteAccount(id: b.id, reassignTo: c.id)
        #expect(try repo.transactions().first?.destinationAccountID == c.id)
    }

    @Test func reassignThatMakesSelfTransferIsBlockedAndChangesNothing() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "A", provider: .cash)
        let b = try repo.createAccount(name: "B", provider: .cash)
        try repo.addTransaction(expense(a.id))
        var t = expense(a.id); t.type = .transfer; t.destinationAccountID = b.id
        try repo.addTransaction(t)
        #expect(throws: RepositoryError.wouldCreateSelfTransfer) { try repo.deleteAccount(id: a.id, reassignTo: b.id) }
        #expect(try repo.accounts().count == 2)
        #expect(try repo.transactions().filter { $0.accountID == a.id }.count == 2)
    }

    @Test func unusedAccountDeletes() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "A", provider: .cash)
        try repo.deleteAccount(id: a.id)
        #expect(try repo.accounts().isEmpty)
        #expect(throws: RepositoryError.notFound) { try repo.deleteAccount(id: a.id) }
    }

    @Test func categoryInUseNeedsReassignment() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "A", provider: .cash)
        let food = try repo.createCategory(name: "Food")
        let other = try repo.createCategory(name: "Other")
        try repo.addTransaction(expense(a.id, category: food.id))
        #expect(throws: RepositoryError.inUse(1)) { try repo.deleteCategory(id: food.id) }
        #expect(throws: RepositoryError.invalidReassignment) { try repo.deleteCategory(id: food.id, reassignment: .to(food.id)) }
        try repo.deleteCategory(id: food.id, reassignment: .to(other.id))
        #expect(try repo.transactions().first?.categoryID == other.id)
        try repo.deleteCategory(id: other.id, reassignment: .uncategorised)
        #expect(try repo.transactions().first?.categoryID == nil)
        #expect(try repo.categories().isEmpty)
    }

    @Test func linkedRefundBlocksDeletingOriginal() throws {
        let repo = try makeRepo()
        let a = try repo.createAccount(name: "A", provider: .cash)
        let original = try repo.addTransaction(expense(a.id))
        var refund = expense(a.id, sen: 500); refund.type = .refund; refund.linkedTransactionID = original.id
        let r = try repo.addTransaction(refund)
        #expect(throws: RepositoryError.hasLinkedRefunds) { try repo.deleteTransaction(id: original.id) }
        var notRefund = expense(a.id); notRefund.linkedTransactionID = original.id
        #expect(throws: RepositoryError.invalidLink) { try repo.addTransaction(notRefund) }
        var dangling = refund; dangling.linkedTransactionID = UUID()
        #expect(throws: RepositoryError.missingReference) { try repo.addTransaction(dangling) }
        try repo.deleteTransaction(id: r.id)
        try repo.deleteTransaction(id: original.id)
        #expect(try repo.transactions().isEmpty)
    }

    // MARK: acceptance

    @Test func transferThenPaymentShowsOnlyPaymentAsSpending() throws {
        let repo = try makeRepo()
        let maybank = try repo.createAccount(name: "Maybank", provider: .maybank)
        let tng = try repo.createAccount(name: "TNG", provider: .tng)
        var t = expense(maybank.id, sen: 5000); t.type = .transfer; t.destinationAccountID = tng.id
        try repo.addTransaction(t)
        try repo.addTransaction(expense(tng.id, sen: 1200))
        let totals = Ledger.totals(for: try repo.transactions(), inMonthOf: now)
        #expect(totals == MonthTotals(spendingSen: 1200, incomeSen: 0))
    }

    // MARK: persistence

    @Test func dataSurvivesClosingAndReopeningTheStore() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("trekk-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("store.sqlite")
        let suite = "trekk.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let saved: Transaction = try {
            let container = try Store.container(url: url)
            let repo = Repository(context: container.mainContext, now: { [now] in now }, defaults: defaults)
            let a = try repo.createAccount(name: "Maybank", provider: .maybank)
            let c = try repo.createCategory(name: "Food")
            var d = expense(a.id, sen: 123_456, category: c.id)
            d.merchant = "Synthetic Cafe"
            return try repo.addTransaction(d)
        }()

        let reopened = try Store.container(url: url)
        let repo = Repository(context: reopened.mainContext, now: { [now] in now }, defaults: defaults)
        #expect(try repo.transactions() == [saved])
        #expect(try repo.accounts().map(\.name) == ["Maybank"])
        #expect(try repo.categories().map(\.name) == ["Food"])
    }

    @Test func openingBalanceChangeSetsTheBalanceExactlyAndKeepsHistory() throws {
        // The clock moves between the steps, as it does on a phone: whatever is recorded at the very moment of the
        // change counts from the new balance.
        var clock = now
        let container = try Store.container(inMemory: true)
        retained.append(container)
        let repo = Repository(context: container.mainContext, now: { clock }, defaults: UserDefaults(suiteName: "trekk.tests.\(UUID().uuidString)")!)
        let account = try repo.createAccount(name: "Test", provider: .cash, startingBalanceSen: 1_000)
        try repo.addTransaction(expense(account.id, sen: 250))
        #expect(try repo.balanceSen(for: account.id) == 750)
        clock += 1

        // The balance is exactly what was entered; the earlier expense stays in history but is not applied again.
        try repo.setOpeningBalance(accountID: account.id, to: -500)
        #expect(try repo.balanceSen(for: account.id) == -500)
        #expect(try repo.accounts().first?.startingBalanceSen == -500)
        #expect(try repo.transactions().count == 1)

        // Transactions recorded afterwards apply from the new balance.
        clock += 1
        try repo.addTransaction(expense(account.id, sen: 100))
        #expect(try repo.balanceSen(for: account.id) == -600)
        #expect(try repo.transactions().count == 2)
    }

    @Test func recordedAdjustmentSetsTargetAndKeepsHistory() throws {
        let repo = try makeRepo()
        let account = try repo.createAccount(name: "Test", provider: .cash, startingBalanceSen: 1_000)
        let decrease = try repo.adjustBalance(accountID: account.id, to: -200, reason: "  Bank statement correction  ")
        #expect(decrease.type == .balanceDecrease)
        #expect(decrease.amountSen == 1_200)
        #expect(decrease.note == "Bank statement correction")
        #expect(decrease.occurredAt == now)
        #expect(try repo.balanceSen(for: account.id) == -200)

        let increase = try repo.adjustBalance(accountID: account.id, to: 300, reason: "Cash count")
        #expect(increase.type == .balanceIncrease)
        #expect(increase.amountSen == 500)
        #expect(try repo.balanceSen(for: account.id) == 300)
        #expect(try repo.transactions().map(\.id) == [decrease.id, increase.id])
        #expect(Ledger.totals(for: try repo.transactions(), inMonthOf: now) ==
                MonthTotals(spendingSen: 0, incomeSen: 0))

        #expect(throws: RepositoryError.noBalanceChange) {
            try repo.adjustBalance(accountID: account.id, to: 300, reason: "No change")
        }
        // No reason is needed.
        let noReason = try repo.adjustBalance(accountID: account.id, to: 400, reason: "   ")
        #expect(noReason.note == nil)
        #expect(try repo.balanceSen(for: account.id) == 400)
        #expect(throws: RepositoryError.adjustmentOnlyViaAccount) {
            var draft = expense(account.id)
            draft.type = .balanceIncrease
            try repo.addTransaction(draft)
        }
    }

    // MARK: Review items

    @Test func addReviewItemCreatesNeedsReviewTransaction() throws {
        let repo = try makeRepo()
        let acct = try repo.createAccount(name: "TNG Test", provider: .tng)
        let tx = try repo.addReviewItem(accountID: acct.id, source: .notification, reason: "Unrecognised TNG notification")
        #expect(tx.status == .needsReview)
        #expect(tx.source == .notification)
        #expect(tx.accountID == acct.id)
        #expect(tx.type == nil)
        #expect(tx.amountSen == nil)
        #expect(tx.reviewReason == "Unrecognised TNG notification")
        #expect(try repo.transactions().count == 1)
    }

    @Test func addReviewItemRejectsMissingAccount() throws {
        let repo = try makeRepo()
        #expect(throws: RepositoryError.missingReference) {
            try repo.addReviewItem(accountID: UUID(), source: .notification, reason: "bogus")
        }
    }

    @Test func reviewItemStoresRawText() throws {
        let repo = try makeRepo()
        let acct = try repo.createAccount(name: "Ryt Test", provider: .ryt)
        let raw = "Synthetic test notification body RM99.00"
        let tx = try repo.addReviewItem(accountID: acct.id, source: .notification, reason: "Unrecognised", rawText: raw)
        #expect(tx.rawNotificationText == raw)
        #expect(tx.status == .needsReview)
    }

    @Test func discardReviewItemSetsStatusDiscarded() throws {
        let repo = try makeRepo()
        let acct = try repo.createAccount(name: "Ryt Test", provider: .ryt)
        let tx = try repo.addReviewItem(accountID: acct.id, source: .notification, reason: "Noise")
        try repo.discardReviewItem(id: tx.id)
        let all = try repo.transactions()
        #expect(all.first { $0.id == tx.id }?.status == .discarded)
    }

    @Test func reviewItemsReturnsOnlyNeedsReview() throws {
        let repo = try makeRepo()
        let acct = try repo.createAccount(name: "Ryt Test", provider: .ryt)
        _ = try repo.addReviewItem(accountID: acct.id, source: .notification, reason: "A")
        let tx2 = try repo.addReviewItem(accountID: acct.id, source: .notification, reason: "B")
        try repo.discardReviewItem(id: tx2.id)
        #expect(try repo.reviewItems().count == 1)
    }

    @Test func deletingKeepsNotificationText() throws {
        let repo = try makeRepo()
        let acct = try repo.createAccount(name: "Ryt Test", provider: .ryt)
        let raw = "Synthetic test notification body RM99.00"
        let tx = try repo.addReviewItem(accountID: acct.id, source: .notification, reason: "Unrecognised", rawText: raw)
        try repo.deleteTransaction(id: tx.id)
        let kept = try repo.transactions().first { $0.id == tx.id }
        #expect(kept?.rawNotificationText == raw)
        #expect(kept?.status == .discarded)
        #expect(try repo.reviewItems().isEmpty)
    }
}

@MainActor private var retained: [ModelContainer] = []
