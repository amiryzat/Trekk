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
    var balanceBaselineAt: Date?

    init(_ a: Account) {
        id = a.id; name = a.name; providerRaw = a.provider.rawValue
        startingBalanceSen = a.startingBalanceSen
        createdAt = a.createdAt; updatedAt = a.updatedAt
        balanceBaselineAt = a.balanceBaselineAt
    }

    var value: Account {
        Account(id: id, name: name, provider: Provider(rawValue: providerRaw) ?? .other,
                startingBalanceSen: startingBalanceSen, createdAt: createdAt, updatedAt: updatedAt,
                balanceBaselineAt: balanceBaselineAt)
    }
}

@Model final class CategoryModel {
    @Attribute(.unique) var id: UUID
    var name: String
    var symbolName: String = "tag"
    var colorHex: Int = 0xE8742E
    var createdAt: Date
    var updatedAt: Date

    init(_ c: Category) {
        id = c.id; name = c.name; symbolName = c.symbolName; colorHex = c.colorHex
        createdAt = c.createdAt; updatedAt = c.updatedAt
    }

    var value: Category { Category(id: id, name: name, symbolName: symbolName, colorHex: colorHex, createdAt: createdAt, updatedAt: updatedAt) }
}

@Model final class BudgetModel {
    @Attribute(.unique) var id: UUID
    var categoryID: UUID?
    var limitSen: Int
    var createdAt: Date
    var updatedAt: Date

    init(_ budget: Budget) {
        id = budget.id; categoryID = budget.categoryID; limitSen = budget.limitSen
        createdAt = budget.createdAt; updatedAt = budget.updatedAt
    }

    var value: Budget { Budget(id: id, categoryID: categoryID, limitSen: limitSen, createdAt: createdAt, updatedAt: updatedAt) }
}

@Model final class SavingsGoalModel {
    @Attribute(.unique) var id: UUID
    var name: String
    var targetSen: Int
    var savedSen: Int
    var createdAt: Date
    var updatedAt: Date

    init(_ goal: SavingsGoal) {
        id = goal.id; name = goal.name; targetSen = goal.targetSen; savedSen = goal.savedSen
        createdAt = goal.createdAt; updatedAt = goal.updatedAt
    }

    var value: SavingsGoal {
        SavingsGoal(id: id, name: name, targetSen: targetSen, savedSen: savedSen,
                    createdAt: createdAt, updatedAt: updatedAt)
    }
}

@Model final class RecurringTransactionModel {
    @Attribute(.unique) var id: UUID
    var typeRaw: String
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

    init(_ item: RecurringTransaction) {
        id = item.id; typeRaw = item.type.rawValue; amountSen = item.amountSen
        accountID = item.accountID; categoryID = item.categoryID; merchant = item.merchant; note = item.note
        dayOfMonth = item.dayOfMonth; nextDueDate = item.nextDueDate; isActive = item.isActive
        createdAt = item.createdAt; updatedAt = item.updatedAt
    }

    var value: RecurringTransaction {
        RecurringTransaction(id: id, type: TransactionType(rawValue: typeRaw) ?? .expense,
                             amountSen: amountSen, accountID: accountID, categoryID: categoryID,
                             merchant: merchant, note: note, dayOfMonth: dayOfMonth,
                             nextDueDate: nextDueDate, isActive: isActive,
                             createdAt: createdAt, updatedAt: updatedAt)
    }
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

    var csvMetadata: String?
    var csvImportKey: String?
    var categoryIsAutomatic: Bool?
    var subscriptionID: UUID?
    var subscriptionBillingDate: Date?
    var previousSubscriptionPaymentID: UUID?
    var automaticSubscriptionPayment: Bool?

