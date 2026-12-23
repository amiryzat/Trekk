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
    var extraData: Data?

    init(_ a: Account) {
        id = a.id; name = a.name; providerRaw = a.provider.rawValue
        startingBalanceSen = a.startingBalanceSen
        createdAt = a.createdAt; updatedAt = a.updatedAt
        balanceBaselineAt = a.balanceBaselineAt
        extraData = a.extra.stored
    }

    var value: Account {
        Account(id: id, name: name, provider: Provider(rawValue: providerRaw) ?? .other,
                startingBalanceSen: startingBalanceSen, createdAt: createdAt, updatedAt: updatedAt,
                balanceBaselineAt: balanceBaselineAt, extra: .read(extraData))
    }
}

@Model final class CategoryModel {
    @Attribute(.unique) var id: UUID
    var name: String
    var symbolName: String = "tag"
    var colorHex: Int = 0xE8742E
    var createdAt: Date
    var updatedAt: Date
    var extraData: Data?

    init(_ c: Category) {
        id = c.id; name = c.name; symbolName = c.symbolName; colorHex = c.colorHex
        createdAt = c.createdAt; updatedAt = c.updatedAt; extraData = c.extra.stored
    }

    var value: Category { Category(id: id, name: name, symbolName: symbolName, colorHex: colorHex, createdAt: createdAt, updatedAt: updatedAt, extra: .read(extraData)) }
}

@Model final class BudgetModel {
    @Attribute(.unique) var id: UUID
    var categoryID: UUID?
    var limitSen: Int
    var createdAt: Date
    var updatedAt: Date
    var extraData: Data?

    init(_ budget: Budget) {
        id = budget.id; categoryID = budget.categoryID; limitSen = budget.limitSen
        createdAt = budget.createdAt; updatedAt = budget.updatedAt; extraData = budget.extra.stored
    }

    var value: Budget { Budget(id: id, categoryID: categoryID, limitSen: limitSen, createdAt: createdAt, updatedAt: updatedAt, extra: .read(extraData)) }
}

@Model final class SavingsGoalModel {
    @Attribute(.unique) var id: UUID
    var name: String
    var targetSen: Int
    var savedSen: Int
    var createdAt: Date
    var updatedAt: Date
    var extraData: Data?

    init(_ goal: SavingsGoal) {
        id = goal.id; name = goal.name; targetSen = goal.targetSen; savedSen = goal.savedSen
        createdAt = goal.createdAt; updatedAt = goal.updatedAt; extraData = goal.extra.stored
    }

    var value: SavingsGoal {
        SavingsGoal(id: id, name: name, targetSen: targetSen, savedSen: savedSen,
                    createdAt: createdAt, updatedAt: updatedAt, extra: .read(extraData))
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
    var extraData: Data?

    init(_ item: RecurringTransaction) {
        id = item.id; typeRaw = item.type.rawValue; amountSen = item.amountSen
        accountID = item.accountID; categoryID = item.categoryID; merchant = item.merchant; note = item.note
        dayOfMonth = item.dayOfMonth; nextDueDate = item.nextDueDate; isActive = item.isActive
        createdAt = item.createdAt; updatedAt = item.updatedAt; extraData = item.extra.stored
    }

    func update(from item: RecurringTransaction) {
        typeRaw = item.type.rawValue; amountSen = item.amountSen
        accountID = item.accountID; categoryID = item.categoryID; merchant = item.merchant; note = item.note
        dayOfMonth = item.dayOfMonth; nextDueDate = item.nextDueDate; isActive = item.isActive
        updatedAt = item.updatedAt; extraData = item.extra.stored
    }

    var value: RecurringTransaction {
        RecurringTransaction(id: id, type: TransactionType(rawValue: typeRaw) ?? .expense,
                             amountSen: amountSen, accountID: accountID, categoryID: categoryID,
                             merchant: merchant, note: note, dayOfMonth: dayOfMonth,
                             nextDueDate: nextDueDate, isActive: isActive,
                             createdAt: createdAt, updatedAt: updatedAt, extra: .read(extraData))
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
    var payLaterPurchaseID: UUID?
    var payLaterInstalment: Int?
    var loggedBy: String?
    var extraData: Data?

    init(_ t: Transaction) {
        loggedBy = t.loggedBy; extraData = t.extra.stored
        payLaterPurchaseID = t.payLaterPurchaseID; payLaterInstalment = t.payLaterInstalment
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
            subscriptionPayment: subscriptionPayment,
            payLaterPurchaseID: payLaterPurchaseID, payLaterInstalment: payLaterInstalment,
            loggedBy: loggedBy, extra: .read(extraData))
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
    var extraData: Data?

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
        let waits = subscription.payment == .automatic && subscription.extra.endsOn != nil  // see `SubscriptionExtra.automatic`
        paymentRaw = (waits ? SubscriptionPayment.onCheck : subscription.payment).rawValue
        accountID = subscription.accountID
        paymentMethodRaw = subscription.paymentMethod?.rawValue
        categoryID = subscription.categoryID
        var extra = subscription.extra
        extra.automatic = waits ? true : nil
        extraData = extra.stored
    }

    var value: Subscription {
        let reopened = reopenedDates ?? []
        let extra = SubscriptionExtra.read(extraData)
        let payment = SubscriptionPayment(rawValue: paymentRaw) ?? .reminder
        return Subscription(id: id, name: name, amountSen: amountSen, logo: logo,
                     cycle: BillingCycle(rawValue: cycleRaw) ?? .monthly,
                     nextBillingDate: min(nextBillingDate, reopened.min() ?? nextBillingDate),
                     showsInBills: showsInBills, payment: extra.automatic == true && payment == .onCheck ? .automatic : payment,
                     accountID: accountID, paymentMethod: paymentMethodRaw.flatMap(PaymentMethod.init(rawValue:)),
                     categoryID: categoryID, latestPaymentID: latestPaymentID, billingDay: billingDay,
                     reminderDates: reminderDates ?? [], reopenedDates: reopened, scheduledBillingDate: nextBillingDate,
                     extra: extra)
    }
}

/// PayLater settings for an `AccountModel` with the same id.
@Model final class PayLaterAccountModel {
    @Attribute(.unique) var id: UUID
    var providerRaw = PayLaterProvider.custom.rawValue
    var creditLimitSen: Int?
    var availableLimitSen: Int?
    var limitsUpdatedAt: Date?
    var billingDay = 1
    var dueDay = 10
    var remindersOn = true
    var reminderDaysBefore = 3
    var isRunningBalance = false
    @Attribute(.externalStorage) var logo: Data?

