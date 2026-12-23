import Foundation
import SwiftData

enum RepositoryError: Error, Equatable {
    case notFound
    case invalidName(NameError)
    case invalid([TransactionValidationError])
    /// The record is still used by this many transactions; reassign them first.
    case inUse(Int)
    case missingReference
    case invalidReassignment
    case categoryBudgetNeedsDestination
    case categoryBudgetConflict
    case wouldCreateSelfTransfer
    case hasLinkedRefunds
    case invalidLink
    case balanceOutOfRange
    case noBalanceChange
    case adjustmentOnlyViaAccount
    /// The transaction belongs to a PayLater purchase; change it from Bills & Debt.
    case linkedToPayLater
    /// The same payment was just recorded.
    case duplicatePayment
    case invalidPayLater(PayLaterProblem)
}

enum CategoryReassignment: Equatable {
    case to(UUID)
    case uncategorised
}

/// The only place that writes. Reads return Domain values.
@MainActor
final class Repository {
    static let defaultCategoryNames = ["Food", "Groceries", "Transport", "Bills", "Subscriptions", "Shopping", "Entertainment", "Health", "Other"]
    static let seededKey = "trekk.didSeedDefaultCategories"
    static let subscriptionsKey = "trekk.didAddSubscriptionsCategory"

    let context: ModelContext
    let now: () -> Date
    let defaults: UserDefaults

    init(context: ModelContext, now: @escaping () -> Date = { Date() }, defaults: UserDefaults = .standard) {
        self.context = context
        self.now = now
        self.defaults = defaults
    }

    // MARK: Reads
    // ponytail: fetch-all then filter in memory. Fine for personal data volumes; add predicates if lists get slow.

    func accounts() throws -> [Account] {
        try context.fetch(FetchDescriptor<AccountModel>(sortBy: [SortDescriptor(\.name)])).map(\.value)
    }

    func categories() throws -> [Category] {
        try context.fetch(FetchDescriptor<CategoryModel>(sortBy: [SortDescriptor(\.name)])).map(\.value)
    }

    func suggestedCategoryID(for merchant: String?, type: TransactionType?) throws -> UUID? {
        guard let type, type != .transfer, !type.isBalanceAdjustment,
              let merchantKey = CategoryRules.merchantKey(merchant) else { return nil }

        let categories = try categories()
        let categoriesByID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        let confirmed = TransactionStatus.confirmed.rawValue
        let history = try context.fetch(FetchDescriptor<TransactionModel>(
            predicate: #Predicate { $0.statusRaw == confirmed && $0.categoryID != nil && $0.merchant != nil },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)]
        ))
        let keyword = CategoryRules.categoryName(forMerchant: merchant)
        for transaction in history {
            guard transaction.categoryIsAutomatic != true,
                  CategoryRules.merchantKey(transaction.merchant) == merchantKey,
                  let id = transaction.categoryID, let category = categoriesByID[id] else { continue }
            // Older Wallet and bank logs only auto-assigned Subscriptions.
            let source = TransactionSource(rawValue: transaction.sourceRaw)
            if transaction.categoryIsAutomatic == nil && (source == .notification || source == .wallet)
                && keyword == CategoryRules.subscriptions
                && CategoryRules.categoryKey(category.name) == CategoryRules.categoryKey(CategoryRules.subscriptions) {
                continue
            }
            return id
        }

        for name in [keyword, CategoryRules.other].compactMap({ $0 }) {
            let key = CategoryRules.categoryKey(name)
            if let category = categories.filter({ CategoryRules.categoryKey($0.name) == key })
                .min(by: { CategoryRules.prefers($0, over: $1) }) {
                return category.id
            }
        }
        return nil
    }

