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
    static let defaultCategoryNames = CategoryRules.starters.map(\.name)
    static let laterStartersKey = "trekk.didAddLaterStarters"
    static let groupedKey = "trekk.didGroupLife"
    static let seededKey = "trekk.didSeedDefaultCategories"
    static let subscriptionsKey = "trekk.didAddSubscriptionsCategory"

    let context: ModelContext
    let now: () -> Date
    /// Settings that belong to this data, so to one person.
    let defaults: UserDefaults
    /// Settings of the phone, the same for everyone on it.
    let device: UserDefaults

    init(context: ModelContext, now: @escaping () -> Date = { Date() }, defaults: UserDefaults = .standard, device: UserDefaults? = nil) {
        self.context = context
        self.now = now
        self.defaults = defaults
        self.device = device ?? defaults
    }

    // MARK: Reads
    // ponytail: fetch-all then filter in memory. Fine for personal data volumes; add predicates if lists get slow.

    func accounts() throws -> [Account] {
        try context.fetch(FetchDescriptor<AccountModel>(sortBy: [SortDescriptor(\.name)])).map(\.value)
    }

    func categories() throws -> [Category] {
        try context.fetch(FetchDescriptor<CategoryModel>(sortBy: [SortDescriptor(\.name)])).map(\.value)
    }

    /// What the user last chose for this item or this merchant, else what the words of either point to, subcategory included, else
    /// what they chose for a note like it. Other is no answer, so it never comes from the past. `named`: also by the name that
    /// the user gave this merchant.
    func suggestedCategory(for merchant: String?, note: String? = nil, type: TransactionType?, named: Bool = true) throws -> CategoryPick? {
        guard let type, type != .transfer, !type.isBalanceAdjustment else { return nil }
        let merchantKey = CategoryRules.merchantKey(merchant)
        let noteKey = note.map(CategoryRules.normalizedName).flatMap { $0.isEmpty ? nil : $0 }
        guard merchantKey != nil || noteKey != nil else { return nil }

        let categories = try categories()
        let categoriesByID = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
        let confirmed = TransactionStatus.confirmed.rawValue
        let history = try context.fetch(FetchDescriptor<TransactionModel>(
            predicate: #Predicate { $0.statusRaw == confirmed && $0.categoryID != nil },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse), SortDescriptor(\.createdAt, order: .reverse)]
        ))
        let (keyword, words) = CategoryRules.category(forMerchant: merchant, note: note)
        var asked: [String: Bool] = [:]
        func isSame(_ name: String?) -> Bool {
            guard let name, let merchantKey else { return false }
            if let known = asked[name] { return known }
            let same = CategoryRules.merchantKey(name) == merchantKey
            asked[name] = same
            return same
        }
        func chosen(_ matches: (TransactionModel) -> Bool) -> CategoryPick? {
            for transaction in history {
                guard transaction.categoryIsAutomatic != true, matches(transaction), !transaction.details.isRepayment,
                      let id = transaction.categoryID, let category = categoriesByID[id], !CategoryRules.isOther(category) else { continue }
                // Older Wallet and bank logs only auto-assigned Subscriptions.
                let source = TransactionSource(rawValue: transaction.sourceRaw)
                if transaction.categoryIsAutomatic == nil && (source == .notification || source == .wallet)
                    && keyword == CategoryRules.subscriptions
                    && CategoryRules.categoryKey(category.name) == CategoryRules.categoryKey(CategoryRules.subscriptions) {
                    continue
                }
                let pick = CategoryPick(category, category.subcategory(of: transaction.details).flatMap { $0.isOffered ? $0 : nil })
                // A category chosen without a subcategory gets the one the words name.
                guard pick.detail == nil, let keyword, categories.pick(named: keyword)?.categoryID == id else { return pick }
                return categories.detailed(pick, named: keyword, from: words)
            }
            return nil
        }
        var notes: [String: String] = [:]
        func key(_ note: String) -> String {
            if let known = notes[note] { return known }
            let key = CategoryRules.normalizedName(note)
            notes[note] = key
            return key
        }
        if let noteKey, let pick = chosen({ $0.note.map(key) == noteKey }) { return pick }
        if let pick = chosen({ isSame($0.merchant) || isSame($0.details.detected) }) { return pick }

        // Who paid says nothing about what money in is for.
        if type == .income { return ["Income", "Salary", CategoryRules.other].lazy.compactMap { categories.pick(named: $0) }.first }
        if let keyword, let pick = categories.pick(named: keyword, from: words) { return pick }
        if let noteKey, let pick = chosen({ $0.note.map { PastDetails.isPart(key($0), of: noteKey) || PastDetails.isPart(noteKey, of: key($0)) } == true }) { return pick }
        if named, let merchant, merchantKey != nil, case let shown = try displayName(for: merchant), shown != merchant,
           let pick = try suggestedCategory(for: shown, type: type, named: false), !CategoryRules.isOther(pick.categoryID.flatMap { categoriesByID[$0] }) {
            return pick
        }
        // Without a merchant there is nothing to call Other.
        return merchantKey == nil ? nil : categories.pick(named: CategoryRules.other)
    }

    /// Bank-alert and Apple Pay expenses that still have no real category (none, or the automatic Other) and
    /// that nobody has edited since they were logged, newest first. A row the user changed is never touched.
    func loggedExpensesNeedingCategory() throws -> [Transaction] {
        let otherKey = CategoryRules.categoryKey(CategoryRules.other)
        let names = Dictionary(uniqueKeysWithValues: try categories().map { ($0.id, $0.name) })
        return try transactions().filter { t in
            guard t.status == .confirmed, t.type == .expense, t.source == .notification || t.source == .wallet,
                  t.merchant != nil, !t.extra.isBetweenPeople, !t.paysPlan, t.subscriptionPayment == nil,
                  t.updatedAt == t.createdAt else { return false }
            guard let id = t.categoryID else { return true }
            return t.categoryIsAutomatic == true && names[id].map(CategoryRules.categoryKey) == otherKey
        }
        .sorted { $0.createdAt > $1.createdAt }
    }

    /// Gives a row from `loggedExpensesNeedingCategory` an automatic ("Auto") category, unless it was edited since.
    func setAutomaticCategory(_ pick: CategoryPick, for id: UUID) throws {
        guard let model = try transactionModel(id), model.updatedAt == model.createdAt, !model.details.isBetweenPeople,
              model.statusRaw == TransactionStatus.confirmed.rawValue,
              let categoryID = pick.categoryID, try categoryModel(categoryID) != nil else { return }
        model.take(pick)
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
                for (name, details) in CategoryRules.starters {
                    context.insert(CategoryModel(Category(id: UUID(), name: name, createdAt: t, updatedAt: t,
                                                          extra: CategoryExtra(details: details.isEmpty ? nil : details))))
                }
                try commit()
                defaults.set(true, forKey: Self.laterStartersKey)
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
        try addLaterStarters()
        try groupLife()
    }

    /// Once for data from before build 146: Health, Personal Care, Entertainment, Travel, Education and Gifts & Donations become
    /// Life & Entertainment. Their payments keep their subcategory, or get the one named after their old category. Budgets add
    /// up; a category whose budget covers another period stays as it is. Every phone comes to the same result by itself.
    private func groupLife() throws {
        guard !defaults.bool(forKey: Self.groupedKey) else { return }
        let models = try categoryModels()
        guard !models.isEmpty else { return }
        let lifeKey = CategoryRules.categoryKey(CategoryRules.life), newID = UUID(stable: "category|\(lifeKey)"), t = now()
        var target = models.first { $0.id == newID } ?? models.first { CategoryRules.categoryKey($0.name) == lifeKey }
        var budgets = try budgetModels().filter { budget in budget.categoryID != nil && budget.categoryID == target?.id }
        var old: [(model: CategoryModel, home: String?)] = []
        // Another phone did it before: what is called Health now is the user's own.
        if target?.id != newID {
            for group in CategoryRules.grouped {
                for model in models.filter({ CategoryRules.categoryKey($0.name) == group.key }).sorted(by: { CategoryRules.prefers($0.value, over: $1.value) }) {
                    let own = try budgetModels().filter { $0.categoryID == model.id }
                    if let one = own.first, let first = budgets.first, one.value.extra != first.value.extra { continue }
                    budgets += own
                    old.append((model, group.home))
                }
            }
        }
        guard !old.isEmpty else { return defaults.set(true, forKey: Self.groupedKey) }
        do {
            var life = target?.value ?? Category(id: newID, name: CategoryRules.life, createdAt: t, updatedAt: t)
            let own = life.subcategories, names = Set(own.map { CategoryRules.normalizedName($0.name) })
            life.extra.keep(own + CategoryRules.lifeDetails.map { (CategoryRules.normalizedName($0), $0) }.filter { !names.contains($0.0) }
                .map { Subcategory(id: Subcategory.id($0.0, in: life.id), name: $0.1) })
            for (model, _) in old { life.takeIn(model.value) }
            if let target { target.extraData = life.extra.stored; target.updatedAt = t } else {
                let model = CategoryModel(life)
                context.insert(model)
                target = model
            }
            let moved = Dictionary(uniqueKeysWithValues: old.map { ($0.model.id, (category: $0.model.value, home: $0.home)) })
            func pick(_ id: UUID?, _ entry: some Subcategorised) -> CategoryPick? {
                id.flatMap { moved[$0] }.map { life.pick(entry, from: $0.category, home: $0.home) }
            }
            for row in try allTransactionModels() {
                guard let pick = pick(row.categoryID, row.details) else { continue }
                row.take(pick)
                // Just newer, so that the last category of a merchant is still the one the user gave last.
                row.updatedAt = row.updatedAt.addingTimeInterval(0.001)
            }
            for item in try recurringModels() {
                var extra = RecurringExtra.read(item.extraData)
                guard let pick = pick(item.categoryID, extra) else { continue }
                extra.take(pick)
                item.extraData = extra.stored; item.categoryID = life.id; item.updatedAt = t
            }
            for item in try subscriptionModels() {
                var extra = SubscriptionExtra.read(item.extraData)
                guard let pick = pick(item.categoryID, extra) else { continue }
                extra.take(pick)
                item.extraData = extra.stored; item.categoryID = life.id
            }
            for plan in try payLaterPurchaseModels() where plan.categoryID.map({ moved[$0] != nil }) ?? false {
                plan.categoryID = life.id; plan.updatedAt = t
            }
            for var template in try items(Template.self) {
                guard let pick = pick(template.categoryID, template) else { continue }
                template.categoryID = life.id
                template.take(pick)
                try put(template)
            }
            for var bill in try items(SharedBill.self) {
                guard let pick = pick(bill.categoryID, bill) else { continue }
                bill.categoryID = life.id
                bill.take(pick)
                try put(bill)
            }
            // ponytail: a saved filter for Health now finds all of Life & Entertainment.
            try replaceReferences(moved.mapValues { _ in life.id })
            if let keep = budgets.min(by: { $0.id.uuidString < $1.id.uuidString }) {
                keep.limitSen = min(budgets.reduce(0) { $0 + $1.limitSen }, Money.maxSen)
                keep.categoryID = life.id; keep.updatedAt = t
                for budget in budgets where budget.id != keep.id { context.delete(budget) }
            }
            for (model, _) in old { context.delete(model) }
        } catch { context.rollback(); throw error }
        try commit()
        defaults.set(true, forKey: Self.groupedKey)
    }

    /// Once for data from before build 119: the newer categories, and subcategories for Trekk's own ones that have none.
    /// The ids are the same on every phone, so two phones that both do this add one set.
    private func addLaterStarters() throws {
        guard !defaults.bool(forKey: Self.laterStartersKey) else { return }
        let models = try categoryModels()
        // None: they wait for a download, or the user wants none.
        guard !models.isEmpty else { return }
        // Another phone did it before this one signed in: what the user deleted since then stays away.
        let isDone = models.contains { model in
            let extra = model.value.extra
            return CategoryRules.laterStarters.contains(model.name)
                && (extra.starters != nil || CategoryRules.starters.contains { $0.name == model.name && $0.details == extra.details })
        }
        let t = now()
        for (name, details) in isDone ? [] : CategoryRules.starters {
            let key = CategoryRules.categoryKey(name), extra = CategoryExtra(details: details.isEmpty ? nil : details)
            if let model = models.first(where: { CategoryRules.categoryKey($0.name) == key }) {
                guard !details.isEmpty, model.value.extra.details == nil, model.value.extra.starters == nil else { continue }
                var old = model.value.extra
                old.details = details
                model.extraData = old.stored
                model.updatedAt = t
            } else if CategoryRules.laterStarters.contains(name) {
                context.insert(CategoryModel(Category(id: UUID(stable: "category|\(key)"), name: name, createdAt: t, updatedAt: t, extra: extra)))
            }
        }
        try commit()
        defaults.set(true, forKey: Self.laterStartersKey)
    }

    /// A new login on a wiped phone with nothing in the cloud starts like a fresh install.
    func restoreStarterCategories() throws {
        guard try categoryModels().isEmpty else { return }
        defaults.removeObject(forKey: Self.seededKey)
        try seedDefaultCategoriesIfNeeded()
    }

    // MARK: Accounts

    @discardableResult
    /// With `source`, the opening balance is moved out of that account by a transfer, in the same save.
    func createAccount(name: String, provider: Provider, startingBalanceSen: Int = 0, extra: AccountExtra = AccountExtra(),
                       movedFrom source: UUID? = nil) throws -> Account {
        let clean = try validName(name, existing: accountModels().map(\.name))
        let t = now()
        let account = Account(id: UUID(), name: clean, provider: provider,
                              startingBalanceSen: source == nil ? startingBalanceSen : 0, createdAt: t, updatedAt: t, extra: extra)
        context.insert(AccountModel(account))
        guard let source, startingBalanceSen != 0 else { try commit(); return account }
        do {
            _ = try addTransaction(TransactionDraft(type: .transfer, amountSen: startingBalanceSen, occurredAt: t,
                                                    accountID: source, destinationAccountID: account.id))
        } catch { context.rollback(); throw error }
        return account
    }

    /// Nil `extra` keeps the details it has.
    func updateAccount(id: UUID, name: String, provider: Provider, extra: AccountExtra? = nil) throws {
        guard let model = try accountModel(id) else { throw RepositoryError.notFound }
        let others = try accountModels().filter { $0.id != id }.map(\.name)
        model.name = try validName(name, existing: others)
        model.providerRaw = provider.rawValue
        if let extra { model.extraData = extra.stored }
        model.updatedAt = now()
        try commit()
    }

    /// The order of the cards on Home and of every account list.
    func arrangeAccounts(_ ids: [UUID]) throws {
        for model in try accountModels() {
            guard let place = ids.firstIndex(of: model.id) else { continue }
            var extra = AccountExtra.read(model.extraData)
            guard extra.order != place else { continue }
            extra.order = place
            model.extraData = extra.stored
            model.updatedAt = now()
        }
        try commit()
    }

    /// Changes some of an account's details and leaves the rest as it is now.
    func updateDetails(ofAccount id: UUID, _ change: (inout AccountExtra) -> Void) throws {
        guard let model = try accountModel(id) else { throw RepositoryError.notFound }
        var extra = AccountExtra.read(model.extraData)
        change(&extra)
        model.extraData = extra.stored
        model.updatedAt = now()
        try commit()
    }

    /// Changes the baseline without adding a transaction to history.
    func setOpeningBalance(accountID: UUID, to balanceSen: Int) throws {
        guard balanceSen.magnitude <= UInt(Money.maxSen) else { throw RepositoryError.balanceOutOfRange }
        guard let model = try accountModel(accountID) else { throw RepositoryError.notFound }
        try setBalance(of: model, to: balanceSen, at: now())  // exactly this from now on; older history is kept
        try commit()
    }

    /// A payment from a phone whose clock is ahead can carry a later time than `stamp`. It would still count on top of
    /// the balance the user just entered, so its effect comes off here.
    private func setBalance(of model: AccountModel, to targetSen: Int, at stamp: Date) throws {
        model.startingBalanceSen = 0
        model.balanceBaselineAt = stamp
        model.updatedAt = stamp
        model.startingBalanceSen = targetSen - Ledger.balanceSen(for: model.value, transactions: try transactions())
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
        if let model = try accountModel(accountID) { try setBalance(of: model, to: targetSen, at: stamp) }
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
        if let reassignTo { try replaceReferences([id: reassignTo]) }
        if let profile = try payLaterAccountModel(id) { context.delete(profile) }
        context.delete(model)
        try commit()
    }

    // MARK: Categories

    @discardableResult
    func createCategory(id: UUID = UUID(), name: String, symbolName: String = "tag", colorHex: Int = 0xE8742E, extra: CategoryExtra = CategoryExtra()) throws -> Category {
        let clean = try validCategoryName(name, existing: categoryModels())
        let t = now()
        let category = Category(id: id, name: clean, symbolName: symbolName, colorHex: colorHex, createdAt: t, updatedAt: t, extra: extra)
        context.insert(CategoryModel(category))
        try commit()
        return category
    }

    /// What uses a subcategory that got another name follows.
    func updateCategory(id: UUID, name: String, symbolName: String? = nil, colorHex: Int? = nil,
                        extra: CategoryExtra? = nil) throws {
        guard let model = try categoryModel(id) else { throw RepositoryError.notFound }
        let before = model.value
        let others = try categoryModels().filter { $0.id != id }
        model.name = try validCategoryName(name, existing: others)
        if let symbolName { model.symbolName = symbolName }
        if let colorHex { model.colorHex = colorHex }
        if let extra { model.extraData = extra.stored }
        model.updatedAt = now()
        let names = Dictionary(uniqueKeysWithValues: before.subcategories.map { ($0.id, $0.name) })
        let renamed = Dictionary(uniqueKeysWithValues: model.value.subcategories.filter { names[$0.id] != nil && names[$0.id] != $0.name }.map { ($0.id, $0) })
        if !renamed.isEmpty {
            func follow(_ entry: inout some Subcategorised) -> Bool {
                guard let new = before.subcategory(of: entry).flatMap({ renamed[$0.id] }) else { return false }
                entry.take(CategoryPick(before, new))
                return true
            }
            let stamp = now()
            for row in try allTransactionModels() where row.categoryID == id {
                var extra = row.details
                if follow(&extra) { row.extraData = extra.stored; row.updatedAt = stamp }
            }
            for item in try recurringModels() where item.categoryID == id {
                var extra = RecurringExtra.read(item.extraData)
                if follow(&extra) { item.extraData = extra.stored; item.updatedAt = stamp }
            }
            for item in try subscriptionModels() where item.categoryID == id {
                var extra = SubscriptionExtra.read(item.extraData)
                if follow(&extra) { item.extraData = extra.stored }
            }
            for plan in try payLaterPurchaseModels() where plan.categoryID == id {
                var extra = PayLaterExtra.read(plan.extraData)
                if follow(&extra) { plan.extraData = extra.stored; plan.updatedAt = stamp }
            }
            for var template in try items(Template.self) where template.categoryID == id {
                if follow(&template) { try put(template) }
            }
            for var bill in try items(SharedBill.self) where bill.categoryID == id {
                if follow(&bill) { try put(bill) }
            }
        }
        try commit()
    }

    /// Subcategories go with the rows that move to another category.
    private func moveDetails(of source: CategoryModel, to target: CategoryModel) {
        let before = target.value.extra
        var extra = before, all = target.value.subcategories, changed = false
        for one in source.value.ownSubcategories {
            let key = CategoryRules.normalizedName(one.name)
            if let same = all.firstIndex(where: { CategoryRules.normalizedName($0.name) == key }) {
                if one.isOffered, !all[same].isOffered { all[same].archived = nil; changed = true }
            } else { all.append(one); changed = true }
        }
        if changed { extra.keep(all) }
        guard extra != before else { return }
        target.extraData = extra.stored
        target.updatedAt = now()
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
                moveDetails(of: duplicate, to: survivor)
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
        try replaceReferences(replacements)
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
                if newID == nil { t.take(nil); t.categoryIsAutomatic = nil } else { t.categoryID = newID }
                t.updatedAt = stamp
            }
            for item in recurringUsers {
                if newID == nil { var extra = RecurringExtra.read(item.extraData); extra.take(nil); item.extraData = extra.stored }
                item.categoryID = newID
                item.updatedAt = stamp
            }
            for item in subscriptionUsers {
                if newID == nil { var extra = SubscriptionExtra.read(item.extraData); extra.take(nil); item.extraData = extra.stored }
                item.categoryID = newID
            }
            for plan in planUsers { plan.categoryID = newID; plan.updatedAt = stamp }
            for budget in sourceBudgets { budget.categoryID = newID; budget.updatedAt = stamp }
            if let newID {
                try replaceReferences([id: newID])
                if let target = try categoryModel(newID) { moveDetails(of: model, to: target) }
            }
        }
        for var bill in try items(SharedBill.self) where bill.categoryID == id {
            bill.categoryID = nil
            bill.take(nil)
            try put(bill)
        }
        context.delete(model)
        try commit()
    }

    // MARK: Budgets

    func moveBudget(_ id: UUID, to target: UUID) throws {
        guard id != target else { return }
        let order = try items(BudgetOrder.self).first { $0.id == BudgetOrder.onlyID } ?? BudgetOrder()
        var ids = try order.ordered(budgets(), categories: categories()).map(\.id)
        guard let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: target) else { return }
        ids.remove(at: from)
        ids.insert(id, at: to)
        try save(BudgetOrder(ids: ids))
    }

    @discardableResult
    func setBudget(categoryID: UUID?, limitSen: Int, extra: BudgetExtra? = nil) throws -> Budget {
        guard limitSen > 0, limitSen <= Money.maxSen else { throw RepositoryError.balanceOutOfRange }
        if let categoryID, try categoryModel(categoryID) == nil { throw RepositoryError.missingReference }
        let stamp = now()
        if let model = try budgetModels().first(where: { $0.categoryID == categoryID }) {
            model.limitSen = limitSen; model.updatedAt = stamp
            if let extra { model.extraData = extra.stored }
            try commit(); return model.value
        }
        let budget = Budget(id: UUID(), categoryID: categoryID, limitSen: limitSen, createdAt: stamp, updatedAt: stamp, extra: extra ?? BudgetExtra())
        context.insert(BudgetModel(budget)); try commit(); return budget
    }

    func deleteBudget(id: UUID) throws {
        guard let model = try budgetModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        context.delete(model); try commit()
    }

    // MARK: Savings goals

    @discardableResult
    func saveGoal(id: UUID? = nil, name: String, targetSen: Int, savedSen: Int, extra: GoalExtra? = nil) throws -> SavingsGoal {
        guard targetSen > 0, targetSen <= Money.maxSen, savedSen >= 0, savedSen <= Money.maxSen else {
            throw RepositoryError.balanceOutOfRange
        }
        let existing = try goalModels()
        let cleanName = try validName(name, existing: existing.filter { $0.id != id }.map(\.name))
        let stamp = now()
        if let id {
            guard let model = existing.first(where: { $0.id == id }) else { throw RepositoryError.notFound }
            model.name = cleanName; model.targetSen = targetSen; model.savedSen = savedSen; model.updatedAt = stamp
            if let extra { model.extraData = extra.stored }
            if let saved = GoalPlan.saved(model.value, through: stamp) { model.savedSen = saved.savedSen; model.extraData = saved.extra.stored }
            try commit(); return model.value
        }
        var goal = SavingsGoal(id: UUID(), name: cleanName, targetSen: targetSen, savedSen: savedSen,
                               createdAt: stamp, updatedAt: stamp, extra: extra ?? GoalExtra())
        goal = GoalPlan.saved(goal, through: stamp) ?? goal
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

    /// Adds what savings goals add by themselves. The amount and the next date are in one row, so two phones that both do
    /// this still add it once. Run it on synced data (see SyncEngine), or an older copy could undo the other phone's change.
    func saveDueGoals() throws {
        let stamp = now()
        var changed = false
        for model in try goalModels() {
            guard let goal = GoalPlan.saved(model.value, through: stamp) else { continue }
            model.savedSen = goal.savedSen; model.extraData = goal.extra.stored; model.updatedAt = stamp
            changed = true
        }
        if changed { try commit() }
    }

    func deleteGoal(id: UUID) throws {
        guard let model = try goalModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        context.delete(model); try commit()
    }

    // MARK: Recurring transactions

    @discardableResult
    func createRecurringTransaction(type: TransactionType, amountSen: Int, accountID: UUID,
                                    categoryID: UUID?, merchant: String?, note: String?, firstDueDate: Date) throws -> RecurringTransaction {
        let stamp = now()
        return try saveRecurring(RecurringTransaction(
            id: UUID(), type: type, amountSen: amountSen, accountID: accountID, categoryID: categoryID, merchant: merchant, note: note,
            dayOfMonth: 1, nextDueDate: firstDueDate, isActive: true, createdAt: stamp, updatedAt: stamp))
    }

    /// Adds it, or replaces the one with its id. What fell due before an edit, or while it was paused, is never recorded afterwards.
    @discardableResult
    func saveRecurring(_ input: RecurringTransaction, running: Bool = true) throws -> RecurringTransaction {
        var item = input
        guard item.type == .expense || item.type == .income || item.type == .transfer else { throw RepositoryError.invalidLink }
        guard item.amountSen > 0, item.amountSen <= Money.maxSen else { throw RepositoryError.balanceOutOfRange }
        guard try accountModel(item.accountID) != nil else { throw RepositoryError.missingReference }
        if item.type == .transfer {
            item.categoryID = nil
            guard let to = item.extra.destinationAccountID else { throw RepositoryError.invalid([.missingDestination]) }
            guard to != item.accountID else { throw RepositoryError.invalid([.sameAccount]) }
            guard try accountModel(to) != nil else { throw RepositoryError.missingReference }
        } else {
            item.extra.destinationAccountID = nil
        }
        if let categoryID = item.categoryID, try categoryModel(categoryID) == nil { throw RepositoryError.missingReference }
        if item.categoryID == nil { item.extra.take(nil) }
        item.merchant = clean(item.merchant); item.note = clean(item.note)
        if item.cycle == .monthly { item.extra.cycle = nil }
        let skipped = Set(item.extra.skipDays ?? []).intersection(1...7).sorted()
        item.extra.skipDays = item.cycle == .daily && !skipped.isEmpty ? skipped : nil
        guard item.extra.skipDays?.count != 7 else { throw RepositoryError.invalid([.missingDate]) }

        let stamp = now(), today = Ledger.calendar.startOfDay(for: stamp)
        let model = try recurringModels().first { $0.id == item.id }
        item.nextDueDate = Ledger.calendar.startOfDay(for: item.nextDueDate)
        // The 31st stays chosen while a short month has moved the date.
        item.dayOfMonth = model.flatMap { $0.nextDueDate == item.nextDueDate ? $0.dayOfMonth : nil }
            ?? Ledger.calendar.component(.day, from: item.nextDueDate)
        while item.skips(item.nextDueDate) || (model != nil && item.nextDueDate < today) {
            item.nextDueDate = item.nextDate(after: item.nextDueDate)
        }
        item.setRunning(running)
        item.updatedAt = stamp
        if let model { model.update(from: item) } else { context.insert(RecurringTransactionModel(item)) }
        try commit()
        return item
    }

    func deleteRecurringTransaction(id: UUID) throws {
        guard let model = try recurringModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        context.delete(model); try commit()
    }

    /// Records everything that fell due, once each, then moves the item to its next date.
    func generateDueRecurringTransactions() throws {
        let current = now()
        let due = try recurringModels().filter { $0.nextDueDate <= current && $0.value.isRunning }
        guard !due.isEmpty else { return }
        let accountIDs = Set(try accountModels().map(\.id))
        var known = Set(try allTransactionModels().map(\.id))
        do {
            for model in due {
                var item = model.value
                // One item without its account must not hold up the others.
                guard accountIDs.contains(item.accountID) else { continue }
                // Without its second account a transfer waits until the user chooses one.
                if item.type == .transfer {
                    guard let to = item.extra.destinationAccountID, to != item.accountID, accountIDs.contains(to) else { continue }
                }
                var extra = TransactionExtra()
                extra.take(CategoryPick(item.categoryID, item.extra))
                let draft = TransactionDraft(type: item.type, amountSen: item.amountSen, occurredAt: item.nextDueDate, accountID: item.accountID,
                                             destinationAccountID: item.extra.destinationAccountID, categoryID: item.categoryID,
                                             merchant: item.merchant, note: item.note)
                try checkDraft(draft)
                while item.nextDueDate <= current {
                    let stamp = now()
                    // The same id on every phone, so two phones that both record this date still make one payment.
                    let id = UUID(stable: "recurring|\(model.id)|\(Int(item.nextDueDate.timeIntervalSince1970))")
                    if known.insert(id).inserted {
                        context.insert(TransactionModel(Transaction(
                            id: id, type: draft.type, amountSen: draft.amountSen, occurredAt: item.nextDueDate,
                            accountID: draft.accountID, destinationAccountID: draft.destinationAccountID, categoryID: draft.categoryID,
                            merchant: clean(draft.merchant), note: clean(draft.note), source: .manual, status: .confirmed,
                            createdAt: stamp, updatedAt: stamp, extra: extra)))
                    }
                    item.nextDueDate = item.nextDate(after: item.nextDueDate)
                    model.updatedAt = stamp
                }
                model.nextDueDate = item.nextDueDate
            }
            try commit()
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: Subscriptions

    func saveSubscription(_ input: Subscription, editing: Bool = false, originalBillingDate: Date? = nil) throws {
        var subscription = input
        subscription.name = try validName(subscription.name, existing: [])
        let varies = subscription.extra.varies == true
        guard subscription.amountSen > 0 || (varies && subscription.amountSen == 0) else { throw RepositoryError.invalid([.amountNotPositive]) }
        guard subscription.amountSen <= Money.maxSen else { throw RepositoryError.invalid([.amountTooLarge]) }
        // Any app version would record the usual amount by itself.
        if varies, subscription.payment == .automatic { subscription.payment = .onCheck }
        subscription.extra.endsOn = subscription.extra.endsOn.map { Ledger.calendar.startOfDay(for: $0) }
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
            if subscription.isAutomatic {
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

    /// `amountSen`: what was paid, for a bill whose amount changes.
    @discardableResult
    func tickSubscriptionBill(id: UUID, billingDate: Date, amountSen: Int? = nil, logged: LoggedPaymentFound.Answer = .ask) throws -> Transaction? {
        guard let model = try subscriptionModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        let subscription = model.value
        guard subscription.showsInBills, subscription.billingDates(through: billingDate).last == billingDate else { return nil }
        var completed = try completedBillDates()[id, default: []].union(subscription.reminderDates)
        guard completed.insert(billingDate).inserted else { return nil }
        let found = try subscriptionCandidates(subscription, on: billingDate, amountSen: amountSen)
        let transaction: Transaction?
        switch logged {
        case .ask where !found.isEmpty: throw LoggedPaymentFound(payments: Array(found.prefix(4)))
        case .this(let id):
            guard found.contains(where: { $0.id == id }), let row = try transactionModel(id) else {
                throw PeopleProblem("That expense is no longer available for this bill.")
            }
            row.subscriptionID = subscription.id
            row.subscriptionBillingDate = billingDate
            row.previousSubscriptionPaymentID = model.latestPaymentID
            row.automaticSubscriptionPayment = false
            var extra = row.details
            extra.matchedSubscription = true
            row.extraData = extra.stored
            row.updatedAt = now()
            model.latestPaymentID = row.id
            model.reopenedDates = subscription.reopenedDates.filter { $0 != billingDate }
            transaction = row.value
        default:
            transaction = try completeBill(model, on: billingDate, automatically: false, amountSen: amountSen)
        }
        advanceBillSchedule(model, past: completed)
        try commit()
        return transaction
    }

    private func subscriptionCandidates(_ subscription: Subscription, on date: Date, amountSen: Int?) throws -> [Transaction] {
        guard subscription.payment != .reminder, let account = subscription.accountID,
              let amount = subscription.asksAmount ? amountSen : subscription.amountSen, amount > 0 else { return [] }
        let candidates = try LoggedPaymentFound.candidates(amount, from: account, on: date, in: transactions())
        let window = subscription.cycle == .weekly ? 3 : 7
        return try candidates.filter { payment in
            guard let occurred = payment.occurredAt,
                  let gap = Ledger.calendar.dateComponents([.day], from: date, to: Ledger.calendar.startOfDay(for: occurred)).day,
                  abs(gap) <= window, payment.extra.splitID == nil, payment.linkedTransactionID == nil else { return false }
            return try !isPayLaterRecord(payment.id)
        }
    }

    func undoSubscriptionPayment(id: UUID) throws {
        guard let row = try transactionModel(id), let payment = row.subscriptionPayment else { return }
        guard row.details.matchedSubscription == true else { return try deleteTransaction(id: id) }
        try unlinkSubscriptionPayment(row, payment)
        row.updatedAt = now()
        try commit()
    }

    private func unlinkSubscriptionPayment(_ row: TransactionModel, _ payment: SubscriptionPaymentLink) throws {
        try reopenSubscription(payment, removing: row.id, transactions: allTransactionModels())
        row.subscriptionID = nil
        row.subscriptionBillingDate = nil
        row.previousSubscriptionPaymentID = nil
        row.automaticSubscriptionPayment = nil
        var extra = row.details
        extra.matchedSubscription = nil
        row.extraData = extra.stored
    }

    func untickSubscriptionReminder(id: UUID, billingDate: Date) throws {
        guard let model = try subscriptionModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        guard let dates = model.reminderDates, dates.contains(billingDate) else { return }
        model.reminderDates = dates.filter { $0 != billingDate }
        model.reopenedDates = (model.reopenedDates ?? []) + [billingDate]
        try commit()
    }

    func generateDueSubscriptionPayments() throws {
        let models = try subscriptionModels().filter { $0.showsInBills && $0.accountID != nil && $0.value.isAutomatic }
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
            // An existing expense with the exact merchant needs a choice before a scheduled expense is created.
            let name = SmartName.key(subscription.name)
            let found = try subscriptionCandidates(subscription, on: billingDate, amountSen: nil)
            guard name.isEmpty || !found.contains(where: {
                [$0.merchant, $0.extra.detected].compactMap { $0 }.contains { SmartName.key($0) == name }
            }) else { continue }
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
    private func completeBill(_ model: SubscriptionModel, on date: Date, automatically: Bool, amountSen: Int? = nil) throws -> Transaction? {
        let subscription = model.value
        if subscription.payment == .reminder {
            model.reminderDates = subscription.reminderDates + [date]
            model.reopenedDates = subscription.reopenedDates.filter { $0 != date }
            return nil
        }
        var extra = TransactionExtra()
        extra.take(CategoryPick(subscription.categoryID, subscription.extra))
        let draft = TransactionDraft(type: .expense, amountSen: subscription.asksAmount ? amountSen : subscription.amountSen,
                                     occurredAt: automatically ? date : now(), accountID: subscription.accountID,
                                     categoryID: subscription.categoryID, merchant: subscription.name,
                                     paymentMethod: subscription.paymentMethod, extra: extra)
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
            let pick = try suggestedCategory(for: draft.merchant, type: draft.type)
            draft.categoryID = pick?.categoryID
            if pick?.detail != nil { var extra = draft.extra ?? TransactionExtra(); extra.take(pick); draft.extra = extra }
        }
        // Logged by an automation, not typed. The category above used the full name.
        if automaticallyCategorize { (draft.merchant, draft.extra) = try named(draft.merchant, draft.extra) }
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
            loggedBy: draft.source == .notification || draft.source == .wallet ? deviceID : nil,
            extra: draft.extra ?? TransactionExtra())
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
                reason: "Ambiguous internal transfer match", rawText: rawText, occurredAt: draft.occurredAt)
        case .matched(let existing):
            guard let model = try transactionModel(existing.id) else { throw RepositoryError.notFound }
            let outgoing = draft.type == .expense
            let sourceID = outgoing ? draft.accountID : existing.accountID
            let destinationID = outgoing ? existing.accountID : draft.accountID
            let transfer = TransactionDraft(
                type: .transfer, amountSen: draft.amountSen,
                occurredAt: outgoing ? draft.occurredAt : existing.occurredAt,
                accountID: sourceID, destinationAccountID: destinationID,
                merchant: outgoing ? clean(draft.merchant) : existing.detectedName,
                source: .notification, paymentMethod: .bankTransfer)
            try checkDraft(transfer, editing: existing.id)
            model.typeRaw = TransactionType.transfer.rawValue
            model.occurredAt = transfer.occurredAt
            model.accountID = sourceID
            model.destinationAccountID = destinationID
            model.take(nil)
            model.categoryIsAutomatic = nil
            var out = existing
            if outgoing { out.merchant = transfer.merchant; out.extra.detected = transfer.merchant; out.extra.renamed = nil }
            try takeName(of: out, for: model)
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
            keep.take(nil)
            keep.categoryIsAutomatic = nil
            try takeName(of: pair.outgoing, for: keep)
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
        if model.details.groupID != nil { throw PeopleProblem("Manage this payment in Paybacks.") }
        if try isPayLaterRecord(id) { throw RepositoryError.linkedToPayLater }
        var draft = draft
        // The expense a refund was for can have been deleted on another phone.
        if let link = draft.linkedTransactionID, link == model.linkedTransactionID, try transactionModel(link) == nil { draft.linkedTransactionID = nil }
        try checkDraft(draft, editing: id)
        try checkPeople(model, draft)
        if let payment = model.subscriptionPayment, model.details.matchedSubscription == true,
           draft.type != .expense || draft.amountSen != model.amountSen || draft.accountID != model.accountID || draft.occurredAt != model.occurredAt {
            try unlinkSubscriptionPayment(model, payment)
        }
        model.typeRaw = draft.type?.rawValue
        model.amountSen = draft.amountSen
        model.occurredAt = draft.occurredAt
        model.accountID = draft.accountID
        model.destinationAccountID = draft.destinationAccountID
        if model.categoryID != draft.categoryID { model.take(CategoryPick(main: draft.categoryID)) }
        model.categoryIsAutomatic = draft.categoryID.map { _ in false }
        if var extra = draft.extra {
            if draft.categoryID == nil { extra.take(nil) }
            (extra.detected, extra.renamed) = (model.details.detected, model.details.renamed)
            extra.matchedSubscription = model.details.matchedSubscription
            extra.plans = model.details.plans
            model.extraData = extra.stored
        }
        // It no longer covers what it paid, so those instalments open again.
        if !model.value.planParts.isEmpty, draft.type != .expense || model.value.freeSen < 0 {
            var extra = model.details
            extra.plans = []
            model.extraData = extra.stored
        }
        let hasLearned = try rename(model, to: draft.merchant)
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
        if hasLearned { try tidyNames() }
    }

    func deleteTransaction(id: UUID) throws {
        let transactions = try allTransactionModels()
        guard let model = transactions.first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        if let refund = transactions.first(where: { $0.linkedTransactionID == id }) { throw try refundProblem(refund) }
        if model.details.groupID != nil { throw PeopleProblem("Manage this payment in Paybacks.") }
        if try isPayLaterRecord(id) { throw RepositoryError.linkedToPayLater }
        try releasePeople(model)
        if let payment = model.subscriptionPayment { try reopenSubscription(payment, removing: id, transactions: transactions) }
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

    private func reopenSubscription(_ payment: SubscriptionPaymentLink, removing id: UUID, transactions: [TransactionModel]) throws {
        guard let subscription = try subscriptionModels().first(where: { $0.id == payment.subscriptionID }) else { return }
        if !(subscription.reopenedDates ?? []).contains(payment.billingDate) {
            subscription.reopenedDates = (subscription.reopenedDates ?? []) + [payment.billingDate]
        }
        if subscription.latestPaymentID == id {
            subscription.latestPaymentID = transactions.first {
                $0.id == payment.previousPaymentID && $0.subscriptionID == subscription.id
                    && $0.statusRaw == TransactionStatus.confirmed.rawValue
            }?.id
        }
    }

    // MARK: Items

    func items<T: SyncedItem>(_ type: T.Type = T.self) throws -> [T] {
        try context.fetch(FetchDescriptor<ItemModel>(sortBy: [SortDescriptor(\.createdAt)])).values(type)
    }

    /// Adds it, or replaces the one with its id.
    func save<T: SyncedItem>(_ item: T) throws {
        try put(item)
        try commit()
    }

    /// The same without saving, for a change that is one part of a larger one. Call `commit()` after it.
    func put<T: SyncedItem>(_ item: T) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(item), id = item.id, stamp = now()
        if let model = try context.fetch(FetchDescriptor<ItemModel>(predicate: #Predicate { $0.id == id })).first {
            model.data = data
            model.updatedAt = stamp
        } else {
            context.insert(ItemModel(id: id, kind: T.kind, data: data, createdAt: stamp))
        }
    }

    func deleteItem(_ id: UUID) throws {
        guard let model = try context.fetch(FetchDescriptor<ItemModel>(predicate: #Predicate { $0.id == id })).first else {
            throw RepositoryError.notFound
        }
        context.delete(model)
        try commit()
    }

    /// Points items and details at the account or category that takes another's place. Doesn't save.
    func replaceReferences(_ replacements: [UUID: UUID]) throws {
        func replaced(_ data: Data?) -> Data? {
            guard let data else { return nil }
            var text = String(decoding: data, as: UTF8.self)
            for (old, new) in replacements { text = text.replacingOccurrences(of: old.uuidString, with: new.uuidString, options: .caseInsensitive) }
            let result = Data(text.utf8)
            return result == data ? nil : result
        }
        for model in try context.fetch(FetchDescriptor<ItemModel>()) {
            if let data = replaced(model.data) { model.data = data; model.updatedAt = now() }
        }
        for model in try recurringModels() {
            if let data = replaced(model.extraData) { model.extraData = data; model.updatedAt = now() }
        }
    }

    // MARK: Review Items

    /// Create an incomplete transaction for the review inbox. Bypasses draft validation because
    /// review items are intentionally incomplete (no type, amount, etc.).
    @discardableResult
    func addReviewItem(accountID: UUID, source: TransactionSource, reason: String, rawText: String? = nil,
                       type: TransactionType? = nil, amountSen: Int? = nil, merchant: String? = nil,
                       status: TransactionStatus = .needsReview, occurredAt: Date? = nil) throws -> Transaction {
        guard try accountModel(accountID) != nil else { throw RepositoryError.missingReference }
        let t = now()
        let (merchant, extra) = try named(merchant)
        let tx = Transaction(
            id: UUID(), type: type, amountSen: amountSen, occurredAt: occurredAt ?? t,
            accountID: accountID, destinationAccountID: nil, categoryID: nil,
            merchant: merchant, note: nil, source: source, status: status, paymentMethod: nil,
            rawNotificationText: rawText,
            reviewReason: reason, createdAt: t, updatedAt: t, loggedBy: deviceID, extra: extra)
        context.insert(TransactionModel(tx))
        try commit()
        return tx
    }

    func discardReviewItem(id: UUID) throws {
        guard let model = try transactionModel(id) else { throw RepositoryError.notFound }
        model.statusRaw = TransactionStatus.discarded.rawValue
        model.updatedAt = now()
        try commit()
        try filterReview()  // the ones like it go too
    }

    /// The user says an alert that was put away by itself is a payment after all. Ones like it stay in Review from now on.
    func keepAlert(id: UUID) throws {
        guard let model = try transactionModel(id) else { throw RepositoryError.notFound }
        model.statusRaw = TransactionStatus.needsReview.rawValue
        model.reviewReason = AlertNoise.kept
        model.updatedAt = now()
        try commit()
    }

    /// Puts adverts and notices in Review away. Also those from before Trekk could tell.
    func filterReview() throws {
        let models = try allTransactionModels()
        let past = models.map(\.value)
        for model in models where model.statusRaw == TransactionStatus.needsReview.rawValue && AlertNoise.isUnread(model.reviewReason) && model.reviewReason != AlertNoise.kept {
            guard let text = model.rawNotificationText, let reason = AlertNoise.reason(text, past: past) else { continue }
            model.statusRaw = TransactionStatus.discarded.rawValue
            model.reviewReason = reason
            model.updatedAt = now()
        }
        try commit()
    }

    /// Reads alerts again that are waiting in Review or were put away as adverts, and records the payments in them. Runs for a
    /// new alert, when Trekk opens and right after an update, so each wording an update teaches also reaches the older alerts.
    /// Runs after `pairOwnTransfers`, which takes halves of a transfer first. One that may be recorded already, by hand for
    /// example, stays where it is. Returns what was recorded.
    @discardableResult
    func readReview(only id: UUID? = nil) throws -> [Transaction] {
        let models = try allTransactionModels()
        let past = models.map(\.value)
        let recorded = past.filter { $0.status == .confirmed }
        var read = [TransactionModel]()
        for model in models where id == nil || model.id == id {
            let waits = model.statusRaw == TransactionStatus.needsReview.rawValue && AlertNoise.isUnread(model.reviewReason)
            let isFiltered = model.statusRaw == TransactionStatus.discarded.rawValue && model.reviewReason?.hasPrefix(AlertNoise.prefix) == true
            guard waits || isFiltered, let text = model.rawNotificationText, let account = model.accountID, let at = model.occurredAt,
                  let provider = try accountModel(account)?.value.provider else { continue }
            var found: ParsedNotification?
            if case .parsed(let known) = NotificationParser.parse(provider: provider, text: text) { found = known }
            // What was put away counts only in a wording that is known for sure.
            else if waits, !AlertNoise.isRejected(text, past: past) { found = AlertReader.read(text) }
            guard let found else { continue }
            let isKnown = recorded.contains {
                guard $0.amountSen == found.amountSen, let then = $0.occurredAt, abs(then.timeIntervalSince(at)) < 86_400 else { return false }
                return found.type == .expense ? $0.accountID == account && ($0.type == .expense || $0.type == .transfer)
                    : $0.destinationAccountID == account || ($0.accountID == account && ($0.type == .income || $0.type == .refund))
            }
            if isKnown { continue }
            let pick = try suggestedCategory(for: found.merchant, type: found.type)
            var row = model.value
            (row.merchant, row.extra.detected, row.extra.renamed) = (found.merchant, found.merchant, nil)
            try takeName(of: row, for: model)
            model.typeRaw = found.type.rawValue
            model.amountSen = found.amountSen
            model.paymentMethodRaw = found.paymentMethod?.rawValue
            model.take(pick)
            model.categoryIsAutomatic = pick.map { _ in true }
            model.statusRaw = TransactionStatus.confirmed.rawValue
            model.reviewReason = nil
            // One that has only just come counts as unedited, so the on-device model may still find its category.
            model.updatedAt = id == nil ? now() : model.createdAt
            read.append(model)
        }
        try commit()
        return read.map(\.value)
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

    var username: String? { (try? context.fetch(FetchDescriptor<ProfileModel>()))?.first?.username }

    /// An empty name removes it. `SyncEngine.saveUsername` first makes sure nobody else has it.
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
            Self.willSave?(context)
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
                // Also as the bank wrote it: a file from before Trekk changed how it shows names has that.
                for payee in [t.merchant] + (t.extra.detected.map { [$0, CategoryRules.shortName($0)] } ?? []) {
                    keys.insert(WalletCSV.key(account: name, date: date, amount: amount, type: type, note: t.note, payee: payee))
                }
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
                                newCategories: missing(fresh.filter { $0.type != .transfer && $0.pick(in: categories) == nil }.map(\.category), existing: categories.map(\.name), key: CategoryRules.categoryKey))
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
            let categories = try addingSubcategories(of: preview.rows)
            var picks: [[String]: CategoryPick?] = [:]
            for row in preview.rows {
                let account = csvAccount(row.account, in: accounts)
                let destination = row.type == .transfer ? csvAccount(row.destination, in: accounts) : nil
                let words = [row.type.rawValue, row.category, row.subcategory]
                let pick = picks[words] ?? row.pick(in: categories)
                picks[words] = .some(pick)
                let draft = TransactionDraft(type: row.type, amountSen: row.amountSen, occurredAt: row.date,
                    accountID: account?.id, destinationAccountID: destination?.id,
                    categoryID: pick?.categoryID,
                    merchant: row.fields["payee"], note: row.fields["note"], source: .csv, paymentMethod: row.paymentMethod)
                try checkDraft(draft)
                // Names typed in the other app stay as they are.
                var (merchant, extra) = SmartName.looksDetected(draft.merchant ?? "") ? try named(draft.merchant) : (clean(draft.merchant), TransactionExtra())
                extra.take(pick)
                let metadata = String(decoding: try JSONEncoder().encode(row.fields), as: UTF8.self)
                let recorded = recordedAt(row.date, in: [account, destination], now: t)
                let transaction = Transaction(id: UUID(), type: draft.type, amountSen: draft.amountSen,
                    occurredAt: draft.occurredAt, accountID: draft.accountID,
                    destinationAccountID: draft.destinationAccountID, categoryID: draft.categoryID,
                    merchant: merchant, note: draft.note, source: .csv, status: .confirmed,
                    paymentMethod: draft.paymentMethod, createdAt: recorded, updatedAt: t,
                    csvMetadata: metadata, csvImportKey: row.key, extra: extra)
                context.insert(TransactionModel(transaction))
            }
            try commit()
            return preview
        } catch {
            context.rollback()
            throw error
        }
    }

    /// The categories, with the subcategories that only the file knows. Doesn't save.
    private func addingSubcategories(of rows: [WalletCSVRow]) throws -> [Category] {
        var all = try categories()
        var seen = Set<[String]>()
        for row in rows where !row.subcategory.isEmpty && seen.insert([row.type.rawValue, row.category, row.subcategory]).inserted {
            guard let pick = row.pick(in: all), let index = all.firstIndex(where: { $0.id == pick.categoryID }),
                  let new = all[index].subcategory(of: pick), !all[index].subcategories.contains(where: { $0.id == new.id }) else { continue }
            all[index].extra.keep(all[index].subcategories + [Subcategory(id: new.id, name: new.name)])
            guard let model = try categoryModel(all[index].id) else { continue }
            model.extraData = all[index].extra.stored
            model.updatedAt = now()
        }
        return all
    }

    /// `createdAt` for an imported payment. One from before the user set the balance is already part of it.
    func recordedAt(_ date: Date, in accounts: [Account?], now t: Date) -> Date {
        let balanceSet = accounts.compactMap { $0?.balanceBaselineAt }.filter { $0 > date }.min()
        return balanceSet.map { min(t, $0.addingTimeInterval(-0.001)) } ?? t
    }

    /// Saves the chosen statement rows as one operation: all of them, or none.
    func importStatement(_ rows: [StatementRow], accountID: UUID) throws {
        guard let account = try accounts().first(where: { $0.id == accountID }) else { throw RepositoryError.missingReference }
        let autosave = context.autosaveEnabled
        context.autosaveEnabled = false
        defer { context.autosaveEnabled = autosave }
        do {
            let t = now()
            var categories: [String: CategoryPick?] = [:]
            for row in rows {
                let type: TransactionType = row.isIncoming ? .income : .expense
                let key = "\(type)|\(row.text)"
                if categories[key] == nil { categories[key] = .some(try suggestedCategory(for: row.text, type: type)) }
                var (merchant, extra) = try named(row.text)
                let pick = categories[key] ?? nil
                extra.take(pick)
                let draft = TransactionDraft(type: type, amountSen: row.amountSen, occurredAt: row.date, accountID: accountID,
                                             categoryID: pick?.categoryID, merchant: merchant, source: .csv)
                try checkDraft(draft)
                context.insert(TransactionModel(Transaction(id: UUID(), type: type, amountSen: draft.amountSen, occurredAt: draft.occurredAt,
                    accountID: accountID, categoryID: draft.categoryID, merchant: clean(draft.merchant), source: .csv, status: .confirmed,
                    createdAt: recordedAt(row.date, in: [account], now: t), updatedAt: t,
                    categoryIsAutomatic: draft.categoryID.map { _ in true }, extra: extra)))
            }
            try commit()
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