    init(_ account: PayLaterAccount) {
        id = account.id
        update(from: account)
    }

    func update(from account: PayLaterAccount) {
        providerRaw = account.provider.rawValue
        creditLimitSen = account.creditLimitSen
        availableLimitSen = account.availableLimitSen
        limitsUpdatedAt = account.limitsUpdatedAt
        billingDay = account.billingDay
        dueDay = account.dueDay
        remindersOn = account.remindersOn
        reminderDaysBefore = account.reminderDaysBefore
        isRunningBalance = account.isRunningBalance
        logo = account.logo
    }

    var value: PayLaterAccount {
        PayLaterAccount(id: id, provider: PayLaterProvider(rawValue: providerRaw) ?? .custom,
                        creditLimitSen: creditLimitSen, availableLimitSen: availableLimitSen,
                        limitsUpdatedAt: limitsUpdatedAt, billingDay: billingDay, dueDay: dueDay,
                        remindersOn: remindersOn, reminderDaysBefore: reminderDaysBefore,
                        isRunningBalance: isRunningBalance, logo: logo)
    }
}

@Model final class PayLaterPurchaseModel {
    @Attribute(.unique) var id: UUID
    var accountID: UUID
    var item = ""
    var merchant: String?
    var purchaseDate = Date.now
    var originalPriceSen = 0
    var discountSen = 0
    var downPaymentSen = 0
    var downPaymentAccountID: UUID?
    var tenure = 1
    var feesSen = 0
    var taxSen = 0
    var methodRaw = PayLaterAmountMethod.confirmedTotal.rawValue
    var ruleID: String?
    var monthlyRateBasisPoints: Int?
    var taxBasisPoints: Int?
    /// JSON `[PayLaterInstalment]` and `[PayLaterAdjustment]`.
    var scheduleData = Data()
    var adjustmentsData = Data()
    var categoryID: UUID?
    var expenseTransactionID: UUID?
    var downPaymentTransactionID: UUID?
    var isCharge = false
    var chargeModeRaw = PayLaterChargeMode.perMonth.rawValue
    var paidFromAccountID: UUID?
    var paidBeforeCount = 0
    var tracksInBills = false
    var paymentModeRaw = SubscriptionPayment.onCheck.rawValue
    var reminderPaidNumbers: [Int]?
    var autoProcessedThrough: Date?
    @Attribute(.externalStorage) var logo: Data?
    var createdAt = Date.now
    var updatedAt = Date.now

    init(_ purchase: PayLaterPurchase) {
        id = purchase.id
        accountID = purchase.accountID
        update(from: purchase)
        createdAt = purchase.createdAt
    }

