import Foundation
import SwiftData

// How each stored record maps to its row in Supabase. One list of fields per record drives both directions.

/// Raw value = table name. Declared parents first, so a row never reaches the cloud before what it refers to.
enum SyncTable: String, CaseIterable, Sendable {
    case accounts, categories
    case payLaterAccounts = "pay_later_accounts"
    case payLaterPurchases = "pay_later_purchases"
    case subscriptions
    case recurringItems = "recurring_items"
    case budgets
    case savingsGoals = "savings_goals"
    case transactions, profiles, items
    case moneySettings = "money_settings"
}

typealias SyncRow = [String: JSON]

enum JSON: Hashable, Codable, Sendable {
    case null, bool(Bool), int(Int), double(Double), string(String), array([JSON]), object([String: JSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else if let v = try? c.decode(Double.self) { self = .double(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSON].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSON].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }
}

/// Microseconds, like Postgres. Balances compare recording times, so nothing coarser is safe.
enum SyncTime {
    static func string(_ date: Date) -> String {
        let micro = Int((date.timeIntervalSince1970 * 1_000_000).rounded())
        let second = micro.quotientAndRemainder(dividingBy: 1_000_000)
        let whole = second.remainder < 0 ? second.quotient - 1 : second.quotient
        let fraction = second.remainder < 0 ? second.remainder + 1_000_000 : second.remainder
        let base = Date(timeIntervalSince1970: TimeInterval(whole)).formatted(.iso8601)  // "2026-12-20T11:56:08Z"
        return base.dropLast() + "." + String(format: "%06d", fraction) + "Z"
    }

    /// Reads the same form and Postgres's own ("…08.54+00:00"). Both are UTC.
    static func date(_ text: String) -> Date? {
        guard let whole = try? Date(text.prefix(19) + "Z", strategy: .iso8601) else { return nil }
        let rest = text.dropFirst(19)
        guard rest.first == "." else { return whole }
        let digits = rest.dropFirst().prefix { $0.isNumber }
        return whole + (Double("0." + digits) ?? 0)
    }
}

protocol SyncValue {
    var json: JSON { get }
    init?(json: JSON)
}

extension String: SyncValue {
    var json: JSON { .string(self) }
    init?(json: JSON) { guard case .string(let v) = json else { return nil }; self = v }
}
extension Int: SyncValue {
    var json: JSON { .int(self) }
    init?(json: JSON) { guard case .int(let v) = json else { return nil }; self = v }
}
extension Bool: SyncValue {
    var json: JSON { .bool(self) }
    init?(json: JSON) { guard case .bool(let v) = json else { return nil }; self = v }
}
extension Date: SyncValue {
    var json: JSON { .string(SyncTime.string(self)) }
    init?(json: JSON) { guard case .string(let v) = json, let date = SyncTime.date(v) else { return nil }; self = date }
}
extension UUID: SyncValue {
    var json: JSON { .string(uuidString.lowercased()) }
    init?(json: JSON) { guard case .string(let v) = json, let id = UUID(uuidString: v) else { return nil }; self = id }
}
extension Data: SyncValue {
    var json: JSON { .string(base64EncodedString()) }
    init?(json: JSON) { guard case .string(let v) = json, let data = Data(base64Encoded: v) else { return nil }; self = data }
}
extension Array: SyncValue where Element: SyncValue {
    var json: JSON { .array(map(\.json)) }
    init?(json: JSON) { guard case .array(let v) = json else { return nil }; self = v.compactMap(Element.init(json:)) }
}
extension Optional: SyncValue where Wrapped: SyncValue {
    var json: JSON { self?.json ?? .null }
    init?(json: JSON) {
        if json == .null { self = .none; return }
        guard let value = Wrapped(json: json) else { return nil }
        self = .some(value)
    }
}

struct SyncField<Model> {
    let name: String
    let read: (Model) -> JSON
    let write: (Model, JSON) -> Void

    init<Value: SyncValue>(_ name: String, _ path: ReferenceWritableKeyPath<Model, Value>) {
        self.name = name
        read = { $0[keyPath: path].json }
        // Values this version can't read are left as they are. Equal ones aren't touched, so screens don't redraw.
        write = { model, json in
            guard let value = Value(json: json), value.json != model[keyPath: path].json else { return }
            model[keyPath: path] = value
        }
    }