    /// Bank-alert and Apple Pay expenses that still have no real category (none, or the automatic Other) and
    /// that nobody has edited since they were logged, newest first. A row the user changed is never touched.
    func loggedExpensesNeedingCategory() throws -> [Transaction] {
        let otherKey = CategoryRules.categoryKey(CategoryRules.other)
        let names = Dictionary(uniqueKeysWithValues: try categories().map { ($0.id, $0.name) })
        return try transactions().filter { t in
            guard t.status == .confirmed, t.type == .expense, t.source == .notification || t.source == .wallet,
                  t.merchant != nil, t.payLaterPurchaseID == nil, t.subscriptionPayment == nil,
                  t.updatedAt == t.createdAt else { return false }
            guard let id = t.categoryID else { return true }
            return t.categoryIsAutomatic == true && names[id].map(CategoryRules.categoryKey) == otherKey
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    /// Gives a row from `loggedExpensesNeedingCategory` an automatic ("Auto") category, unless it was edited since.
    func setAutomaticCategory(_ categoryID: UUID, for id: UUID) throws {
        guard let model = try transactionModel(id), model.updatedAt == model.createdAt,
              model.statusRaw == TransactionStatus.confirmed.rawValue,
              try categoryModel(categoryID) != nil else { return }
        model.categoryID = categoryID
        model.categoryIsAutomatic = true
        model.updatedAt = now()
        try commit()
    }

    func transactions() throws -> [Transaction] {
        try allTransactionModels().map(\.value)
    }

    func budgets() throws -> [Budget] { try budgetModels().map(\.value) }

    func goals() throws -> [SavingsGoal] { try goalModels().map(\.value).sorted { $0.name < $1.name } }

    func recurringTransactions() throws -> [RecurringTransaction] {
        try recurringModels().map(\.value).sorted { $0.nextDueDate < $1.nextDueDate }
    }

    // MARK: Seeding

    /// Inserts default categories once per install, even if the user later deletes them.
    func seedDefaultCategoriesIfNeeded() throws {
        if !defaults.bool(forKey: Self.seededKey) {
            if try categoryModels().isEmpty {
                let t = now()
                for name in Self.defaultCategoryNames {
                    context.insert(CategoryModel(Category(id: UUID(), name: name, createdAt: t, updatedAt: t)))
                }
                try commit()
            }
            defaults.set(true, forKey: Self.seededKey)
        }
        // One-time add of "Subscriptions" for installs seeded before it was a default.
        if !defaults.bool(forKey: Self.subscriptionsKey) {
            let name = "Subscriptions"
            if try !categoryModels().contains(where: { CategoryRules.categoryKey($0.name) == CategoryRules.categoryKey(name) }) {
                let t = now()
                context.insert(CategoryModel(Category(id: UUID(), name: name, createdAt: t, updatedAt: t)))
                try commit()
            }
            defaults.set(true, forKey: Self.subscriptionsKey)
        }
    }

    /// A new login on a wiped phone with nothing in the cloud starts like a fresh install.
    func restoreStarterCategories() throws {
        guard try categoryModels().isEmpty else { return }
        defaults.removeObject(forKey: Self.seededKey)
        try seedDefaultCategoriesIfNeeded()
    }

    // MARK: Accounts

    @discardableResult
    func createAccount(name: String, provider: Provider, startingBalanceSen: Int = 0) throws -> Account {
        let clean = try validName(name, existing: accountModels().map(\.name))
        let t = now()
        let account = Account(id: UUID(), name: clean, provider: provider,
                              startingBalanceSen: startingBalanceSen, createdAt: t, updatedAt: t)
        context.insert(AccountModel(account))
        try commit()
        return account
    }

    func updateAccount(id: UUID, name: String, provider: Provider) throws {
        guard let model = try accountModel(id) else { throw RepositoryError.notFound }
        let others = try accountModels().filter { $0.id != id }.map(\.name)
        model.name = try validName(name, existing: others)
        model.providerRaw = provider.rawValue
        model.updatedAt = now()
        try commit()
    }

    /// Changes the baseline without adding a transaction to history.
    func setOpeningBalance(accountID: UUID, to balanceSen: Int) throws {
        guard balanceSen.magnitude <= UInt(Money.maxSen) else { throw RepositoryError.balanceOutOfRange }
        guard let model = try accountModel(accountID) else { throw RepositoryError.notFound }
        model.startingBalanceSen = balanceSen
        model.balanceBaselineAt = now()  // the balance is exactly this from now on; older history is kept
        model.updatedAt = now()
        try commit()
    }

    func balanceSen(for accountID: UUID) throws -> Int {
        guard let model = try accountModel(accountID) else { throw RepositoryError.notFound }
        return Ledger.balanceSen(for: model.value, transactions: try transactions())
    }

    /// Sets a target current balance and records the signed difference as an auditable transaction.
    @discardableResult
    func adjustBalance(accountID: UUID, to targetSen: Int, reason: String = "") throws -> Transaction {
        guard targetSen.magnitude <= UInt(Money.maxSen) else { throw RepositoryError.balanceOutOfRange }
        guard try accountModel(accountID) != nil else { throw RepositoryError.notFound }
        let note = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let (difference, overflow) = targetSen.subtractingReportingOverflow(try balanceSen(for: accountID))
        guard !overflow, difference.magnitude <= UInt(Money.maxSen) else { throw RepositoryError.balanceOutOfRange }
        guard difference != 0 else { throw RepositoryError.noBalanceChange }

        let stamp = now()
        // The balance becomes exactly `targetSen`; the record below is history only and is not applied again.
        if let model = try accountModel(accountID) {
            model.startingBalanceSen = targetSen
            model.balanceBaselineAt = stamp
            model.updatedAt = stamp
        }
        let transaction = Transaction(
            id: UUID(), type: difference > 0 ? .balanceIncrease : .balanceDecrease,
            amountSen: Int(difference.magnitude), occurredAt: stamp, accountID: accountID,
            merchant: nil, note: note.isEmpty ? nil : note, source: .manual, status: .confirmed,
            createdAt: stamp, updatedAt: stamp)
        context.insert(TransactionModel(transaction))
        try commit()
        return transaction
    }

    /// If transactions use the account, `reassignTo` must name another account; otherwise throws `.inUse`.
    func deleteAccount(id: UUID, reassignTo: UUID? = nil) throws {
        guard let model = try accountModel(id) else { throw RepositoryError.notFound }
        // Purchases keep their PayLater account and down-payment account; delete those purchases first.
        if try payLaterPurchaseModels().contains(where: { $0.accountID == id || $0.downPaymentAccountID == id }) {
            throw RepositoryError.linkedToPayLater
        }
        let users = try allTransactionModels().filter { $0.accountID == id || $0.destinationAccountID == id }
        let recurringUsers = try recurringModels().filter { $0.accountID == id }
        let subscriptionUsers = try subscriptionModels().filter { $0.accountID == id }
        if !users.isEmpty || !recurringUsers.isEmpty || !subscriptionUsers.isEmpty {
            guard let target = reassignTo else { throw RepositoryError.inUse(users.count + recurringUsers.count + subscriptionUsers.count) }
            guard target != id, try accountModel(target) != nil else { throw RepositoryError.invalidReassignment }
            // Check everything before changing anything.
            for t in users where t.typeRaw == TransactionType.transfer.rawValue {
                let from = t.accountID == id ? target : t.accountID
                let to = t.destinationAccountID == id ? target : t.destinationAccountID
                if from == to { throw RepositoryError.wouldCreateSelfTransfer }
            }
            let stamp = now()
            for t in users {
                if t.accountID == id { t.accountID = target }
                if t.destinationAccountID == id { t.destinationAccountID = target }
                t.updatedAt = stamp
            }
            for item in recurringUsers { item.accountID = target; item.updatedAt = stamp }
            for item in subscriptionUsers { item.accountID = target }
        }
        if let profile = try payLaterAccountModel(id) { context.delete(profile) }
        context.delete(model)
        try commit()
    }

    // MARK: Categories

    @discardableResult
    func createCategory(name: String, symbolName: String = "tag", colorHex: Int = 0xE8742E) throws -> Category {
        let clean = try validCategoryName(name, existing: categoryModels())
        let t = now()
        let category = Category(id: UUID(), name: clean, symbolName: symbolName, colorHex: colorHex, createdAt: t, updatedAt: t)
        context.insert(CategoryModel(category))
        try commit()
        return category
    }

    func updateCategory(id: UUID, name: String, symbolName: String? = nil, colorHex: Int? = nil) throws {
        guard let model = try categoryModel(id) else { throw RepositoryError.notFound }
        let others = try categoryModels().filter { $0.id != id }
        model.name = try validCategoryName(name, existing: others)
        if let symbolName { model.symbolName = symbolName }
        if let colorHex { model.colorHex = colorHex }
        model.updatedAt = now()
        try commit()
    }

    private func validCategoryName(_ name: String, existing: [CategoryModel]) throws -> String {
        let clean = try validName(name, existing: [])
        let key = CategoryRules.categoryKey(clean)
        guard !existing.contains(where: { CategoryRules.categoryKey($0.name) == key }) else {
            throw RepositoryError.invalidName(.duplicate)
        }
        return clean
    }

    /// Reassigns all category references before deleting duplicate records in one save.
    /// `resolvingBudgets`: sync can't stop to ask, so the budget changed last wins.
    func mergeDuplicateCategories(resolvingBudgets: Bool = false) throws {
        let groups = try Dictionary(grouping: categoryModels()) { CategoryRules.categoryKey($0.name) }
            .values.filter { $0.count > 1 }
        guard !groups.isEmpty else { return }

        let budgets = try budgetModels()
        let categoryBudgets = Dictionary(grouping: budgets.compactMap(\.categoryID), by: { $0 })
        var duplicates: [CategoryModel] = []
        var replacements: [UUID: UUID] = [:]
        for group in groups {
            // Each category can have one budget. Two existing limits need a user decision.
            let budgetCount = group.reduce(0) { $0 + categoryBudgets[$1.id, default: []].count }
            guard budgetCount < 2 || resolvingBudgets, let survivor = group.min(by: { CategoryRules.prefers($0.value, over: $1.value) }) else {
                continue
            }
            for duplicate in group where duplicate.id != survivor.id {
                replacements[duplicate.id] = survivor.id
                duplicates.append(duplicate)
            }
        }
        guard !duplicates.isEmpty else { return }

        let transactions = try allTransactionModels()
        let recurring = try recurringModels()
        let subscriptions = try subscriptionModels()
        let stamp = now()
        for transaction in transactions {
            if let id = transaction.categoryID, let replacement = replacements[id] {
                transaction.categoryID = replacement
                transaction.updatedAt = stamp
            }
        }
        for item in recurring {
            if let id = item.categoryID, let replacement = replacements[id] {
                item.categoryID = replacement
                item.updatedAt = stamp
            }
        }
        for subscription in subscriptions {
            if let id = subscription.categoryID, let replacement = replacements[id] {
                subscription.categoryID = replacement
            }
        }
        for budget in budgets {
            if let id = budget.categoryID, let replacement = replacements[id] {
                budget.categoryID = replacement
                // Keeps its own date when two budgets meet, so the newer limit can be told apart.
                if !resolvingBudgets { budget.updatedAt = stamp }
            }
        }
        for plan in try payLaterPurchaseModels() {
            if let id = plan.categoryID, let replacement = replacements[id] {
                plan.categoryID = replacement
                plan.updatedAt = stamp
            }
        }
        for duplicate in duplicates { context.delete(duplicate) }
        try commit()
    }

    /// Moves linked records and the source budget in one save before deleting the category.
    func deleteCategory(id: UUID, reassignment: CategoryReassignment? = nil) throws {
        guard let model = try categoryModel(id) else { throw RepositoryError.notFound }
        let users = try allTransactionModels().filter { $0.categoryID == id }
        let recurringUsers = try recurringModels().filter { $0.categoryID == id }
        let subscriptionUsers = try subscriptionModels().filter { $0.categoryID == id }
        let planUsers = try payLaterPurchaseModels().filter { $0.categoryID == id }
        let budgets = try budgetModels()
        let sourceBudgets = budgets.filter { $0.categoryID == id }
        if !users.isEmpty || !recurringUsers.isEmpty || !subscriptionUsers.isEmpty || !planUsers.isEmpty || !sourceBudgets.isEmpty {
            guard let reassignment else { throw RepositoryError.inUse(users.count) }
            let newID: UUID?
            switch reassignment {
            case .to(let target):
                guard target != id, try categoryModel(target) != nil else { throw RepositoryError.invalidReassignment }
                if !sourceBudgets.isEmpty && budgets.contains(where: { $0.categoryID == target }) {
                    throw RepositoryError.categoryBudgetConflict
                }
                newID = target
            case .uncategorised:
                guard sourceBudgets.isEmpty else { throw RepositoryError.categoryBudgetNeedsDestination }
                newID = nil
            }
            let stamp = now()
            for t in users {
                t.categoryID = newID
                if newID == nil { t.categoryIsAutomatic = nil }
                t.updatedAt = stamp
            }
            for item in recurringUsers { item.categoryID = newID; item.updatedAt = stamp }
            for item in subscriptionUsers { item.categoryID = newID }
            for plan in planUsers { plan.categoryID = newID; plan.updatedAt = stamp }
            for budget in sourceBudgets { budget.categoryID = newID; budget.updatedAt = stamp }
        }
        context.delete(model)
        try commit()
    }

    // MARK: Budgets

    @discardableResult
    func setBudget(categoryID: UUID?, limitSen: Int) throws -> Budget {
        guard limitSen > 0, limitSen <= Money.maxSen else { throw RepositoryError.balanceOutOfRange }
        if let categoryID, try categoryModel(categoryID) == nil { throw RepositoryError.missingReference }
        let stamp = now()
        if let model = try budgetModels().first(where: { $0.categoryID == categoryID }) {
            model.limitSen = limitSen; model.updatedAt = stamp
            try commit(); return model.value
        }
        let budget = Budget(id: UUID(), categoryID: categoryID, limitSen: limitSen, createdAt: stamp, updatedAt: stamp)
        context.insert(BudgetModel(budget)); try commit(); return budget
    }

    func deleteBudget(id: UUID) throws {
        guard let model = try budgetModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        context.delete(model); try commit()
    }

    // MARK: Savings goals

    @discardableResult
    func saveGoal(id: UUID? = nil, name: String, targetSen: Int, savedSen: Int) throws -> SavingsGoal {
        guard targetSen > 0, targetSen <= Money.maxSen, savedSen >= 0, savedSen <= Money.maxSen else {
            throw RepositoryError.balanceOutOfRange
        }
        let existing = try goalModels()
        let cleanName = try validName(name, existing: existing.filter { $0.id != id }.map(\.name))
        let stamp = now()
        if let id {
            guard let model = existing.first(where: { $0.id == id }) else { throw RepositoryError.notFound }
            model.name = cleanName; model.targetSen = targetSen; model.savedSen = savedSen; model.updatedAt = stamp
            try commit(); return model.value
        }
        let goal = SavingsGoal(id: UUID(), name: cleanName, targetSen: targetSen, savedSen: savedSen,
                               createdAt: stamp, updatedAt: stamp)
        context.insert(SavingsGoalModel(goal)); try commit(); return goal
    }

    /// Adds `amountSen` to a goal's saved total, so the user does not retype the running total.
    @discardableResult
    func addToGoal(id: UUID, amountSen: Int) throws -> SavingsGoal {
        guard let model = try goalModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        guard amountSen > 0, amountSen <= Money.maxSen, model.savedSen + amountSen <= Money.maxSen else {
            throw RepositoryError.balanceOutOfRange
        }
        model.savedSen += amountSen; model.updatedAt = now()
        try commit(); return model.value
    }

    func deleteGoal(id: UUID) throws {
        guard let model = try goalModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        context.delete(model); try commit()
    }

    // MARK: Recurring transactions

    @discardableResult
    func createRecurringTransaction(type: TransactionType, amountSen: Int, accountID: UUID,
                                    categoryID: UUID?, merchant: String?, note: String?, firstDueDate: Date) throws -> RecurringTransaction {
        guard type == .expense || type == .income else { throw RepositoryError.invalidLink }
        guard amountSen > 0, amountSen <= Money.maxSen else { throw RepositoryError.balanceOutOfRange }
        guard try accountModel(accountID) != nil else { throw RepositoryError.missingReference }
        if let categoryID, try categoryModel(categoryID) == nil { throw RepositoryError.missingReference }
        let stamp = now()
        let item = RecurringTransaction(
            id: UUID(), type: type, amountSen: amountSen, accountID: accountID, categoryID: categoryID,
            merchant: clean(merchant), note: clean(note), dayOfMonth: Ledger.calendar.component(.day, from: firstDueDate),
            nextDueDate: Ledger.calendar.startOfDay(for: firstDueDate), isActive: true,
            createdAt: stamp, updatedAt: stamp)
        context.insert(RecurringTransactionModel(item)); try commit(); return item
    }

    func deleteRecurringTransaction(id: UUID) throws {
        guard let model = try recurringModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        context.delete(model); try commit()
    }

    /// Records every due monthly occurrence once, then advances the template beyond `now`.
    func generateDueRecurringTransactions() throws {
        let current = now()
        for model in try recurringModels() where model.isActive && model.nextDueDate <= current {
            while model.nextDueDate <= current {
                let draft = TransactionDraft(type: TransactionType(rawValue: model.typeRaw) ?? .expense,
                    amountSen: model.amountSen, occurredAt: model.nextDueDate, accountID: model.accountID,
                    categoryID: model.categoryID, merchant: model.merchant, note: model.note, source: .manual)
                try checkDraft(draft)
                let stamp = now()
                // The same id on every phone, so two phones that both record this month still make one payment.
                let id = UUID(stable: "recurring|\(model.id)|\(Int(model.nextDueDate.timeIntervalSince1970))")
                if try transactionModel(id) == nil {
                    context.insert(TransactionModel(Transaction(
                        id: id, type: draft.type, amountSen: draft.amountSen, occurredAt: draft.occurredAt,
                        accountID: draft.accountID, categoryID: draft.categoryID, merchant: clean(draft.merchant),
                        note: clean(draft.note), source: .manual, status: .confirmed,
                        createdAt: stamp, updatedAt: stamp)))
                }
                model.nextDueDate = nextMonthlyDate(after: model.nextDueDate, day: model.dayOfMonth)
                model.updatedAt = stamp
            }
        }
        try commit()
    }

    // MARK: Subscriptions

    func saveSubscription(_ input: Subscription, editing: Bool = false, originalBillingDate: Date? = nil) throws {
        var subscription = input
        subscription.name = try validName(subscription.name, existing: [])
        guard subscription.amountSen > 0 else { throw RepositoryError.invalid([.amountNotPositive]) }
        guard subscription.amountSen <= Money.maxSen else { throw RepositoryError.invalid([.amountTooLarge]) }
        if let accountID = subscription.accountID, try accountModel(accountID) == nil { throw RepositoryError.missingReference }
        if let categoryID = subscription.categoryID, try categoryModel(categoryID) == nil { throw RepositoryError.missingReference }
        subscription.nextBillingDate = Ledger.calendar.startOfDay(for: subscription.nextBillingDate)
        let existing = try subscriptionModels().first { $0.id == subscription.id }
        let model: SubscriptionModel
        if let existing {
            if input.nextBillingDate == originalBillingDate {
                subscription.nextBillingDate = existing.value.nextBillingDate
            }
            existing.update(from: subscription)
            model = existing
        } else {
            guard !editing else { throw RepositoryError.notFound }
            model = SubscriptionModel(subscription)
            context.insert(model)
        }
        do {
            if subscription.showsInBills, subscription.payment == .automatic, subscription.accountID != nil {
                try processAutomaticBills(model, paid: completedBillDates()[model.id, default: []], through: now())
            }
            try commit()
        } catch {
            context.rollback()
            throw error
        }
    }

    func deleteSubscription(id: UUID) throws {
        guard let model = try subscriptionModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        context.delete(model)
        try commit()
    }

    @discardableResult
    func tickSubscriptionBill(id: UUID, billingDate: Date) throws -> Transaction? {
        guard let model = try subscriptionModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        let subscription = model.value
        guard subscription.showsInBills, subscription.billingDates(through: billingDate).last == billingDate else { return nil }
        var completed = try completedBillDates()[id, default: []].union(subscription.reminderDates)
        guard completed.insert(billingDate).inserted else { return nil }
        let transaction = try completeBill(model, on: billingDate, automatically: false)
        advanceBillSchedule(model, past: completed)
        try commit()
        return transaction
    }

    func untickSubscriptionReminder(id: UUID, billingDate: Date) throws {
        guard let model = try subscriptionModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        guard let dates = model.reminderDates, dates.contains(billingDate) else { return }
        model.reminderDates = dates.filter { $0 != billingDate }
        model.reopenedDates = (model.reopenedDates ?? []) + [billingDate]
        try commit()
    }

    func generateDueSubscriptionPayments() throws {
        let models = try subscriptionModels().filter {
            $0.showsInBills && $0.paymentRaw == SubscriptionPayment.automatic.rawValue && $0.accountID != nil
        }
        guard !models.isEmpty else { return }
        let paid = try completedBillDates()
        let current = now()
        do {
            for model in models {
                try processAutomaticBills(model, paid: paid[model.id, default: []], through: current)
            }
            if context.hasChanges { try commit() }
        } catch {
            context.rollback()
            throw error
        }
    }

    private func processAutomaticBills(_ model: SubscriptionModel, paid: Set<Date>, through date: Date) throws {
        let subscription = model.value
        var completed = paid.union(subscription.reminderDates)
        // A user-reopened cycle stays unpaid until they check it again.
        let reopened = Set(subscription.reopenedDates)
        for billingDate in subscription.billingDates(through: date)
        where !completed.contains(billingDate) && !reopened.contains(billingDate) {
            try completeBill(model, on: billingDate, automatically: true)
            completed.insert(billingDate)
        }
        advanceBillSchedule(model, past: completed)
    }

    private func completedBillDates() throws -> [UUID: Set<Date>] {
        let confirmed = TransactionStatus.confirmed.rawValue
        let models = try context.fetch(FetchDescriptor<TransactionModel>(predicate: #Predicate {
            $0.subscriptionID != nil && $0.statusRaw == confirmed
        }))
        var dates: [UUID: Set<Date>] = [:]
        for model in models {
            if let payment = model.subscriptionPayment {
                dates[payment.subscriptionID, default: []].insert(payment.billingDate)
            }
        }
        return dates
    }

    @discardableResult
    private func completeBill(_ model: SubscriptionModel, on date: Date, automatically: Bool) throws -> Transaction? {
        let subscription = model.value
        if subscription.payment == .reminder {
            model.reminderDates = subscription.reminderDates + [date]
            model.reopenedDates = subscription.reopenedDates.filter { $0 != date }
            return nil
        }
        let draft = TransactionDraft(type: .expense, amountSen: subscription.amountSen,
                                     occurredAt: automatically ? date : now(), accountID: subscription.accountID,
                                     categoryID: subscription.categoryID, merchant: subscription.name,
                                     paymentMethod: subscription.paymentMethod)
        try checkDraft(draft)
        let link = SubscriptionPaymentLink(subscriptionID: model.id, billingDate: date,
                                           previousPaymentID: model.latestPaymentID, automatic: automatically)
        let transaction = insertConfirmedTransaction(
            draft, subscriptionPayment: link,
            id: try freeID("subscription|\(model.id)|\(Int(date.timeIntervalSince1970))"))
        model.latestPaymentID = transaction.id
        model.reopenedDates = subscription.reopenedDates.filter { $0 != date }
        return transaction
    }

    private func advanceBillSchedule(_ model: SubscriptionModel, past completed: Set<Date>) {
        let cycle = model.value.cycle
        var date = model.nextBillingDate
        while completed.contains(date),
              let next = cycle.nextDate(after: date, billingDay: model.billingDay), next > date {
            date = next
        }
        if date != model.nextBillingDate { model.nextBillingDate = date }
    }

    // MARK: Transactions

    @discardableResult
    func addTransaction(_ input: TransactionDraft, automaticallyCategorize: Bool = false) throws -> Transaction {
        var draft = input
        if draft.type?.isBalanceAdjustment == true { throw RepositoryError.adjustmentOnlyViaAccount }
        try checkDraft(draft)
        let needsSuggestion = automaticallyCategorize && draft.categoryID == nil
        if needsSuggestion {
            draft.categoryID = try suggestedCategoryID(for: draft.merchant, type: draft.type)
        }
        // Logged by an automation, not typed: keep the shop's main name. The category above used the full one.
        if automaticallyCategorize { draft.merchant = draft.merchant.map(CategoryRules.shortName) }
        let tx = insertConfirmedTransaction(draft, autoCategory: needsSuggestion)
        try commit()
        return tx
    }

    func insertConfirmedTransaction(
        _ draft: TransactionDraft, autoCategory: Bool = false, subscriptionPayment: SubscriptionPaymentLink? = nil,
        id: UUID = UUID()
    ) -> Transaction {
        let t = now()
        let tx = Transaction(
            id: id, type: draft.type, amountSen: draft.amountSen, occurredAt: draft.occurredAt,
            accountID: draft.accountID, destinationAccountID: draft.destinationAccountID,
            categoryID: draft.categoryID, merchant: clean(draft.merchant), note: clean(draft.note),
            source: draft.source, status: .confirmed, paymentMethod: draft.paymentMethod,
            linkedTransactionID: draft.linkedTransactionID, createdAt: t, updatedAt: t,
            categoryIsAutomatic: draft.categoryID.map { _ in autoCategory }, subscriptionPayment: subscriptionPayment,
            loggedBy: draft.source == .notification || draft.source == .wallet ? deviceID : nil)
        context.insert(TransactionModel(tx))
        return tx
    }

    /// True when an Apple Pay purchase and its bank notification would be logged twice.
    func isDuplicateCardPayment(_ draft: TransactionDraft) throws -> Bool {
        guard let logged = CardPaymentDuplicate.find(draft, in: try transactions()) else { return false }
        // The bank says this Apple Pay tap went through, so a declined one can't take it away. `updatedAt` stays:
        // nothing the user sees changed, and the row still counts as unedited for its automatic category.
        if logged.source == .wallet, logged.paymentMethod != .card, let model = try transactionModel(logged.id) {
            model.paymentMethodRaw = PaymentMethod.card.rawValue
            try commit()
        }
        return true
    }

    /// Logs a parsed notification, merging a unique opposite leg into one internal transfer.
    @discardableResult
    func addNotificationTransaction(_ draft: TransactionDraft, rawText: String) throws -> Transaction {
        switch TransferMatcher.match(draft, against: try transactions()) {
        case .none:
            return try addTransaction(draft, automaticallyCategorize: true)
        case .ambiguous:
            guard let accountID = draft.accountID else { throw RepositoryError.missingReference }
            return try addReviewItem(
                accountID: accountID, source: .notification,
                reason: "Ambiguous internal transfer match", rawText: rawText)
        case .matched(let existing):
            guard let model = try transactionModel(existing.id) else { throw RepositoryError.notFound }
            let outgoing = draft.type == .expense
            let sourceID = outgoing ? draft.accountID : existing.accountID
            let destinationID = outgoing ? existing.accountID : draft.accountID
            let transfer = TransactionDraft(
                type: .transfer, amountSen: draft.amountSen,
                occurredAt: outgoing ? draft.occurredAt : existing.occurredAt,
                accountID: sourceID, destinationAccountID: destinationID,
                merchant: outgoing ? clean(draft.merchant) : existing.merchant,
                source: .notification, paymentMethod: .bankTransfer)
            try checkDraft(transfer, editing: existing.id)
            model.typeRaw = TransactionType.transfer.rawValue
            model.occurredAt = transfer.occurredAt
            model.accountID = sourceID
            model.destinationAccountID = destinationID
            model.categoryID = nil
            model.categoryIsAutomatic = nil
            model.merchant = transfer.merchant
            model.paymentMethodRaw = PaymentMethod.bankTransfer.rawValue
            model.updatedAt = now()
            try commit()
            return model.value
        }
    }

    /// Turns two alerts about one move between the user's own accounts into a transfer. Runs after every alert and
    /// sync, and when Trekk opens, because either half can arrive last. Returns what was paired.
    @discardableResult
    func pairOwnTransfers() throws -> [OwnTransfers.Pair] {
        let pairs = OwnTransfers.find(try transactions())
        guard !pairs.isEmpty else { return [] }
        for pair in pairs {
            guard let keep = try transactionModel(pair.keep), let remove = try transactionModel(pair.remove) else { continue }
            keep.typeRaw = TransactionType.transfer.rawValue
            keep.statusRaw = TransactionStatus.confirmed.rawValue
            keep.amountSen = pair.outgoing.amountSen
            keep.occurredAt = pair.outgoing.occurredAt
            keep.accountID = pair.outgoing.accountID
            keep.destinationAccountID = pair.incoming.accountID
            keep.categoryID = nil
            keep.categoryIsAutomatic = nil
            keep.merchant = pair.outgoing.merchant
            keep.paymentMethodRaw = PaymentMethod.bankTransfer.rawValue
            keep.reviewReason = nil
            keep.updatedAt = now()
            // Discarded, not deleted: its text is kept for the parsers.
            remove.statusRaw = TransactionStatus.discarded.rawValue
            remove.reviewReason = OwnTransfers.halfReason
            remove.updatedAt = now()
        }
        try commit()
        return pairs
    }

    /// Corrects fuel payments the bank reported as the amount on hold. Runs whenever `pairOwnTransfers` does, for the
    /// same reason. Returns what was corrected.
    @discardableResult
    func settleFuelHolds() throws -> [FuelHold.Match] {
        let matches = FuelHold.find(try transactions())
        guard !matches.isEmpty else { return [] }
        for match in matches {
            guard let payment = try transactionModel(match.payment), let alert = try transactionModel(match.alert) else { continue }
            if payment.amountSen != match.amountSen || payment.reviewReason != FuelHold.doneReason {
                payment.amountSen = match.amountSen
                payment.reviewReason = FuelHold.doneReason
                payment.updatedAt = now()
            }
            // Discarded, not deleted: its text is kept for the parsers.
            alert.statusRaw = TransactionStatus.discarded.rawValue
            alert.reviewReason = FuelHold.doneReason
            alert.updatedAt = now()
        }
        try commit()
        return matches
    }

    /// Takes back Apple Pay taps that were declined. See `DeclinedPayment`.
    @discardableResult
    func removeDeclinedPayments() throws -> [DeclinedPayment.Match] {
        let matches = DeclinedPayment.find(try transactions())
        guard !matches.isEmpty else { return [] }
        for match in matches {
            guard let payment = try transactionModel(match.payment), let alert = try transactionModel(match.alert) else { continue }
            payment.statusRaw = TransactionStatus.discarded.rawValue
            payment.reviewReason = DeclinedPayment.removedReason
            payment.updatedAt = now()
            alert.reviewReason = DeclinedPayment.usedReason
            alert.updatedAt = now()
        }
        try commit()
        return matches
    }

    /// Saving an edit confirms the transaction.
    func updateTransaction(id: UUID, _ draft: TransactionDraft) throws {
        guard let model = try transactionModel(id) else { throw RepositoryError.notFound }
        if model.typeRaw == TransactionType.balanceIncrease.rawValue ||
            model.typeRaw == TransactionType.balanceDecrease.rawValue ||
            draft.type?.isBalanceAdjustment == true {
            throw RepositoryError.adjustmentOnlyViaAccount
        }
        if try isPayLaterRecord(id) { throw RepositoryError.linkedToPayLater }
        try checkDraft(draft, editing: id)
        model.typeRaw = draft.type?.rawValue
        model.amountSen = draft.amountSen
        model.occurredAt = draft.occurredAt
        model.accountID = draft.accountID
        model.destinationAccountID = draft.destinationAccountID
        model.categoryID = draft.categoryID
        model.categoryIsAutomatic = draft.categoryID.map { _ in false }
        model.merchant = clean(draft.merchant)
        model.note = clean(draft.note)
        model.linkedTransactionID = draft.linkedTransactionID
        if model.paymentMethodRaw != draft.paymentMethod?.rawValue,
           let data = model.csvMetadata?.data(using: .utf8),
           var fields = try? JSONDecoder().decode([String: String].self, from: data) {
            fields["payment_type"] = ""
            fields["payment_type_local"] = ""
            model.csvMetadata = String(decoding: try JSONEncoder().encode(fields), as: UTF8.self)
        }
        model.paymentMethodRaw = draft.paymentMethod?.rawValue
        model.statusRaw = TransactionStatus.confirmed.rawValue
        model.reviewReason = nil
        model.updatedAt = now()
        try commit()
    }

    func deleteTransaction(id: UUID) throws {
        let transactions = try allTransactionModels()
        guard let model = transactions.first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        if transactions.contains(where: { $0.linkedTransactionID == id }) {
            throw RepositoryError.hasLinkedRefunds
        }
        if try isPayLaterRecord(id) { throw RepositoryError.linkedToPayLater }
        if let payment = model.subscriptionPayment,
           let subscription = try subscriptionModels().first(where: { $0.id == payment.subscriptionID }) {
            subscription.reopenedDates = (subscription.reopenedDates ?? []) + [payment.billingDate]
            if subscription.latestPaymentID == id {
                subscription.latestPaymentID = transactions.first {
                    $0.id == payment.previousPaymentID && $0.subscriptionID == subscription.id
                        && $0.statusRaw == TransactionStatus.confirmed.rawValue
                }?.id
            }
        }
        // Notification text is kept as parser and training data, so these rows are hidden, never erased.
        if model.rawNotificationText != nil {
            model.statusRaw = TransactionStatus.discarded.rawValue
            model.linkedTransactionID = nil
            model.updatedAt = now()
        } else {
            context.delete(model)
        }
        try commit()
    }

    // MARK: Review Items

    /// Create an incomplete transaction for the review inbox. Bypasses draft validation because
    /// review items are intentionally incomplete (no type, amount, etc.).
    @discardableResult
    func addReviewItem(accountID: UUID, source: TransactionSource, reason: String, rawText: String? = nil,
                       type: TransactionType? = nil, amountSen: Int? = nil, merchant: String? = nil,
                       status: TransactionStatus = .needsReview) throws -> Transaction {
        guard try accountModel(accountID) != nil else { throw RepositoryError.missingReference }
        let t = now()
        let tx = Transaction(
            id: UUID(), type: type, amountSen: amountSen, occurredAt: t,
            accountID: accountID, destinationAccountID: nil, categoryID: nil,
            merchant: merchant, note: nil, source: source, status: status, paymentMethod: nil,
            rawNotificationText: rawText,
            reviewReason: reason, createdAt: t, updatedAt: t, loggedBy: deviceID)
        context.insert(TransactionModel(tx))
        try commit()
        return tx
    }

    func discardReviewItem(id: UUID) throws {
        guard let model = try transactionModel(id) else { throw RepositoryError.notFound }
        model.statusRaw = TransactionStatus.discarded.rawValue
        model.updatedAt = now()
        try commit()
    }

    func reviewItems() throws -> [Transaction] {
        try allTransactionModels()
            .filter { $0.statusRaw == TransactionStatus.needsReview.rawValue }
            .map(\.value)
    }

    // MARK: Helpers

    func checkDraft(_ draft: TransactionDraft, editing id: UUID? = nil) throws {
        let problems = draft.validate(now: now())
        if !problems.isEmpty { throw RepositoryError.invalid(problems) }
        if let a = draft.accountID, try accountModel(a) == nil { throw RepositoryError.missingReference }
        if let d = draft.destinationAccountID, try accountModel(d) == nil { throw RepositoryError.missingReference }
        if let c = draft.categoryID, try categoryModel(c) == nil { throw RepositoryError.missingReference }
        if let link = draft.linkedTransactionID {
            guard link != id, try transactionModel(link) != nil else { throw RepositoryError.missingReference }
            guard draft.type == .refund else { throw RepositoryError.invalidLink }
        }
    }

    func validName(_ name: String, existing: [String]) throws -> String {
        switch NameRules.validate(name, existing: existing) {
        case .success(let n): return n
        case .failure(let e): throw RepositoryError.invalidName(e)
        }
    }

    func clean(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// An empty name removes it.
    func setUsername(_ name: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        // Counted like the server does, where one emoji can be several characters.
        guard name.unicodeScalars.count <= NameRules.maxLength else { throw RepositoryError.invalidName(.tooLong) }
        try changeProfile { $0.username = name.isEmpty ? nil : name }
    }

    /// A small JPEG, or nil to remove it.
    func setProfilePicture(_ picture: Data?) throws { try changeProfile { $0.picture = picture } }

    private func changeProfile(_ change: (ProfileModel) -> Void) throws {
        let stamp = now()
        let profile: ProfileModel
        if let stored = try context.fetch(FetchDescriptor<ProfileModel>()).first { profile = stored } else {
            profile = ProfileModel(id: ProfileModel.onlyID, createdAt: stamp)
            context.insert(profile)
        }
        change(profile)
        profile.updatedAt = stamp
        try commit()
    }

    func commit() throws {
        let queued: Bool
        do {
            queued = try queueChangesForSync()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        if queued { Self.onQueuedChange?() }
    }

    /// The id every phone uses for this bill, or a new one if it is taken (a payment that was undone and redone).
    func freeID(_ name: String) throws -> UUID {
        let id = UUID(stable: name)
        return try transactionModel(id) == nil ? id : UUID()
    }

    private func nextMonthlyDate(after date: Date, day: Int) -> Date {
        let nextMonth = Ledger.calendar.date(byAdding: .month, value: 1, to: date) ?? date
        let range = Ledger.calendar.range(of: .day, in: .month, for: nextMonth) ?? 1..<29
        var parts = Ledger.calendar.dateComponents([.year, .month], from: nextMonth)
        parts.day = min(day, range.count)
        return Ledger.calendar.date(from: parts) ?? nextMonth
    }

    func accountModels() throws -> [AccountModel] { try context.fetch(FetchDescriptor<AccountModel>()) }
    func categoryModels() throws -> [CategoryModel] { try context.fetch(FetchDescriptor<CategoryModel>()) }
    func budgetModels() throws -> [BudgetModel] { try context.fetch(FetchDescriptor<BudgetModel>()) }
    func goalModels() throws -> [SavingsGoalModel] { try context.fetch(FetchDescriptor<SavingsGoalModel>()) }
    func recurringModels() throws -> [RecurringTransactionModel] { try context.fetch(FetchDescriptor<RecurringTransactionModel>()) }
    func subscriptionModels() throws -> [SubscriptionModel] { try context.fetch(FetchDescriptor<SubscriptionModel>()) }
    func allTransactionModels() throws -> [TransactionModel] {
        try context.fetch(FetchDescriptor<TransactionModel>(sortBy: [SortDescriptor(\.createdAt)]))
    }
    func accountModel(_ id: UUID) throws -> AccountModel? { try accountModels().first { $0.id == id } }
    private func categoryModel(_ id: UUID) throws -> CategoryModel? { try categoryModels().first { $0.id == id } }
    func transactionModel(_ id: UUID) throws -> TransactionModel? { try allTransactionModels().first { $0.id == id } }
}

struct CSVImportPreview {
    var rows: [WalletCSVRow]
    var skipped: Int
    var newAccounts: [String]
    /// Accounts in the file that go into one with another name, as "Ryt Bank → RYT".
    var matchedAccounts: [String]
    var newCategories: [String]
    var expensesSen: Int { rows.filter { $0.type == .expense }.reduce(0) { $0 + $1.amountSen } }
    var incomeSen: Int { rows.filter { $0.type == .income }.reduce(0) { $0 + $1.amountSen } }
}

extension Repository {
    func previewCSV(_ rows: [WalletCSVRow]) throws -> CSVImportPreview {
        let accounts = try accounts()
        let categories = try categories()
        let names = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
        var keys = Set<String>()
        for t in try transactions() {
            if let key = t.csvImportKey { keys.insert(key) }
            if t.status == .confirmed, let id = t.accountID, let name = names[id],
               let date = t.occurredAt, let amount = t.amountSen, let type = t.type {
                keys.insert(WalletCSV.key(account: name, date: date, amount: amount, type: type,
                                          note: t.note, payee: t.merchant))
            }
        }
        var fresh: [WalletCSVRow] = []
        for row in rows {
            var here = row
            if let account = csvAccount(row.account, in: accounts) { here.fields["account"] = account.name }
            if !keys.contains(here.key), keys.insert(row.key).inserted { fresh.append(row) }
        }
        func missing(_ requested: [String], existing: [String], key: (String) -> String) -> [String] {
            var known = Set(existing.map(key))
            return requested.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter {
                !$0.isEmpty && known.insert(key($0)).inserted
            }.sorted()
        }
        let unknown = missing(fresh.flatMap { [$0.account, $0.destination] }, existing: accounts.map(\.name), key: csvNameKey)
        return CSVImportPreview(rows: fresh, skipped: rows.count - fresh.count,
                                newAccounts: unknown.filter { csvAccount($0, in: accounts) == nil },
                                matchedAccounts: unknown.compactMap { name in csvAccount(name, in: accounts).map { "\(name) → \($0.name)" } },
                                newCategories: missing(fresh.filter { $0.type != .transfer }.map(\.category), existing: categories.map(\.name), key: CategoryRules.categoryKey))
    }

    /// Rechecks duplicates at confirmation and saves the entire file as one operation.
    func importCSV(_ rows: [WalletCSVRow]) throws -> CSVImportPreview {
        let preview = try previewCSV(rows)
        let autosave = context.autosaveEnabled
        context.autosaveEnabled = false
        defer { context.autosaveEnabled = autosave }
        do {
            let t = now()
            for name in preview.newAccounts {
                _ = try validName(name, existing: accountModels().map(\.name))
                context.insert(AccountModel(Account(id: UUID(), name: name, provider: Provider.named(name) ?? .other,
                                                    startingBalanceSen: 0, createdAt: t, updatedAt: t)))
            }
            for name in preview.newCategories {
                _ = try validCategoryName(name, existing: categoryModels())
                context.insert(CategoryModel(Category(id: UUID(), name: name, createdAt: t, updatedAt: t)))
            }
            let accounts = try accounts()
            let categories = Dictionary(
                try categories().sorted { CategoryRules.prefers($0, over: $1) }
                    .map { (CategoryRules.categoryKey($0.name), $0.id) },
                uniquingKeysWith: { preferred, _ in preferred }
            )
            for row in preview.rows {
                let account = csvAccount(row.account, in: accounts)
                let destination = row.type == .transfer ? csvAccount(row.destination, in: accounts) : nil
                let draft = TransactionDraft(type: row.type, amountSen: row.amountSen, occurredAt: row.date,
                    accountID: account?.id, destinationAccountID: destination?.id,
                    categoryID: row.type == .transfer ? nil : categories[CategoryRules.categoryKey(row.category)],
                    merchant: row.fields["payee"], note: row.fields["note"], source: .csv, paymentMethod: row.paymentMethod)
                try checkDraft(draft)
                let metadata = String(decoding: try JSONEncoder().encode(row.fields), as: UTF8.self)
                // A payment from before the user set the balance is already part of it.
                let balanceSet = [account, destination].compactMap { $0?.balanceBaselineAt }.filter { $0 > row.date }.min()
                let recorded = balanceSet.map { min(t, $0.addingTimeInterval(-0.001)) } ?? t
                let transaction = Transaction(id: UUID(), type: draft.type, amountSen: draft.amountSen,
                    occurredAt: draft.occurredAt, accountID: draft.accountID,
                    destinationAccountID: draft.destinationAccountID, categoryID: draft.categoryID,
                    merchant: draft.merchant, note: draft.note, source: .csv, status: .confirmed,
                    paymentMethod: draft.paymentMethod, createdAt: recorded, updatedAt: t,
                    csvMetadata: metadata, csvImportKey: row.key)
                context.insert(TransactionModel(transaction))
            }
            try commit()
            return preview
        } catch {
            context.rollback()
            throw error
        }
    }

    func exportCSV() throws -> String {
        try WalletCSV.export(transactions(), accounts: accounts(), categories: categories())
    }

    /// The account with this name, or else the only one at the bank the name stands for.
    private func csvAccount(_ name: String, in accounts: [Account]) -> Account? {
        if let same = accounts.first(where: { csvNameKey($0.name) == csvNameKey(name) }) { return same }
        guard let provider = Provider.named(name) else { return nil }
        let there = accounts.filter { $0.provider == provider }
        return there.count == 1 ? there[0] : nil
    }

    private func csvNameKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
