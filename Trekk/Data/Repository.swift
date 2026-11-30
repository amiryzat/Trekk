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
    case wouldCreateSelfTransfer
    case hasLinkedRefunds
    case invalidLink
    case balanceOutOfRange
    case noBalanceChange
    case adjustmentReasonRequired
    case adjustmentOnlyViaAccount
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

    private let context: ModelContext
    private let now: () -> Date
    private let defaults: UserDefaults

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

    func transactions() throws -> [Transaction] {
        try allTransactionModels().map(\.value)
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
            if try !categoryModels().contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                let t = now()
                context.insert(CategoryModel(Category(id: UUID(), name: name, createdAt: t, updatedAt: t)))
                try commit()
            }
            defaults.set(true, forKey: Self.subscriptionsKey)
        }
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
        model.updatedAt = now()
        try commit()
    }

    func balanceSen(for accountID: UUID) throws -> Int {
        guard let model = try accountModel(accountID) else { throw RepositoryError.notFound }
        return Ledger.balanceSen(for: model.value, transactions: try transactions())
    }

    /// Sets a target current balance and records the signed difference as an auditable transaction.
    @discardableResult
    func adjustBalance(accountID: UUID, to targetSen: Int, reason: String) throws -> Transaction {
        guard targetSen.magnitude <= UInt(Money.maxSen) else { throw RepositoryError.balanceOutOfRange }
        guard try accountModel(accountID) != nil else { throw RepositoryError.notFound }
        let note = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { throw RepositoryError.adjustmentReasonRequired }
        let (difference, overflow) = targetSen.subtractingReportingOverflow(try balanceSen(for: accountID))
        guard !overflow, difference.magnitude <= UInt(Money.maxSen) else { throw RepositoryError.balanceOutOfRange }
        guard difference != 0 else { throw RepositoryError.noBalanceChange }

        let stamp = now()
        let transaction = Transaction(
            id: UUID(), type: difference > 0 ? .balanceIncrease : .balanceDecrease,
            amountSen: Int(difference.magnitude), occurredAt: stamp, accountID: accountID,
            merchant: nil, note: note, source: .manual, status: .confirmed,
            createdAt: stamp, updatedAt: stamp)
        context.insert(TransactionModel(transaction))
        try commit()
        return transaction
    }

    /// If transactions use the account, `reassignTo` must name another account; otherwise throws `.inUse`.
    func deleteAccount(id: UUID, reassignTo: UUID? = nil) throws {
        guard let model = try accountModel(id) else { throw RepositoryError.notFound }
        let users = try allTransactionModels().filter { $0.accountID == id || $0.destinationAccountID == id }
        if !users.isEmpty {
            guard let target = reassignTo else { throw RepositoryError.inUse(users.count) }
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
        }
        context.delete(model)
        try commit()
    }

    // MARK: Categories

    @discardableResult
    func createCategory(name: String) throws -> Category {
        let clean = try validName(name, existing: categoryModels().map(\.name))
        let t = now()
        let category = Category(id: UUID(), name: clean, createdAt: t, updatedAt: t)
        context.insert(CategoryModel(category))
        try commit()
        return category
    }

    func updateCategory(id: UUID, name: String) throws {
        guard let model = try categoryModel(id) else { throw RepositoryError.notFound }
        let others = try categoryModels().filter { $0.id != id }.map(\.name)
        model.name = try validName(name, existing: others)
        model.updatedAt = now()
        try commit()
    }

    /// If transactions use the category, `reassignment` is required; otherwise throws `.inUse`.
    func deleteCategory(id: UUID, reassignment: CategoryReassignment? = nil) throws {
        guard let model = try categoryModel(id) else { throw RepositoryError.notFound }
        let users = try allTransactionModels().filter { $0.categoryID == id }
        if !users.isEmpty {
            guard let reassignment else { throw RepositoryError.inUse(users.count) }
            var newID: UUID?
            if case .to(let target) = reassignment {
                guard target != id, try categoryModel(target) != nil else { throw RepositoryError.invalidReassignment }
                newID = target
            }
            let stamp = now()
            for t in users {
                t.categoryID = newID
                t.updatedAt = stamp
            }
        }
        context.delete(model)
        try commit()
    }

    // MARK: Transactions

    @discardableResult
    func addTransaction(_ draft: TransactionDraft) throws -> Transaction {
        if draft.type?.isBalanceAdjustment == true { throw RepositoryError.adjustmentOnlyViaAccount }
        try checkDraft(draft)
        let t = now()
        let tx = Transaction(
            id: UUID(), type: draft.type, amountSen: draft.amountSen, occurredAt: draft.occurredAt,
            accountID: draft.accountID, destinationAccountID: draft.destinationAccountID,
            categoryID: draft.categoryID, merchant: clean(draft.merchant), note: clean(draft.note),
            source: draft.source, status: .confirmed, paymentMethod: draft.paymentMethod,
            providerReference: clean(draft.providerReference),
            linkedTransactionID: draft.linkedTransactionID, createdAt: t, updatedAt: t)
        context.insert(TransactionModel(tx))
        try commit()
        return tx
    }

    /// Logs an automated capture after duplicate checking, then pairs notification transfer legs.
    @discardableResult
    func addCapturedTransaction(_ draft: TransactionDraft, rawText: String? = nil) throws -> Transaction {
        switch DuplicateMatcher.match(draft, against: try transactions()) {
        case .none:
            break
        case .exactReference(let existing):
            if existing.status == .needsReview { return existing }
            return try addReviewItem(from: draft, reason: "Repeated provider reference", rawText: rawText)
        case .possible(let existing):
            if existing.status == .needsReview { return existing }
            return try addReviewItem(from: draft, reason: "Possible duplicate", rawText: rawText)
        }

        guard draft.source == .notification else { return try addTransaction(draft) }
        switch TransferMatcher.match(draft, against: try transactions()) {
        case .none:
            return try addTransaction(draft)
        case .ambiguous:
            return try addReviewItem(from: draft, reason: "Ambiguous internal transfer match", rawText: rawText)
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
                source: .notification, paymentMethod: .bankTransfer,
                providerReference: outgoing ? draft.providerReference : existing.providerReference)
            try checkDraft(transfer, editing: existing.id)
            model.typeRaw = TransactionType.transfer.rawValue
            model.occurredAt = transfer.occurredAt
            model.accountID = sourceID
            model.destinationAccountID = destinationID
            model.categoryID = nil
            model.merchant = transfer.merchant
            model.paymentMethodRaw = PaymentMethod.bankTransfer.rawValue
            model.providerReference = clean(transfer.providerReference)
            model.updatedAt = now()
            try commit()
            return model.value
        }
    }

    /// Saving an edit confirms the transaction.
    func updateTransaction(id: UUID, _ draft: TransactionDraft) throws {
        guard let model = try transactionModel(id) else { throw RepositoryError.notFound }
        if model.typeRaw == TransactionType.balanceIncrease.rawValue ||
            model.typeRaw == TransactionType.balanceDecrease.rawValue ||
            draft.type?.isBalanceAdjustment == true {
            throw RepositoryError.adjustmentOnlyViaAccount
        }
        try checkDraft(draft, editing: id)
        model.typeRaw = draft.type?.rawValue
        model.amountSen = draft.amountSen
        model.occurredAt = draft.occurredAt
        model.accountID = draft.accountID
        model.destinationAccountID = draft.destinationAccountID
        model.categoryID = draft.categoryID
        model.merchant = clean(draft.merchant)
        model.note = clean(draft.note)
        model.providerReference = clean(draft.providerReference)
        model.linkedTransactionID = draft.linkedTransactionID
        model.paymentMethodRaw = draft.paymentMethod?.rawValue
        model.statusRaw = TransactionStatus.confirmed.rawValue
        model.reviewReason = nil
        model.updatedAt = now()
        try commit()
    }

    func deleteTransaction(id: UUID) throws {
        guard let model = try transactionModel(id) else { throw RepositoryError.notFound }
        if try allTransactionModels().contains(where: { $0.linkedTransactionID == id }) {
            throw RepositoryError.hasLinkedRefunds
        }
        context.delete(model)
        try commit()
    }

    // MARK: Review Items

    /// Create an incomplete transaction for the review inbox. Bypasses draft validation because
    /// review items are intentionally incomplete (no type, amount, etc.).
    @discardableResult
    func addReviewItem(accountID: UUID, source: TransactionSource, reason: String, rawText: String? = nil) throws -> Transaction {
        guard try accountModel(accountID) != nil else { throw RepositoryError.missingReference }
        let t = now()
        let tx = Transaction(
            id: UUID(), type: nil, amountSen: nil, occurredAt: t,
            accountID: accountID, destinationAccountID: nil, categoryID: nil,
            merchant: nil, note: nil, source: source, status: .needsReview, paymentMethod: nil,
            rawNotificationText: rawText,
            reviewReason: reason, createdAt: t, updatedAt: t)
        context.insert(TransactionModel(tx))
        try commit()
        return tx
    }

    private func addReviewItem(from draft: TransactionDraft, reason: String, rawText: String?) throws -> Transaction {
        try checkDraft(draft)
        let t = now()
        let tx = Transaction(
            id: UUID(), type: draft.type, amountSen: draft.amountSen, occurredAt: draft.occurredAt,
            accountID: draft.accountID, destinationAccountID: draft.destinationAccountID,
            categoryID: draft.categoryID, merchant: clean(draft.merchant), note: clean(draft.note),
            source: draft.source, status: .needsReview, paymentMethod: draft.paymentMethod,
            rawNotificationText: rawText, reviewReason: reason,
            providerReference: clean(draft.providerReference), linkedTransactionID: draft.linkedTransactionID,
            createdAt: t, updatedAt: t)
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

    private func checkDraft(_ draft: TransactionDraft, editing id: UUID? = nil) throws {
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

    private func validName(_ name: String, existing: [String]) throws -> String {
        switch NameRules.validate(name, existing: existing) {
        case .success(let n): return n
        case .failure(let e): throw RepositoryError.invalidName(e)
        }
    }

    private func clean(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    private func commit() throws {
        do { try context.save() } catch {
            context.rollback()
            throw error
        }
    }

    private func accountModels() throws -> [AccountModel] { try context.fetch(FetchDescriptor<AccountModel>()) }
    private func categoryModels() throws -> [CategoryModel] { try context.fetch(FetchDescriptor<CategoryModel>()) }
    private func allTransactionModels() throws -> [TransactionModel] {
        try context.fetch(FetchDescriptor<TransactionModel>(sortBy: [SortDescriptor(\.createdAt)]))
    }
    private func accountModel(_ id: UUID) throws -> AccountModel? { try accountModels().first { $0.id == id } }
    private func categoryModel(_ id: UUID) throws -> CategoryModel? { try categoryModels().first { $0.id == id } }
    private func transactionModel(_ id: UUID) throws -> TransactionModel? { try allTransactionModels().first { $0.id == id } }
}