    /// Data that already holds JSON, stored as JSON rather than as text.
    init(jsonData name: String, _ path: ReferenceWritableKeyPath<Model, Data>) {
        func decoded(_ data: Data) -> JSON { (try? JSONDecoder().decode(JSON.self, from: data)) ?? .array([]) }
        self.name = name
        read = { decoded($0[keyPath: path]) }
        write = { model, json in
            guard json != decoded(model[keyPath: path]), let data = try? JSONEncoder().encode(json) else { return }
            model[keyPath: path] = data
        }
    }

    /// The same for a column that can be empty.
    init(jsonData name: String, _ path: ReferenceWritableKeyPath<Model, Data?>) {
        func decoded(_ data: Data?) -> JSON { data.flatMap { try? JSONDecoder().decode(JSON.self, from: $0) } ?? .null }
        self.name = name
        read = { decoded($0[keyPath: path]) }
        write = { model, json in
            guard json != decoded(model[keyPath: path]) else { return }
            model[keyPath: path] = json == .null ? nil : try? JSONEncoder().encode(json)
        }
    }
}

protocol SyncModel: PersistentModel where ID == UUID {
    var id: UUID { get }
    static var table: SyncTable { get }
    @MainActor static var fields: [SyncField<Self>] { get }
    static func blank(_ id: UUID) -> Self
    /// When it last changed, for records that existed before signing in. Unknown sorts before anything in the cloud.
    var lastEdit: Date { get }
}

/// One record waiting to be uploaded, saved together with the change itself.
@Model final class SyncChangeModel {
    @Attribute(.unique) var key: String
    var table: String
    var recordID: UUID
    var isDeletion: Bool
    var editedAt: Date
    var mutationID: UUID

    init(table: SyncTable, recordID: UUID, isDeletion: Bool, editedAt: Date, mutationID: UUID) {
        key = Self.key(table, recordID)
        self.table = table.rawValue
        self.recordID = recordID
        self.isDeletion = isDeletion
        self.editedAt = editedAt
        self.mutationID = mutationID
    }

