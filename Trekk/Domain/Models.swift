import Foundation

enum TransactionType: String, Codable, CaseIterable, Sendable {
    case expense, income, transfer, refund, balanceIncrease, balanceDecrease

    var isBalanceAdjustment: Bool {
        self == .balanceIncrease || self == .balanceDecrease
    }
}

enum Provider: String, Codable, CaseIterable, Sendable {
    case maybank, gxbank, ryt, tng, bankIslam, aeon, cash, creditCard, paylater, other

    var displayName: String {
        switch self {
        case .maybank: "Maybank"
        case .gxbank: "GXBank"
        case .ryt: "Ryt Bank"
        case .tng: "Touch 'n Go"
        case .bankIslam: "Bank Islam"
        case .aeon: "AEON Bank"
        case .cash: "Cash"
        case .creditCard: "Credit Card"
        case .paylater: "PayLater"
        case .other: "Other"
        }
    }

    var symbolName: String {
        switch self {
        case .cash: "banknote"
        case .creditCard: "creditcard.fill"
        case .paylater: "calendar.badge.clock"
        default: "building.columns"
        }
    }
}

enum TransactionSource: String, Codable, CaseIterable, Sendable {
    case manual, notification, wallet, receipt, screenshot, csv
}

enum TransactionStatus: String, Codable, CaseIterable, Sendable {
    case confirmed, needsReview, discarded
}

enum PaymentMethod: String, Codable, CaseIterable, Sendable {
    case card, qr, bankTransfer, debitCard, mobilePayment, webPayment, voucher

    var displayName: String {
        switch self {
        case .debitCard: "Debit card"
        case .mobilePayment: "Mobile payment"
        case .webPayment: "Web payment"
        case .voucher: "Voucher"
        case .card: "Card"
        case .qr: "QR"
        case .bankTransfer: "Bank transfer"
        }
    }

    /// Its icon everywhere. Android has the same names.
    var symbol: String {
        switch self {
        case .card: "creditcard"
        case .qr: "qrcode"
        case .bankTransfer: "building.columns"
        case .debitCard: "creditcard.fill"
        case .mobilePayment: "iphone"
        case .webPayment: "globe"
        case .voucher: "ticket"
        }
    }
}

struct Account: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var provider: Provider
    var startingBalanceSen: Int
    var createdAt: Date
    var updatedAt: Date
    /// When the balance was last set directly (Change Opening Balance or Adjust Balance). Only transactions
    /// recorded at or after this count towards the balance; earlier ones stay in history but are already part
    /// of the amount the user entered, whatever their date. Nil = count all.
    var balanceBaselineAt: Date? = nil
    var extra = AccountExtra()
}

extension [Account] {
    /// The user's own order; by name until they choose one.
    var inOrder: [Account] {
        sorted { ($0.extra.order ?? .max, $0.name.lowercased(), $0.id.uuidString) < ($1.extra.order ?? .max, $1.name.lowercased(), $1.id.uuidString) }
    }
}

struct Category: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var symbolName: String = "tag"
    var colorHex: Int = 0xE8742E
    var createdAt: Date
    var updatedAt: Date
    var extra = CategoryExtra()
}

struct Budget: Identifiable, Equatable, Sendable {
    var id: UUID
    var categoryID: UUID?
    var limitSen: Int
    var createdAt: Date
    var updatedAt: Date
    var extra = BudgetExtra()
}

struct SavingsGoal: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var targetSen: Int
    var savedSen: Int
    var createdAt: Date
    var updatedAt: Date
    var extra = GoalExtra()
}

struct RecurringTransaction: Identifiable, Codable, Equatable, Sendable {
    var id: UUID
    var type: TransactionType
    var amountSen: Int
    var accountID: UUID
    var categoryID: UUID?
    var merchant: String?
    var note: String?
    var dayOfMonth: Int
    var nextDueDate: Date
    var isActive: Bool
    var createdAt: Date
    var updatedAt: Date
    var extra = RecurringExtra()
}

/// A saved transaction. Optional fields exist so later phases can store incomplete review items;
/// Phase 1 only writes confirmed manual rows.
struct Transaction: Identifiable, Equatable, Sendable {
    var id: UUID
    var type: TransactionType?
    var amountSen: Int?
    var occurredAt: Date?
    var accountID: UUID?
    var destinationAccountID: UUID?
    var categoryID: UUID?
    var merchant: String?
    var note: String?
    var source: TransactionSource
    var status: TransactionStatus
    var paymentMethod: PaymentMethod?
    var rawNotificationText: String?
    var reviewReason: String?
    var providerReference: String?
    var linkedTransactionID: UUID?
    var createdAt: Date
    var updatedAt: Date
    var csvMetadata: String? = nil
    var csvImportKey: String? = nil
    var categoryIsAutomatic: Bool? = nil
    var subscriptionPayment: SubscriptionPaymentLink? = nil
    /// A PayLater repayment made for one plan and, when ticked in Bills, one instalment.
    var payLaterPurchaseID: UUID? = nil
    var payLaterInstalment: Int? = nil
    /// The phone that logged it automatically. Nil for anything typed in or logged before sync existed.
    var loggedBy: String? = nil
    var extra = TransactionExtra()
}

extension Transaction {
    /// What it adds to spending: an expense counts, a refund takes away. Every total goes through here, so a row the
    /// user left out is left out everywhere.
    var spendingSen: Int {
        guard status == .confirmed, extra.leftOut != true, let amountSen else { return 0 }
        if type == .expense, extra.groupID != nil, let personal = extra.personalSen, (0...Money.maxSen).contains(personal) { return personal }
        return type == .expense ? amountSen : type == .refund ? -amountSen : 0
    }

    var cashInSen: Int {
        guard extra.groupID != nil || extra.personID != nil else { return incomeSen }
        return status == .confirmed && accountID != nil && type == .income ? amountSen ?? 0 : 0
    }

    var cashOutSen: Int {
        guard extra.groupID != nil || extra.personID != nil else { return spendingSen }
        return status == .confirmed && accountID != nil && type == .expense ? amountSen ?? 0 : 0
    }

    var incomeSen: Int {
        guard status == .confirmed, extra.leftOut != true, type == .income else { return 0 }
        return amountSen ?? 0
    }
}

extension Transaction {
    /// Only what the user kept: the note and the merchant. The category stands in when there is neither.
    /// Ported to `Transaction.title` in Models.kt; change both.
    func rowTitle(categoryName: String?) -> String {
        if type?.isBalanceAdjustment == true { return "Balance adjustment" }
        func filled(_ texts: [String?]) -> [String] {
            texts.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        let details = filled([note, merchant])
        if !details.isEmpty { return details.joined(separator: " - ") }
        return filled([categoryName]).first ?? type?.rawValue.capitalized ?? "Transaction"
    }
}

/// Output of any capture source (Phase 1: the manual form). Fields may be missing.
struct TransactionDraft: Codable, Equatable, Sendable {
    var type: TransactionType?
    var amountSen: Int?
    var occurredAt: Date?
    var accountID: UUID?
    var destinationAccountID: UUID?
    var categoryID: UUID?
    var merchant: String?
    var note: String?
    var source: TransactionSource = .manual
    var paymentMethod: PaymentMethod?
    var linkedTransactionID: UUID?
    /// Nil keeps what the row already has.
    var extra: TransactionExtra?
}
