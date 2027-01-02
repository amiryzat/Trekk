import Foundation
import SwiftData

/// What sync needs from the store. Nothing here touches the network.
///
/// While an account is linked, every save also queues the records it changed (`SyncChangeModel`), in the same save.
/// Logging out keeps the link, so edits made meanwhile still go up at the next login.
extension Repository {
    static let userKey = "trekk.sync.userID"
    static let emailKey = "trekk.sync.email"
    static let deviceKey = "trekk.sync.deviceID"
    static let cursorKey = "trekk.sync.cursors"
    static let settingsKey = "trekk.sync.settings"
    private static let alertText = "raw_notification_text"
    static let moneySettings = ["trekk.cashBufferSen", "trekk.essentialMonthlySen", "trekk.repaymentBudgetSen"]

    /// Set by SyncEngine: something is waiting to be uploaded.
    static var onQueuedChange: (() -> Void)?
    /// Just before every save: the pages hold their figures until the change can be seen (`PaymentChange`).
    static var willSave: ((ModelContext) -> Void)?

    static var syncModels: [any SyncModel.Type] {
        [AccountModel.self, CategoryModel.self, PayLaterAccountModel.self, PayLaterPurchaseModel.self, SubscriptionModel.self,
         RecurringTransactionModel.self, BudgetModel.self, SavingsGoalModel.self, TransactionModel.self, ProfileModel.self, ItemModel.self]
    }

    /// The account this phone's data belongs to, also while logged out.
    var linkedUserID: String? { defaults.string(forKey: Self.userKey) }
    var linkedEmail: String? {
        get { defaults.string(forKey: Self.emailKey) }
        set { defaults.set(newValue, forKey: Self.emailKey) }
    }

    var deviceID: String {
        if let id = device.string(forKey: Self.deviceKey) { return id }
        let id = UUID().uuidString
        device.set(id, forKey: Self.deviceKey)
        return id
    }

    /// Last server time seen per table, as the server wrote it.
    var syncCursors: [String: String] {
        get { defaults.dictionary(forKey: Self.cursorKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Self.cursorKey) }
    }

    // MARK: Queue

    /// Called by `commit()` before saving. Returns true when something was queued.
    func queueChangesForSync() throws -> Bool {
        guard linkedUserID != nil else { return false }
        let deleted = context.deletedModelsArray.compactMap { $0 as? any SyncModel }
        let inserted = context.insertedModelsArray.compactMap { $0 as? any SyncModel }
        let changed = context.changedModelsArray.compactMap { $0 as? any SyncModel }
        guard !(deleted.isEmpty && inserted.isEmpty && changed.isEmpty) else { return false }
        let gone = Set(deleted.map { key($0) })
        let stamp = now()
        var queue = try queuedChanges()
        for model in inserted where !gone.contains(key(model)) {
            // A new record's edit time is its own, so phones agree on whether anyone has edited it since.
            enqueue(model, deletion: false, at: model.lastEdit.timeIntervalSince1970 > 0 ? model.lastEdit : stamp, &queue)
        }
        // Rows as last saved. An edit counts as newer than the row it changes, even when another phone's clock is ahead:
        // otherwise the cloud drops it.
        let saved = ModelContext(context.container)
        for model in changed where !gone.contains(key(model)) {
            let own = model.lastEdit, last = lastEdit(of: model, in: saved)
            var time = abs(own.timeIntervalSince(stamp)) < 1 ? own : stamp
            if last >= time { time = last + 0.001; setLastEdit(model, time) }
            enqueue(model, deletion: false, at: time, &queue)
        }
        for model in deleted { enqueue(model, deletion: true, at: max(stamp, model.lastEdit + 0.001), &queue) }
        return true
    }

    private func lastEdit<M: SyncModel>(of model: M, in saved: ModelContext) -> Date {
        (saved.model(for: model.persistentModelID) as? M)?.lastEdit ?? model.lastEdit
    }

    private func setLastEdit<M: SyncModel>(_ model: M, _ date: Date) {
        M.fields.first { $0.name == "edited_at" }?.write(model, date.json)
    }

    private func key(_ model: any SyncModel) -> String { SyncChangeModel.key(type(of: model).table, model.id) }

    private func enqueue(_ model: any SyncModel, deletion: Bool, at date: Date, _ queue: inout [String: SyncChangeModel]) {
        if let change = queue[key(model)] {
            change.isDeletion = deletion
            change.editedAt = date
            change.mutationID = UUID()
        } else {
            let change = SyncChangeModel(table: type(of: model).table, recordID: model.id, isDeletion: deletion,
                                         editedAt: date, mutationID: UUID())
            context.insert(change)
            queue[change.key] = change
        }
    }