    static func key(_ table: SyncTable, _ id: UUID) -> String { "\(table.rawValue):\(id.uuidString)" }
}

private let epoch = Date(timeIntervalSince1970: 0)

extension AccountModel: SyncModel {
    static var table: SyncTable { .accounts }
    var lastEdit: Date { updatedAt }
    static func blank(_ id: UUID) -> AccountModel {
        AccountModel(Account(id: id, name: "", provider: .other, startingBalanceSen: 0, createdAt: epoch, updatedAt: epoch))
    }
    @MainActor static let fields: [SyncField<AccountModel>] = [
        .init("name", \.name), .init("provider", \.providerRaw), .init("starting_balance_sen", \.startingBalanceSen),
        .init("balance_baseline_at", \.balanceBaselineAt), .init("created_at", \.createdAt), .init("edited_at", \.updatedAt),
        .init(jsonData: "extra", \.extraData),
    ]
}

extension CategoryModel: SyncModel {
    static var table: SyncTable { .categories }
    var lastEdit: Date { updatedAt }
    static func blank(_ id: UUID) -> CategoryModel {
        CategoryModel(Category(id: id, name: "", createdAt: epoch, updatedAt: epoch))
    }
    @MainActor static let fields: [SyncField<CategoryModel>] = [
        .init("name", \.name), .init("symbol_name", \.symbolName), .init("color_hex", \.colorHex),
        .init("created_at", \.createdAt), .init("edited_at", \.updatedAt),
        .init(jsonData: "extra", \.extraData),
    ]
}

extension BudgetModel: SyncModel {
    static var table: SyncTable { .budgets }
    var lastEdit: Date { updatedAt }
    static func blank(_ id: UUID) -> BudgetModel {
        BudgetModel(Budget(id: id, limitSen: 0, createdAt: epoch, updatedAt: epoch))
    }
    @MainActor static let fields: [SyncField<BudgetModel>] = [
        .init("category_id", \.categoryID), .init("limit_sen", \.limitSen),
        .init("created_at", \.createdAt), .init("edited_at", \.updatedAt),
        .init(jsonData: "extra", \.extraData),
    ]
}

extension SavingsGoalModel: SyncModel {
    static var table: SyncTable { .savingsGoals }
    var lastEdit: Date { updatedAt }
    static func blank(_ id: UUID) -> SavingsGoalModel {
        SavingsGoalModel(SavingsGoal(id: id, name: "", targetSen: 0, savedSen: 0, createdAt: epoch, updatedAt: epoch))
    }
    @MainActor static let fields: [SyncField<SavingsGoalModel>] = [
        .init("name", \.name), .init("target_sen", \.targetSen), .init("saved_sen", \.savedSen),
        .init("created_at", \.createdAt), .init("edited_at", \.updatedAt),
        .init(jsonData: "extra", \.extraData),
    ]
}

extension RecurringTransactionModel: SyncModel {
    static var table: SyncTable { .recurringItems }
    var lastEdit: Date { updatedAt }
    static func blank(_ id: UUID) -> RecurringTransactionModel {
        RecurringTransactionModel(RecurringTransaction(id: id, type: .expense, amountSen: 0, accountID: id, dayOfMonth: 1,
                                                       nextDueDate: .distantFuture, isActive: false, createdAt: epoch, updatedAt: epoch))
    }
    @MainActor static let fields: [SyncField<RecurringTransactionModel>] = [
        .init("type", \.typeRaw), .init("amount_sen", \.amountSen), .init("account_id", \.accountID),
        .init("category_id", \.categoryID), .init("merchant", \.merchant), .init("note", \.note),
        .init("day_of_month", \.dayOfMonth), .init("next_due_date", \.nextDueDate), .init("is_active", \.isActive),
        .init("created_at", \.createdAt), .init("edited_at", \.updatedAt),
        .init(jsonData: "extra", \.extraData),
    ]
}

extension SubscriptionModel: SyncModel {
    static var table: SyncTable { .subscriptions }
    var lastEdit: Date { epoch }
    static func blank(_ id: UUID) -> SubscriptionModel {
        SubscriptionModel(Subscription(id: id, name: "", amountSen: 0, cycle: .monthly, nextBillingDate: .distantFuture))
    }
    @MainActor static let fields: [SyncField<SubscriptionModel>] = [
        .init("name", \.name), .init("amount_sen", \.amountSen), .init("logo", \.logo), .init("cycle", \.cycleRaw),
        .init("next_billing_date", \.nextBillingDate), .init("billing_day", \.billingDay),
        .init("shows_in_bills", \.showsInBills), .init("payment", \.paymentRaw), .init("account_id", \.accountID),
        .init("payment_method", \.paymentMethodRaw), .init("category_id", \.categoryID),
        .init("latest_payment_id", \.latestPaymentID), .init("reminder_dates", \.reminderDates),
        .init("reopened_dates", \.reopenedDates), .init(jsonData: "extra", \.extraData),
    ]
}

extension ProfileModel: SyncModel {
    static var table: SyncTable { .profiles }
    var lastEdit: Date { updatedAt }
    static func blank(_ id: UUID) -> ProfileModel { ProfileModel(id: id, createdAt: epoch) }
    @MainActor static let fields: [SyncField<ProfileModel>] = [
        .init("username", \.username), .init("picture", \.picture),
        .init("created_at", \.createdAt), .init("edited_at", \.updatedAt),
    ]
}

extension ItemModel: SyncModel {
    static var table: SyncTable { .items }
    var lastEdit: Date { updatedAt }
    static func blank(_ id: UUID) -> ItemModel { ItemModel(id: id, kind: "", data: Data(), createdAt: epoch) }
    @MainActor static let fields: [SyncField<ItemModel>] = [
        .init("kind", \.kind), .init(jsonData: "data", \.data),
        .init("created_at", \.createdAt), .init("edited_at", \.updatedAt),
    ]
}

extension PayLaterAccountModel: SyncModel {
    static var table: SyncTable { .payLaterAccounts }
    var lastEdit: Date { epoch }
    static func blank(_ id: UUID) -> PayLaterAccountModel {
        PayLaterAccountModel(PayLaterAccount(id: id, provider: .custom, billingDay: 1, dueDay: 10, remindersOn: true, reminderDaysBefore: 3))
    }
    @MainActor static let fields: [SyncField<PayLaterAccountModel>] = [
        .init("provider", \.providerRaw), .init("credit_limit_sen", \.creditLimitSen),
        .init("available_limit_sen", \.availableLimitSen), .init("limits_updated_at", \.limitsUpdatedAt),
        .init("billing_day", \.billingDay), .init("due_day", \.dueDay), .init("reminders_on", \.remindersOn),
        .init("reminder_days_before", \.reminderDaysBefore), .init("is_running_balance", \.isRunningBalance),
        .init("logo", \.logo),
    ]
}

extension PayLaterPurchaseModel: SyncModel {
    static var table: SyncTable { .payLaterPurchases }
    var lastEdit: Date { updatedAt }
    static func blank(_ id: UUID) -> PayLaterPurchaseModel {
        PayLaterPurchaseModel(PayLaterPurchase(id: id, accountID: id, item: "", purchaseDate: epoch, originalPriceSen: 0,
                                               tenure: 1, method: .confirmedTotal, schedule: []))
    }
    @MainActor static let fields: [SyncField<PayLaterPurchaseModel>] = [
        .init("account_id", \.accountID), .init("item", \.item), .init("merchant", \.merchant),
        .init("purchase_date", \.purchaseDate), .init("original_price_sen", \.originalPriceSen),
        .init("discount_sen", \.discountSen), .init("down_payment_sen", \.downPaymentSen),
        .init("down_payment_account_id", \.downPaymentAccountID), .init("tenure", \.tenure), .init("fees_sen", \.feesSen),
        .init("tax_sen", \.taxSen), .init("method", \.methodRaw), .init("rule_id", \.ruleID),
        .init("monthly_rate_basis_points", \.monthlyRateBasisPoints), .init("tax_basis_points", \.taxBasisPoints),
        .init(jsonData: "schedule", \.scheduleData), .init(jsonData: "adjustments", \.adjustmentsData),
        .init("category_id", \.categoryID), .init("expense_transaction_id", \.expenseTransactionID),
        .init("down_payment_transaction_id", \.downPaymentTransactionID), .init("is_charge", \.isCharge),
        .init("charge_mode", \.chargeModeRaw), .init("paid_from_account_id", \.paidFromAccountID),
        .init("paid_before_count", \.paidBeforeCount), .init("tracks_in_bills", \.tracksInBills),
        .init("payment_mode", \.paymentModeRaw), .init("reminder_paid_numbers", \.reminderPaidNumbers),
        .init("auto_processed_through", \.autoProcessedThrough), .init("logo", \.logo), .init(jsonData: "extra", \.extraData),
        .init("created_at", \.createdAt), .init("edited_at", \.updatedAt),
    ]
}

extension TransactionModel: SyncModel {
    static var table: SyncTable { .transactions }
    var lastEdit: Date { updatedAt }
    static func blank(_ id: UUID) -> TransactionModel {
        TransactionModel(Transaction(id: id, source: .manual, status: .discarded, createdAt: epoch, updatedAt: epoch))
    }
    @MainActor static let fields: [SyncField<TransactionModel>] = [
        .init("type", \.typeRaw), .init("amount_sen", \.amountSen), .init("occurred_at", \.occurredAt),
        .init("account_id", \.accountID), .init("destination_account_id", \.destinationAccountID),
        .init("category_id", \.categoryID), .init("merchant", \.merchant), .init("note", \.note),
        .init("source", \.sourceRaw), .init("status", \.statusRaw), .init("payment_method", \.paymentMethodRaw),
        .init("raw_notification_text", \.rawNotificationText), .init("review_reason", \.reviewReason),
        .init("provider_reference", \.providerReference), .init("linked_transaction_id", \.linkedTransactionID),
        .init("csv_metadata", \.csvMetadata), .init("csv_import_key", \.csvImportKey),
        .init("category_is_automatic", \.categoryIsAutomatic), .init("subscription_id", \.subscriptionID),
        .init("subscription_billing_date", \.subscriptionBillingDate),
        .init("previous_subscription_payment_id", \.previousSubscriptionPaymentID),
        .init("automatic_subscription_payment", \.automaticSubscriptionPayment),
        .init("pay_later_purchase_id", \.payLaterPurchaseID), .init("pay_later_instalment", \.payLaterInstalment),
        .init("logged_by", \.loggedBy), .init("created_at", \.createdAt), .init("edited_at", \.updatedAt),
        .init(jsonData: "extra", \.extraData),
    ]
}