    init(_ t: Transaction) {
        csvMetadata = t.csvMetadata; csvImportKey = t.csvImportKey
        categoryIsAutomatic = t.categoryIsAutomatic
        subscriptionID = t.subscriptionPayment?.subscriptionID
        subscriptionBillingDate = t.subscriptionPayment?.billingDate
        previousSubscriptionPaymentID = t.subscriptionPayment?.previousPaymentID
        automaticSubscriptionPayment = t.subscriptionPayment?.automatic
        id = t.id; typeRaw = t.type?.rawValue; amountSen = t.amountSen; occurredAt = t.occurredAt
        accountID = t.accountID; destinationAccountID = t.destinationAccountID; categoryID = t.categoryID
        merchant = t.merchant; note = t.note; sourceRaw = t.source.rawValue; statusRaw = t.status.rawValue
        paymentMethodRaw = t.paymentMethod?.rawValue
        rawNotificationText = t.rawNotificationText
        reviewReason = t.reviewReason; providerReference = t.providerReference
        linkedTransactionID = t.linkedTransactionID; createdAt = t.createdAt; updatedAt = t.updatedAt
    }

    var subscriptionPayment: SubscriptionPaymentLink? {
        guard let subscriptionID, let subscriptionBillingDate else { return nil }
        return SubscriptionPaymentLink(subscriptionID: subscriptionID, billingDate: subscriptionBillingDate,
                                       previousPaymentID: previousSubscriptionPaymentID,
                                       automatic: automaticSubscriptionPayment == true)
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
            linkedTransactionID: linkedTransactionID, createdAt: createdAt, updatedAt: updatedAt,
            csvMetadata: csvMetadata, csvImportKey: csvImportKey, categoryIsAutomatic: categoryIsAutomatic,
            subscriptionPayment: subscriptionPayment)
    }
}

@Model final class SubscriptionModel {
    @Attribute(.unique) var id: UUID
    var name = ""
    var amountSen = 0
    @Attribute(.externalStorage) var logo: Data?
    var cycleRaw = BillingCycle.monthly.rawValue
    var nextBillingDate = Date.now
    var billingDay = 1
    var showsInBills = false
    var paymentRaw = SubscriptionPayment.reminder.rawValue
    var accountID: UUID?
    var paymentMethodRaw: String?
    var categoryID: UUID?
    var latestPaymentID: UUID?
    var reminderDates: [Date]?
    var reopenedDates: [Date]?

    init(_ subscription: Subscription) {
        id = subscription.id
        update(from: subscription)
        billingDay = Ledger.calendar.component(.day, from: subscription.nextBillingDate)
    }

    func update(from subscription: Subscription) {
        if value.nextBillingDate != subscription.nextBillingDate || cycleRaw != subscription.cycle.rawValue {
            billingDay = Ledger.calendar.component(.day, from: subscription.nextBillingDate)
            latestPaymentID = nil
            reopenedDates = nil
            nextBillingDate = subscription.nextBillingDate
        }
        name = subscription.name
        amountSen = subscription.amountSen
        logo = subscription.logo
        cycleRaw = subscription.cycle.rawValue
        showsInBills = subscription.showsInBills
        paymentRaw = subscription.payment.rawValue
        accountID = subscription.accountID
        paymentMethodRaw = subscription.paymentMethod?.rawValue
        categoryID = subscription.categoryID
    }

    var value: Subscription {
        let reopened = reopenedDates ?? []
        return Subscription(id: id, name: name, amountSen: amountSen, logo: logo,
                     cycle: BillingCycle(rawValue: cycleRaw) ?? .monthly,
                     nextBillingDate: min(nextBillingDate, reopened.min() ?? nextBillingDate),
                     showsInBills: showsInBills, payment: SubscriptionPayment(rawValue: paymentRaw) ?? .reminder,
                     accountID: accountID, paymentMethod: paymentMethodRaw.flatMap(PaymentMethod.init(rawValue:)),
                     categoryID: categoryID, latestPaymentID: latestPaymentID, billingDay: billingDay,
                     reminderDates: reminderDates ?? [], reopenedDates: reopened, scheduledBillingDate: nextBillingDate)
    }
}

enum Store {
    static let schema = Schema([AccountModel.self, CategoryModel.self, TransactionModel.self,
                                BudgetModel.self, SavingsGoalModel.self, RecurringTransactionModel.self, SubscriptionModel.self])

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