    func queuedChanges() throws -> [String: SyncChangeModel] {
        Dictionary(try context.fetch(FetchDescriptor<SyncChangeModel>()).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: Linking

    var isEmptyForSync: Bool {
        get throws { try accountModels().isEmpty && allTransactionModels().isEmpty }
    }

    /// Signed out on purpose. The data and what waits to be uploaded stay in their space, behind the login page.
    /// An expired login doesn't set this: Trekk keeps working then.
    var isSignedOut: Bool {
        get { device.bool(forKey: "trekk.signedOut") }
        set { device.set(newValue, forKey: "trekk.signedOut") }
    }

    /// Signed in, but the account has no username yet. Kept, so closing Trekk doesn't skip the question.
    var needsUsername: Bool {
        get { linkedUserID != nil && defaults.bool(forKey: "trekk.username.missing") }
        set { defaults.set(newValue, forKey: "trekk.username.missing") }
    }

    /// More than the starter categories and a name. Also true when the store can't be read.
    var hasRecords: Bool { Self.syncModels.contains { ![.categories, .profiles].contains($0.table) && count($0) != 0 } }

    private func count<M: SyncModel>(_ type: M.Type) -> Int? { try? context.fetchCount(FetchDescriptor<M>()) }

    /// Ties this data to an account and queues all of it. Only for data that belongs to that person.
    func link(userID: String, email: String) throws {
        // A phone with nothing on it yet takes the account's categories instead of adding the starter ones.
        if try isEmptyForSync, linkedUserID == nil, try budgetModels().isEmpty {
            defaults.set(true, forKey: "trekk.sync.starterOnly")
        }
        for model in try allTransactionModels() where model.loggedBy == nil {
            if [TransactionSource.notification.rawValue, TransactionSource.wallet.rawValue].contains(model.sourceRaw) {
                model.loggedBy = deviceID
            }
        }
        for change in try queuedChanges().values { context.delete(change) }
        try context.save()
        var queue: [String: SyncChangeModel] = [:]
        for type in Self.syncModels { try queueAll(type, &queue) }
        try context.save()
        syncCursors = [:]
        defaults.removeObject(forKey: Self.settingsKey)
        defaults.set(userID, forKey: Self.userKey)
        defaults.set(email, forKey: Self.emailKey)
    }

    private func queueAll<M: SyncModel>(_ type: M.Type, _ queue: inout [String: SyncChangeModel]) throws {
        for model in try context.fetch(FetchDescriptor<M>()) { enqueue(model, deletion: false, at: model.lastEdit, &queue) }
    }

    /// Keeps everything on the phone but forgets the account, so it can be linked to any account later.
    func unlink() throws {
        for change in try queuedChanges().values { context.delete(change) }
        try context.save()
        for key in [Self.userKey, Self.emailKey, Self.cursorKey, Self.settingsKey, "trekk.sync.starterOnly"] {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: Data recorded before signing in

    /// Copies everything from `guest` into this account, then empties it there. Ids stay, so stopping halfway and doing
    /// it again adds nothing twice. Fails without changing anything.
    func takeOver(_ guest: Repository) throws {
        let known = Set(try transactions().map(\.id))
        do {
            for type in Self.syncModels { try copy(type, from: guest) }
            try commit()
        } catch { context.rollback(); throw error }
        // These categories are the user's now, not starter ones to replace with the account's.
        defaults.removeObject(forKey: "trekk.sync.starterOnly")
        for name in Self.moneySettings where defaults.object(forKey: name) == nil {
            if let value = guest.defaults.object(forKey: name) { defaults.set(value, forKey: name) }
        }
        // A starter category deleted there doesn't come back here.
        for key in [Self.seededKey, Self.subscriptionsKey] where guest.defaults.bool(forKey: key) { defaults.set(true, forKey: key) }
        try? guest.empty()
        try? reconcile(newTransactions: Set(try transactions().map(\.id)).subtracting(known))
    }

    private func copy<M: SyncModel>(_ type: M.Type, from guest: Repository) throws {
        let known = Set(try context.fetch(FetchDescriptor<M>()).map(\.id))
        for old in try guest.context.fetch(FetchDescriptor<M>()) where !known.contains(old.id) {
            let new = type.blank(old.id)
            context.insert(new)
            for field in type.fields { field.write(new, field.read(old)) }
            if let new = new as? TransactionModel, new.loggedBy == nil,
               [TransactionSource.notification.rawValue, TransactionSource.wallet.rawValue].contains(new.sourceRaw) { new.loggedBy = deviceID }
        }
    }

    private func empty() throws {
        for type in Self.syncModels { try eraseAll(type) }
        try context.save()
        let drafts = defaults.dictionaryRepresentation().keys.filter { key in FormDraft.prefixes.contains { key.hasPrefix($0) } }
        for key in Self.moneySettings + drafts { defaults.removeObject(forKey: key) }
        try restoreStarterCategories()
    }

    private func eraseAll<M: SyncModel>(_ type: M.Type) throws {
        for model in try context.fetch(FetchDescriptor<M>()) { context.delete(model) }
    }

    // MARK: Upload

    struct Outgoing {
        var table: SyncTable
        var rows: [SyncRow] = []
        var deletions: [SyncRow] = []
        /// What was sent. A record edited again during the upload stays queued.
        var sent: [String: UUID] = [:]
        var isEmpty: Bool { rows.isEmpty && deletions.isEmpty }
    }

    /// Queued records by table: new and changed ones parents first, then deletions children first.
    func outgoing(skipping stuck: Set<String> = []) throws -> [Outgoing] {
        let queue = try queuedChanges().values.filter { !stuck.contains($0.key) }
        guard !queue.isEmpty else { return [] }
        var saves: [Outgoing] = []
        var deletions: [Outgoing] = []
        for type in Self.syncModels {
            let mine = queue.filter { $0.table == type.table.rawValue }.sorted { $0.key < $1.key }
            guard !mine.isEmpty else { continue }
            let rows = try rows(type, mine.filter { !$0.isDeletion })
            if !rows.isEmpty { saves.append(rows) }
            let gone = mine.filter(\.isDeletion)
            if !gone.isEmpty {
                deletions.insert(Outgoing(table: type.table, deletions: gone.map(stamp),
                                          sent: Dictionary(uniqueKeysWithValues: gone.map { ($0.key, $0.mutationID) })), at: 0)
            }
        }
        return saves + deletions
    }

    private func stamp(_ change: SyncChangeModel) -> SyncRow {
        ["id": change.recordID.json, "edited_at": change.editedAt.json, "mutation_id": change.mutationID.json]
    }

    private func rows<M: SyncModel>(_ type: M.Type, _ changes: [SyncChangeModel]) throws -> Outgoing {
        let models = Dictionary(try context.fetch(FetchDescriptor<M>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var result = Outgoing(table: type.table)
        for change in changes {
            guard let model = models[change.recordID] else { continue }
            var row = SyncRow()
            for field in type.fields { row[field.name] = field.read(model) }
            // The words of a bank alert leave the phone only while another phone may need them to match a payment.
            if (model as? TransactionModel)?.statusRaw == TransactionStatus.confirmed.rawValue { row[Self.alertText] = .null }
            row.merge(stamp(change)) { _, new in new }
            row["deleted_at"] = .null
            result.rows.append(row)
            result.sent[change.key] = change.mutationID
        }
        return result
    }

    func markUploaded(_ sent: [String: UUID]) throws {
        for (key, change) in try queuedChanges() where sent[key] == change.mutationID { context.delete(change) }
        try context.save()
    }

    // MARK: Download

    struct Applied {
        /// Transactions that were not on this phone before.
        var newTransactions: Set<UUID> = []
        /// An account or category was deleted elsewhere but is still used here. Fetch again before deciding.
        var heldDeletions = false
    }

    /// Applies rows from the cloud, newest edit first choice. Rows this phone changed later are left for the upload.
    func applyRemote(_ remote: [SyncTable: [SyncRow]], keepingUsed: Bool) throws -> Applied {
        var applied = Applied()
        var queue = try queuedChanges()
        if defaults.bool(forKey: "trekk.sync.starterOnly") {
            if remote[.categories]?.isEmpty == false { defaults.removeObject(forKey: Self.laterStartersKey) }
            // First data of this account on this phone. It wins over the starter categories and over a name typed before
            // the login. A category made or used here meanwhile stays, and `reconcile` joins it with one of the same name.
            for model in try remote[.categories]?.isEmpty == false ? categoryModels() : []
            where Self.defaultCategoryNames.contains(model.name) {
                guard try !isUsed(model.id, table: .categories) else { continue }
                queue.removeValue(forKey: key(model)).map(context.delete)
                context.delete(model)
            }
        }
        if defaults.bool(forKey: "trekk.sync.starterOnly"), remote[.profiles]?.isEmpty == false {
            for model in try context.fetch(FetchDescriptor<ProfileModel>()) {
                queue.removeValue(forKey: key(model)).map(context.delete)
                context.delete(model)
            }
        }
        for type in Self.syncModels where type.table != .accounts && type.table != .categories {
            try apply(type, remote[type.table] ?? [], &queue, &applied, keepingUsed: keepingUsed)
        }
        for type in [AccountModel.self, CategoryModel.self] as [any SyncModel.Type] {
            try apply(type, remote[type.table] ?? [], &queue, &applied, keepingUsed: keepingUsed)
        }
        Self.willSave?(context)
        do { try context.save() } catch { context.rollback(); throw error }
        defaults.removeObject(forKey: "trekk.sync.starterOnly")
        try applySettings(remote[.moneySettings] ?? [])
        return applied
    }

    private func apply<M: SyncModel>(_ type: M.Type, _ rows: [SyncRow], _ queue: inout [String: SyncChangeModel],
                                     _ applied: inout Applied, keepingUsed: Bool) throws {
        guard !rows.isEmpty else { return }
        var models = Dictionary(try context.fetch(FetchDescriptor<M>()).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for row in rows {
            guard let id = row["id"].flatMap(UUID.init(json:)), let edited = row["edited_at"].flatMap(Date.init(json:)) else { continue }
            let change = queue[SyncChangeModel.key(type.table, id)]
            if let change, change.editedAt >= edited { continue }
            if row["deleted_at"] ?? .null != .null {
                guard let model = models[id] else { continue }
                if type.table == .accounts || type.table == .categories, try isUsed(id, table: type.table) {
                    if keepingUsed { enqueue(model, deletion: false, at: now(), &queue) } else { applied.heldDeletions = true }
                    continue
                }
                context.delete(model)
                models[id] = nil
            } else {
                let model: M
                if let existing = models[id] { model = existing } else {
                    model = type.blank(id)
                    context.insert(model)
                    models[id] = model
                    if type.table == .transactions { applied.newTransactions.insert(id) }
                }
                for field in type.fields {
                    guard let value = row[field.name], field.name != Self.alertText || value != .null else { continue }
                    field.write(model, value)
                }
            }
            if let change {
                context.delete(change)
                queue[change.key] = nil
            }
        }
    }

    private func isUsed(_ id: UUID, table: SyncTable) throws -> Bool {
        if table == .categories {
            return try allTransactionModels().contains { $0.categoryID == id } || recurringModels().contains { $0.categoryID == id }
                || subscriptionModels().contains { $0.categoryID == id } || budgetModels().contains { $0.categoryID == id }
                || payLaterPurchaseModels().contains { $0.categoryID == id }
        }
        return try allTransactionModels().contains { $0.accountID == id || $0.destinationAccountID == id }
            || recurringModels().contains { $0.accountID == id } || subscriptionModels().contains { $0.accountID == id }
            || payLaterPurchaseModels().contains { $0.accountID == id || $0.downPaymentAccountID == id || $0.paidFromAccountID == id }
    }

    // MARK: Money settings
    // They live in UserDefaults (@AppStorage), so a change is found by comparing with the value last synced.

    private var syncedSettings: [String: Int] {
        get { defaults.dictionary(forKey: Self.settingsKey) as? [String: Int] ?? [:] }
        set { defaults.set(newValue, forKey: Self.settingsKey) }
    }

    private func applySettings(_ rows: [SyncRow]) throws {
        for row in rows {
            guard case .string(let name)? = row["setting"], Self.moneySettings.contains(name),
                  case .int(let value)? = row["value_sen"] else { continue }
            let known = syncedSettings[name]
            // Changed here since the last sync: keep it and upload it.
            if let known, defaults.integer(forKey: name) != known { continue }
            if defaults.integer(forKey: name) != value { defaults.set(value, forKey: name) }
            syncedSettings[name] = value
        }
    }

    func changedSettings() -> [SyncRow] {
        Self.moneySettings.compactMap { name in
            let value = defaults.integer(forKey: name)
            guard defaults.object(forKey: name) != nil, syncedSettings[name] != value else { return nil }
            return ["id": UUID(stable: "setting|\(name)").json, "setting": name.json, "value_sen": value.json,
                    "edited_at": now().json, "mutation_id": UUID().json, "deleted_at": .null]
        }
    }

    func markUploaded(settings rows: [SyncRow]) {
        for row in rows {
            if case .string(let name)? = row["setting"], case .int(let value)? = row["value_sen"] { syncedSettings[name] = value }
        }
    }

    // MARK: Tidying after a merge
    // Every rule picks the same survivor on every phone, so phones that merge at the same time agree.

    func reconcile(newTransactions: Set<UUID>) throws {
        try mergeDuplicateCategories(resolvingBudgets: true)
        try mergeDuplicateAccounts()
        for group in Dictionary(grouping: try budgetModels(), by: \.categoryID).values where group.count > 1 {
            let keep = group.max { ($0.updatedAt, $0.id.uuidString) < ($1.updatedAt, $1.id.uuidString) }
            for extra in group where extra.id != keep?.id { context.delete(extra) }
        }
        var goalNames = Set<String>()
        for goal in try goalModels().sorted(by: { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) })
        where !goalNames.insert(goal.name.lowercased()).inserted {
            var index = 2
            while goalNames.contains("\(goal.name) \(index)".lowercased()) { index += 1 }
            goal.name = "\(goal.name) \(index)"
            goal.updatedAt = now()
            goalNames.insert(goal.name.lowercased())
        }
        if context.hasChanges { try commit() }
        if !newTransactions.isEmpty {
            try resolveCrossPhone(newTransactions)
            try pairOwnTransfers()
            try settleFuelHolds()
            try combinePlanPayments()
            _ = try? matchPaybacks()  // tried again after the next one
        }
        try tidyNames()
    }

    /// The same bank added on two phones is one account. The older one stays, with its opening balance.
    private func mergeDuplicateAccounts() throws {
        let groups = Dictionary(grouping: try accountModels()) { $0.name.lowercased() }.values.filter { $0.count > 1 }
        for group in groups {
            let sorted = group.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
            let keep = sorted[0]
            for extra in sorted.dropFirst() {
                let transactions = try allTransactionModels()
                let joins = transactions.contains {
                    Set([$0.accountID, $0.destinationAccountID]) == Set([keep.id, extra.id])
                }
                guard extra.providerRaw == keep.providerRaw, !joins else {
                    extra.name = try uniqueAccountName(extra.name)
                    extra.updatedAt = now()
                    continue
                }
                let stamp = now()
                for t in transactions where t.accountID == extra.id || t.destinationAccountID == extra.id {
                    if t.accountID == extra.id { t.accountID = keep.id }
                    if t.destinationAccountID == extra.id { t.destinationAccountID = keep.id }
                    t.updatedAt = stamp
                }
                for item in try recurringModels() where item.accountID == extra.id { item.accountID = keep.id; item.updatedAt = stamp }
                for item in try subscriptionModels() where item.accountID == extra.id { item.accountID = keep.id }
                try replaceReferences([extra.id: keep.id])
                for plan in try payLaterPurchaseModels() {
                    let before = [plan.accountID, plan.downPaymentAccountID, plan.paidFromAccountID]
                    guard before.contains(extra.id) else { continue }
                    if plan.accountID == extra.id { plan.accountID = keep.id }
                    if plan.downPaymentAccountID == extra.id { plan.downPaymentAccountID = keep.id }
                    if plan.paidFromAccountID == extra.id { plan.paidFromAccountID = keep.id }
                    plan.updatedAt = stamp
                }
                if let profile = try payLaterAccountModel(extra.id) {
                    if try payLaterAccountModel(keep.id) == nil {
                        var value = profile.value
                        value.id = keep.id
                        context.insert(PayLaterAccountModel(value))
                    }
                    context.delete(profile)
                }
                context.delete(extra)
            }
        }
    }

    private func resolveCrossPhone(_ arrived: Set<UUID>) throws {
        let all = try transactions()
        let result = CrossPhone.resolve(incoming: all.filter { arrived.contains($0.id) },
                                        existing: all.filter { !arrived.contains($0.id) })
        guard result != CrossPhone.Result() else { return }
        for id in result.discard {
            guard let model = try transactionModel(id) else { continue }
            model.statusRaw = TransactionStatus.discarded.rawValue
            model.reviewReason = CrossPhone.duplicateReason
            model.updatedAt = now()
        }
        for id in result.review {
            guard let model = try transactionModel(id) else { continue }
            model.statusRaw = TransactionStatus.needsReview.rawValue
            model.reviewReason = CrossPhone.possibleReason
            model.updatedAt = now()
        }
        for pair in result.pairs {
            guard let keep = try transactionModel(pair.keep), let remove = try transactionModel(pair.remove) else { continue }
            keep.typeRaw = TransactionType.transfer.rawValue
            keep.occurredAt = pair.outgoing.occurredAt
            keep.accountID = pair.outgoing.accountID
            keep.destinationAccountID = pair.incoming.accountID
            keep.take(nil)
            keep.categoryIsAutomatic = nil
            try takeName(of: pair.outgoing, for: keep)
            keep.paymentMethodRaw = PaymentMethod.bankTransfer.rawValue
            keep.updatedAt = now()
            context.delete(remove)
        }
        try commit()
    }
}
