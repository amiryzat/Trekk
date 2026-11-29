import Foundation
import SwiftData

// Persistence shapes only. Enums are stored as raw strings so predicates and schema stay simple.
// References between records are plain UUIDs; Repository enforces integrity.

@Model final class AccountModel {
    @Attribute(.unique) var id: UUID
    var name: String
    var providerRaw: String
    var startingBalanceSen: Int = 0
    var createdAt: Date
    var updatedAt: Date

    init(_ a: Account) {
        id = a.id; name = a.name; providerRaw = a.provider.rawValue
        startingBalanceSen = a.startingBalanceSen
        createdAt = a.createdAt; updatedAt = a.updatedAt
    }

    var value: Account {
        Account(id: id, name: name, provider: Provider(rawValue: providerRaw) ?? .other,
                startingBalanceSen: startingBalanceSen, createdAt: createdAt, updatedAt: updatedAt)
    }
}

@Model final class CategoryModel {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date

    init(_ c: Category) {
        id = c.id; name = c.name; createdAt = c.createdAt; updatedAt = c.updatedAt
    }

    var value: Category { Category(id: id, name: name, createdAt: createdAt, updatedAt: updatedAt) }
}

@Model final class TransactionModel {
    @Attribute(.unique) var id: UUID
    var typeRaw: String?
    var amountSen: Int?
    var occurredAt: Date?
    var accountID: UUID?
    var destinationAccountID: UUID?
    var categoryID: UUID?
    var merchant: String?
    var note: String?
    var sourceRaw: String
    var statusRaw: String
    var paymentMethodRaw: String?
    var rawNotificationText: String?
    var reviewReason: String?
    var providerReference: String?
    var linkedTransactionID: UUID?
    var createdAt: Date
    var updatedAt: Date

    init(_ t: Transaction) {
        id = t.id; typeRaw = t.type?.rawValue; amountSen = t.amountSen; occurredAt = t.occurredAt
        accountID = t.accountID; destinationAccountID = t.destinationAccountID; categoryID = t.categoryID
        merchant = t.merchant; note = t.note; sourceRaw = t.source.rawValue; statusRaw = t.status.rawValue
        paymentMethodRaw = t.paymentMethod?.rawValue
        rawNotificationText = t.rawNotificationText
        reviewReason = t.reviewReason; providerReference = t.providerReference
        linkedTransactionID = t.linkedTransactionID; createdAt = t.createdAt; updatedAt = t.updatedAt
    }

    var value: Transaction {
        Transaction(
            id: id, type: typeRaw.flatMap(TransactionType.init(rawValue:)), amountSen: amountSen,
            occurredAt: occurredAt, accountID: accountID, destinationAccountID: destinationAccountID,
            categoryID: categoryID, merchant: merchant, note: note,
            source: TransactionSource(rawValue: sourceRaw) ?? .manual,
            status: TransactionStatus(rawValue: statusRaw) ?? .needsReview,
            paymentMethod: paymentMethodRaw.flatMap(PaymentMethod.init(rawValue:)),
            rawNotificationText: rawNotificationText,
            reviewReason: reviewReason, providerReference: providerReference,
            linkedTransactionID: linkedTransactionID, createdAt: createdAt, updatedAt: updatedAt)
    }
}

enum Store {
    static let schema = Schema([AccountModel.self, CategoryModel.self, TransactionModel.self])

    /// Single container shared between the main app and App Intents.
    static let shared: ModelContainer = {
        do { return try container() }
        catch { fatalError("Could not open the on-device store: \(error)") }
    }()

    /// `url == nil` and `inMemory == false` uses SwiftData's default on-device location.
    static func container(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let config: ModelConfiguration
        if let url {
            config = ModelConfiguration(schema: schema, url: url)
        } else {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        }
        return try ModelContainer(for: schema, configurations: [config])
    }
}
