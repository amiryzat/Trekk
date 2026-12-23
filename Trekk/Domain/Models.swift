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
}

struct Category: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var symbolName: String = "tag"
    var colorHex: Int = 0xE8742E
    var createdAt: Date
    var updatedAt: Date
}

struct Budget: Identifiable, Equatable, Sendable {
    var id: UUID
    var categoryID: UUID?
    var limitSen: Int
    var createdAt: Date
    var updatedAt: Date
}

struct SavingsGoal: Identifiable, Equatable, Sendable {
    var id: UUID
    var name: String
    var targetSen: Int
    var savedSen: Int
    var createdAt: Date
    var updatedAt: Date
}

struct RecurringTransaction: Identifiable, Equatable, Sendable {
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
}

extension Transaction {
    func rowTitle(categoryName: String?) -> String {
        if type?.isBalanceAdjustment == true { return "Balance adjustment" }
        let fallback = [merchant, categoryName].compactMap { text -> String? in
            guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            return trimmed
        }.first ?? type?.rawValue.capitalized ?? "Transaction"
        guard let note = note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else { return fallback }
        return "\(note) - \(fallback)"
    }
}

/// Output of any capture source (Phase 1: the manual form). Fields may be missing.
struct TransactionDraft: Equatable, Sendable {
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
}