    func update(from p: PayLaterPurchase) {
        accountID = p.accountID; item = p.item; merchant = p.merchant; purchaseDate = p.purchaseDate
        originalPriceSen = p.originalPriceSen; discountSen = p.discountSen; downPaymentSen = p.downPaymentSen
        downPaymentAccountID = p.downPaymentAccountID; tenure = p.tenure; feesSen = p.feesSen; taxSen = p.taxSen
        methodRaw = p.method.rawValue; ruleID = p.ruleID; monthlyRateBasisPoints = p.monthlyRateBasisPoints
        taxBasisPoints = p.taxBasisPoints
        scheduleData = (try? JSONEncoder().encode(p.schedule)) ?? Data()
        adjustmentsData = (try? JSONEncoder().encode(p.adjustments)) ?? Data()
        categoryID = p.categoryID; expenseTransactionID = p.expenseTransactionID
        downPaymentTransactionID = p.downPaymentTransactionID; isCharge = p.isCharge; updatedAt = p.updatedAt
        chargeModeRaw = p.chargeMode.rawValue; paidFromAccountID = p.paidFromAccountID
        paidBeforeCount = p.paidBeforeCount; tracksInBills = p.tracksInBills; paymentModeRaw = p.paymentMode.rawValue
        reminderPaidNumbers = p.reminderPaidNumbers; autoProcessedThrough = p.autoProcessedThrough; logo = p.logo
    }

    var value: PayLaterPurchase {
        PayLaterPurchase(
            id: id, accountID: accountID, item: item, merchant: merchant, purchaseDate: purchaseDate,
            originalPriceSen: originalPriceSen, discountSen: discountSen, downPaymentSen: downPaymentSen,
            downPaymentAccountID: downPaymentAccountID, tenure: tenure, feesSen: feesSen, taxSen: taxSen,
            method: PayLaterAmountMethod(rawValue: methodRaw) ?? .confirmedTotal, ruleID: ruleID,
            monthlyRateBasisPoints: monthlyRateBasisPoints, taxBasisPoints: taxBasisPoints,
            schedule: (try? JSONDecoder().decode([PayLaterInstalment].self, from: scheduleData)) ?? [],
            adjustments: (try? JSONDecoder().decode([PayLaterAdjustment].self, from: adjustmentsData)) ?? [],
            categoryID: categoryID, expenseTransactionID: expenseTransactionID,
            downPaymentTransactionID: downPaymentTransactionID, isCharge: isCharge,
            chargeMode: PayLaterChargeMode(rawValue: chargeModeRaw) ?? .perMonth,
            paidFromAccountID: paidFromAccountID, paidBeforeCount: paidBeforeCount, tracksInBills: tracksInBills,
            paymentMode: SubscriptionPayment(rawValue: paymentModeRaw) ?? .onCheck,
            reminderPaidNumbers: reminderPaidNumbers ?? [], autoProcessedThrough: autoProcessedThrough, logo: logo,
            createdAt: createdAt, updatedAt: updatedAt)
    }
}

/// The user's own name and picture. One row: every phone uses the same id, so the newest edit wins.
@Model final class ProfileModel {
    static let onlyID = UUID(stable: "profile")

    @Attribute(.unique) var id: UUID
    var username: String?
    var picture: Data?
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID, createdAt: Date) {
        self.id = id
        self.createdAt = createdAt
        updatedAt = createdAt
    }
}

/// One `SyncedItem`, with its fields as JSON.
@Model final class ItemModel {
    @Attribute(.unique) var id: UUID
    var kind = ""
    var data = Data()
    var createdAt = Date.now
    var updatedAt = Date.now

    init(id: UUID, kind: String, data: Data, createdAt: Date) {
        self.id = id
        self.kind = kind
        self.data = data
        self.createdAt = createdAt
        updatedAt = createdAt
    }

    /// Nil for another kind, or when this version can't read it.
    func value<T: SyncedItem>(_ type: T.Type) -> T? {
        kind == T.kind ? try? JSONDecoder().decode(T.self, from: data) : nil
    }
}

extension [ItemModel] {
    /// For screens: `@Query private var items: [ItemModel]`, then `items.values(Trip.self)`.
    func values<T: SyncedItem>(_ type: T.Type) -> [T] { compactMap { $0.value(type) } }
}

enum Store {
    static let schema = Schema([AccountModel.self, CategoryModel.self, TransactionModel.self,
                                BudgetModel.self, SavingsGoalModel.self, RecurringTransactionModel.self, SubscriptionModel.self,
                                PayLaterAccountModel.self, PayLaterPurchaseModel.self,
                                SyncChangeModel.self, ProfileModel.self, ItemModel.self])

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
