import Foundation
import SwiftData

enum PayLaterProblem: Error, Equatable {
    case notPayLaterAccount
    case priceNotPositive
    case deductionsExceedPrice
    case amountTooLarge
    case invalidTenure
    case invalidSchedule
    case invalidDay
    case noChange
    case reductionTooLarge
    case downPaymentAccount
    case paidBeforeTooMany
    case needsPayingAccount
    case paidElsewhere
    case paidBeforeTracking

    var message: String {
        switch self {
        case .notPayLaterAccount: "Choose a PayLater account."
        case .priceNotPositive: "Enter the original price."
        case .deductionsExceedPrice: "The discount and down payment can't be more than the price."
        case .amountTooLarge: "Amount is too large."
        case .invalidTenure: "Choose between 1 and 60 instalments."
        case .invalidSchedule: "Every instalment needs a due date and an amount of RM0.00 or more, and the total must be above RM0.00."
        case .invalidDay: "Choose a billing and due day from 1 to 31."
        case .noChange: "Enter an amount for the adjustment."
        case .reductionTooLarge: "That is more than this purchase's total repayment."
        case .downPaymentAccount: "Pay from a bank, cash or e-wallet account."
        case .paidBeforeTooMany: "Instalments already paid can't be more than the number of instalments."
        case .needsPayingAccount: "Choose the account this plan is paid from first."
        case .paidElsewhere: "This instalment was covered by a general payment. Reverse it from the payment history."
        case .paidBeforeTracking: "This was paid before you started tracking. Change Instalments already paid in the plan instead."
        }
    }
}

extension PayLaterLedger {
    /// Transfers into PayLater accounts are the repayments.
    static func payments(from transactions: [Transaction], accountIDs: Set<UUID>) -> [PayLaterPayment] {
        transactions.compactMap { t in
            guard t.status == .confirmed, t.type == .transfer, let to = t.destinationAccountID,
                  accountIDs.contains(to), let amount = t.amountSen, let date = t.occurredAt else { return nil }
            return PayLaterPayment(id: t.id, accountID: to, date: date, amountSen: amount,
                                   purchaseID: t.payLaterPurchaseID, instalment: t.payLaterInstalment)
        }
    }
}

extension Repository {
    // MARK: Reads

    func payLaterAccounts() throws -> [PayLaterAccount] {
        try context.fetch(FetchDescriptor<PayLaterAccountModel>()).map(\.value)
    }

    func payLaterPurchases() throws -> [PayLaterPurchase] {
        try payLaterPurchaseModels().map(\.value)
    }

    func payLaterLedger() throws -> PayLaterLedger {
        let accounts = try payLaterAccounts()
        return PayLaterLedger(purchases: try payLaterPurchases(),
                              payments: PayLaterLedger.payments(from: try transactions(), accountIDs: Set(accounts.map(\.id))))
    }

    func payLaterPurchaseModels() throws -> [PayLaterPurchaseModel] {
        try context.fetch(FetchDescriptor<PayLaterPurchaseModel>())
    }

    func payLaterAccountModel(_ id: UUID) throws -> PayLaterAccountModel? {
        try context.fetch(FetchDescriptor<PayLaterAccountModel>()).first { $0.id == id }
    }

    /// Expenses, down payments and adjustments written for a purchase. Payments are ordinary transfers.
    func isPayLaterRecord(_ transactionID: UUID) throws -> Bool {
        try payLaterPurchaseModels().contains { model in
            model.expenseTransactionID == transactionID || model.downPaymentTransactionID == transactionID
                || model.value.adjustments.contains { $0.transactionID == transactionID }
        }
    }

    // MARK: Accounts

    /// Creates the Trekk account and its PayLater settings in one save.
    @discardableResult
    func createPayLaterAccount(name: String, settings: PayLaterAccount) throws -> Account {
        try checkSettings(settings)
        let clean = try validName(name, existing: accountModels().map(\.name))
        let stamp = now()
        let account = Account(id: UUID(), name: clean, provider: .paylater, startingBalanceSen: 0,
                              createdAt: stamp, updatedAt: stamp)
        var profile = settings
        profile.id = account.id
        if profile.creditLimitSen != nil || profile.availableLimitSen != nil { profile.limitsUpdatedAt = stamp }
        context.insert(AccountModel(account))
        context.insert(PayLaterAccountModel(profile))
        try commit()
        return account
    }

    func updatePayLaterAccount(id: UUID, name: String, settings: PayLaterAccount) throws {
        try checkSettings(settings)
        guard let account = try accountModel(id) else { throw RepositoryError.notFound }
        let others = try accountModels().filter { $0.id != id }.map(\.name)
        account.name = try validName(name, existing: others)
        account.providerRaw = Provider.paylater.rawValue
        account.updatedAt = now()
        var profile = settings
        profile.id = id
        if let existing = try payLaterAccountModel(id) {
            let limitsChanged = existing.creditLimitSen != settings.creditLimitSen
                || existing.availableLimitSen != settings.availableLimitSen
            profile.limitsUpdatedAt = limitsChanged ? now() : existing.limitsUpdatedAt
            existing.update(from: profile)
        } else {
            if profile.creditLimitSen != nil || profile.availableLimitSen != nil { profile.limitsUpdatedAt = now() }
            context.insert(PayLaterAccountModel(profile))
        }
        try commit()
    }

    /// The provider's instalment account, created on first use, so a plan only needs a provider chip.
    /// TikTok gets the published cycle that matches the first due day; others repeat the first due day monthly.
    func payLaterAccountID(for provider: PayLaterProvider, firstDue: Date) throws -> UUID {
        let profiles = try payLaterAccounts()
        if let existing = profiles.first(where: { $0.provider == provider && !$0.isRunningBalance }),
           try accountModel(existing.id) != nil {
            return existing.id
        }
        let day = Ledger.calendar.component(.day, from: firstDue)
        let cycle: (bill: Int, due: Int) = provider == .tiktok ? (day == 1 ? (21, 1) : (1, 10)) : (day, day)
        let account = try createPayLaterAccount(name: try uniqueAccountName(provider.title), settings: PayLaterAccount(
            id: UUID(), provider: provider, billingDay: cycle.bill, dueDay: cycle.due,
            remindersOn: true, reminderDaysBefore: 3))
        return account.id
    }

    /// A postpaid line plus its first statement, in one step.
    @discardableResult
    func createRunningBalance(name: String, provider: PayLaterProvider, balanceSen: Int, dueDate: Date,
                              paidFromAccountID: UUID?, tracksInBills: Bool, paymentMode: SubscriptionPayment,
                              logo: Data?) throws -> PayLaterPurchase {
        let day = Ledger.calendar.component(.day, from: dueDate)
        let account = try createPayLaterAccount(name: name, settings: PayLaterAccount(
            id: UUID(), provider: provider, billingDay: day, dueDay: day, remindersOn: true, reminderDaysBefore: 3,
            isRunningBalance: true, logo: logo))
        do {
            return try addStatement(accountID: account.id, balanceSen: balanceSen, dueDate: dueDate,
                                    paidFromAccountID: paidFromAccountID, tracksInBills: tracksInBills,
                                    paymentMode: paymentMode)
        } catch {
            // Don't leave an empty line behind if the statement is invalid.
            try? deleteAccount(id: account.id)
            throw error
        }
    }

    /// One month's bill on a running balance. It counts as spending on the day it is added.
    @discardableResult
    func addStatement(accountID: UUID, balanceSen: Int, dueDate: Date, paidFromAccountID: UUID?,
                      tracksInBills: Bool, paymentMode: SubscriptionPayment) throws -> PayLaterPurchase {
        let month = PayLaterFormat.monthTitle(dueDate)
        var statement = PayLaterPurchase(accountID: accountID, item: "\(month) bill", purchaseDate: now(),
                                         originalPriceSen: balanceSen, tenure: 1, method: .confirmedTotal,
                                         schedule: [PayLaterInstalment(number: 1, dueDate: dueDate, amountSen: balanceSen)])
        statement.chargeMode = .none
        statement.paidFromAccountID = paidFromAccountID
        statement.tracksInBills = tracksInBills
        // Bills change each month, so they are never paid automatically.
        statement.paymentMode = paymentMode == .automatic ? .onCheck : paymentMode
        return try savePayLaterPurchase(statement)
    }

    private func uniqueAccountName(_ base: String) throws -> String {
        let names = Set(try accountModels().map { $0.name.lowercased() })
        if !names.contains(base.lowercased()) { return base }
        var index = 2
        while names.contains("\(base) \(index)".lowercased()) { index += 1 }
        return "\(base) \(index)"
    }

    private func checkSettings(_ settings: PayLaterAccount) throws {
        guard (1...31).contains(settings.billingDay), (1...31).contains(settings.dueDay),
              (0...30).contains(settings.reminderDaysBefore) else { throw RepositoryError.invalidPayLater(.invalidDay) }
        for limit in [settings.creditLimitSen, settings.availableLimitSen].compactMap({ $0 })
        where limit < 0 || limit > Money.maxSen {
            throw RepositoryError.invalidPayLater(.amountTooLarge)
        }
    }

    // MARK: Purchases

    /// Adds or updates a purchase and the transactions that mirror it. Payments are never touched.
    @discardableResult
    func savePayLaterPurchase(_ input: PayLaterPurchase) throws -> PayLaterPurchase {
        var purchase = input
        guard try payLaterAccountModel(purchase.accountID) != nil, try accountModel(purchase.accountID) != nil else {
            throw RepositoryError.invalidPayLater(.notPayLaterAccount)
        }
        purchase.item = try validName(purchase.item, existing: [])
        purchase.merchant = clean(purchase.merchant)
        let amounts = [purchase.originalPriceSen, purchase.discountSen, purchase.downPaymentSen, purchase.feesSen, purchase.taxSen]
        guard amounts.allSatisfy({ $0 <= Money.maxSen }) else { throw RepositoryError.invalidPayLater(.amountTooLarge) }
        guard purchase.originalPriceSen > 0 else { throw RepositoryError.invalidPayLater(.priceNotPositive) }
        guard purchase.discountSen >= 0, purchase.downPaymentSen >= 0, purchase.feesSen >= 0, purchase.taxSen >= 0,
              purchase.financedSen >= 0 else { throw RepositoryError.invalidPayLater(.deductionsExceedPrice) }
        purchase.schedule = purchase.schedule.sorted { $0.dueDate < $1.dueDate }.enumerated().map {
            PayLaterInstalment(number: $0.offset + 1, dueDate: Ledger.calendar.startOfDay(for: $0.element.dueDate),
                               amountSen: $0.element.amountSen)
        }
        purchase.tenure = purchase.schedule.count
        guard (1...60).contains(purchase.tenure) else { throw RepositoryError.invalidPayLater(.invalidTenure) }
        guard purchase.schedule.allSatisfy({ $0.amountSen >= 0 }), purchase.agreedTotalSen > 0 else {
            throw RepositoryError.invalidPayLater(.invalidSchedule)
        }
        guard purchase.agreedTotalSen <= Money.maxSen else { throw RepositoryError.invalidPayLater(.amountTooLarge) }
        if let categoryID = purchase.categoryID, try !categoryExists(categoryID) {
            throw RepositoryError.missingReference
        }
        guard (0...purchase.tenure).contains(purchase.paidBeforeCount) else {
            throw RepositoryError.invalidPayLater(.paidBeforeTooMany)
        }
        if let id = purchase.paidFromAccountID {
            guard let account = try accountModel(id), account.providerRaw != Provider.paylater.rawValue else {
                throw RepositoryError.invalidPayLater(.downPaymentAccount)
            }
        }
        if purchase.downPaymentSen == 0 { purchase.downPaymentAccountID = nil }
        if let id = purchase.downPaymentAccountID {
            guard let account = try accountModel(id), account.providerRaw != Provider.paylater.rawValue else {
                throw RepositoryError.invalidPayLater(.downPaymentAccount)
            }
        }

        let stamp = now()
        let existing = try payLaterPurchaseModels().first { $0.id == purchase.id }
        if let existing {
            let stored = existing.value
            purchase.adjustments = stored.adjustments
            purchase.expenseTransactionID = stored.expenseTransactionID
            purchase.downPaymentTransactionID = stored.downPaymentTransactionID
            purchase.createdAt = stored.createdAt
            purchase.reminderPaidNumbers = stored.reminderPaidNumbers.filter { $0 <= purchase.tenure }
            purchase.autoProcessedThrough = stored.autoProcessedThrough
            // An edit that leaves less than the refunds already given would make the debt negative.
            guard purchase.totalRepaymentSen >= 0 else { throw RepositoryError.invalidPayLater(.reductionTooLarge) }
        }
        purchase.updatedAt = stamp

        let title = purchase.merchant ?? purchase.item
        let note = purchase.merchant == nil ? nil : purchase.item
        purchase.expenseTransactionID = try upsertExpense(
            id: purchase.expenseTransactionID, amountSen: purchase.agreedTotalSen, date: purchase.purchaseDate,
            accountID: purchase.accountID, categoryID: purchase.categoryID, merchant: title, note: note)
        if purchase.downPaymentSen > 0, let from = purchase.downPaymentAccountID {
            purchase.downPaymentTransactionID = try upsertExpense(
                id: purchase.downPaymentTransactionID, amountSen: purchase.downPaymentSen, date: purchase.purchaseDate,
                accountID: from, categoryID: purchase.categoryID, merchant: title, note: "Down payment")
        } else if let id = purchase.downPaymentTransactionID {
            if let model = try transactionModel(id) { context.delete(model) }
            purchase.downPaymentTransactionID = nil
        }
        // Refunds and fee corrections follow the purchase's category and account.
        for adjustment in purchase.adjustments {
            if let id = adjustment.transactionID, let model = try transactionModel(id) {
                model.accountID = purchase.accountID
                model.categoryID = purchase.categoryID
                model.updatedAt = stamp
            }
        }

        // A plan moved to another provider takes the payments made for it along.
        if let existing, existing.accountID != purchase.accountID {
            for payment in try allTransactionModels() where payment.payLaterPurchaseID == purchase.id
                && payment.destinationAccountID == existing.accountID {
                payment.destinationAccountID = purchase.accountID
                payment.updatedAt = stamp
            }
        }
        if let existing { existing.update(from: purchase) } else { context.insert(PayLaterPurchaseModel(purchase)) }
        do { try commit() } catch { context.rollback(); throw error }
        return purchase
    }

    /// Removes the purchase with its expense, down payment and adjustments. Payments stay; any excess becomes credit.
    func deletePayLaterPurchase(id: UUID) throws {
        guard let model = try payLaterPurchaseModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        let purchase = model.value
        // Refunds link to the expense, so they go first.
        for transactionID in purchase.adjustments.compactMap(\.transactionID)
            + [purchase.downPaymentTransactionID, purchase.expenseTransactionID].compactMap({ $0 }) {
            if let transaction = try transactionModel(transactionID) { context.delete(transaction) }
        }
        context.delete(model)
        try commit()
    }

    /// Records a refund, cancellation or fee correction, with the matching refund or expense on the PayLater account.
    func addPayLaterAdjustment(purchaseID: UUID, _ input: PayLaterAdjustment) throws {
        guard let model = try payLaterPurchaseModels().first(where: { $0.id == purchaseID }) else { throw RepositoryError.notFound }
        var purchase = model.value
        var adjustment = input
        adjustment.note = clean(adjustment.note)
        let delta = adjustment.totalDeltaSen
        guard delta != 0 else { throw RepositoryError.invalidPayLater(.noChange) }
        guard delta.magnitude <= UInt(Money.maxSen) else { throw RepositoryError.invalidPayLater(.amountTooLarge) }
        if delta < 0, -delta > purchase.totalRepaymentSen { throw RepositoryError.invalidPayLater(.reductionTooLarge) }

        let label = "\(purchase.merchant ?? purchase.item) \(adjustment.kind.title.lowercased())"
        let draft = TransactionDraft(
            type: delta < 0 ? .refund : .expense, amountSen: Int(delta.magnitude), occurredAt: adjustment.date,
            accountID: purchase.accountID, categoryID: purchase.categoryID, merchant: label, note: adjustment.note,
            linkedTransactionID: delta < 0 ? purchase.expenseTransactionID : nil)
        try checkDraft(draft)
        adjustment.transactionID = insertConfirmedTransaction(draft).id
        purchase.adjustments.append(adjustment)
        purchase.updatedAt = now()
        model.update(from: purchase)
        do { try commit() } catch { context.rollback(); throw error }
    }

    func deletePayLaterAdjustment(purchaseID: UUID, adjustmentID: UUID) throws {
        guard let model = try payLaterPurchaseModels().first(where: { $0.id == purchaseID }) else { throw RepositoryError.notFound }
        var purchase = model.value
        guard let adjustment = purchase.adjustments.first(where: { $0.id == adjustmentID }) else { throw RepositoryError.notFound }
        if let id = adjustment.transactionID, let transaction = try transactionModel(id) { context.delete(transaction) }
        purchase.adjustments.removeAll { $0.id == adjustmentID }
        purchase.updatedAt = now()
        model.update(from: purchase)
        try commit()
    }

    /// A confirmed late charge joins the overdue bill it belongs to.
    func confirmLateCharge(accountID: UUID, billDueDate: Date, amountSen: Int) throws {
        let purchase = PayLaterPurchase(
            accountID: accountID, item: "Late charge", purchaseDate: billDueDate, originalPriceSen: amountSen,
            tenure: 1, method: .confirmedTotal,
            schedule: [PayLaterInstalment(number: 1, dueDate: billDueDate, amountSen: amountSen)], isCharge: true)
        try savePayLaterPurchase(purchase)
    }

    // MARK: Payments

    /// One transfer from the paying account into the PayLater account: it lowers that account's balance and the
    /// debt once, and is not spending (the purchase already was). Edit or delete it like any transfer.
    /// `purchaseID` and `instalment` aim the payment at one plan or instalment before the oldest unpaid one.
    @discardableResult
    func recordPayLaterPayment(accountID: UUID, fromAccountID: UUID, amountSen: Int, date: Date, note: String?,
                               purchaseID: UUID? = nil, instalment: Int? = nil, checkRepeat: Bool = true) throws -> Transaction {
        guard try payLaterAccountModel(accountID) != nil else { throw RepositoryError.invalidPayLater(.notPayLaterAccount) }
        guard let source = try accountModel(fromAccountID), source.providerRaw != Provider.paylater.rawValue else {
            throw RepositoryError.invalidPayLater(.downPaymentAccount)
        }
        let stamp = now()
        // A double tap or a repeated save must not pay twice.
        if checkRepeat, try allTransactionModels().contains(where: {
            $0.typeRaw == TransactionType.transfer.rawValue && $0.statusRaw == TransactionStatus.confirmed.rawValue
                && $0.accountID == fromAccountID && $0.destinationAccountID == accountID && $0.amountSen == amountSen
                && $0.payLaterPurchaseID == purchaseID && $0.payLaterInstalment == instalment
                && abs($0.createdAt.timeIntervalSince(stamp)) < 120
        }) { throw RepositoryError.duplicatePayment }
        let accountName = try accountModel(accountID)?.name
        let planName = try purchaseID.flatMap { id in try payLaterPurchaseModels().first { $0.id == id }?.item }
        let draft = TransactionDraft(type: .transfer, amountSen: amountSen, occurredAt: date, accountID: fromAccountID,
                                     destinationAccountID: accountID,
                                     merchant: planName.map { "\($0) payment" } ?? accountName.map { "\($0) payment" },
                                     note: note, paymentMethod: .bankTransfer)
        try checkDraft(draft)
        let transaction = Transaction(
            id: UUID(), type: .transfer, amountSen: amountSen, occurredAt: date, accountID: fromAccountID,
            destinationAccountID: accountID, merchant: clean(draft.merchant), note: clean(note), source: .manual,
            status: .confirmed, paymentMethod: .bankTransfer, createdAt: stamp, updatedAt: stamp,
            payLaterPurchaseID: purchaseID, payLaterInstalment: instalment)
        context.insert(TransactionModel(transaction))
        try commit()
        return transaction
    }

    // MARK: Bills checklist

    /// Ticks one instalment in Bills: reminder-only plans mark it paid; others record its remaining amount
    /// as a payment from the plan's paying account.
    func tickPayLaterInstalment(purchaseID: UUID, number: Int, on date: Date? = nil) throws {
        guard let model = try payLaterPurchaseModels().first(where: { $0.id == purchaseID }) else { throw RepositoryError.notFound }
        var purchase = model.value
        if purchase.paymentMode == .reminder {
            guard !purchase.reminderPaidNumbers.contains(number) else { return }
            purchase.reminderPaidNumbers.append(number)
            purchase.updatedAt = now()
            model.update(from: purchase)
            try commit()
            return
        }
        guard let from = purchase.paidFromAccountID else { throw RepositoryError.invalidPayLater(.needsPayingAccount) }
        guard let line = try payLaterLedger().lines(for: purchaseID).first(where: { $0.number == number }),
              line.remainingSen > 0 else { return }
        try recordPayLaterPayment(accountID: purchase.accountID, fromAccountID: from, amountSen: line.remainingSen,
                                  date: date ?? now(), note: nil, purchaseID: purchaseID, instalment: number)
    }

    /// Reopens a ticked instalment: removes the reminder tick or the payments made for that instalment.
    func untickPayLaterInstalment(purchaseID: UUID, number: Int) throws {
        guard let model = try payLaterPurchaseModels().first(where: { $0.id == purchaseID }) else { throw RepositoryError.notFound }
        var purchase = model.value
        if purchase.reminderPaidNumbers.contains(number) {
            purchase.reminderPaidNumbers.removeAll { $0 == number }
            purchase.updatedAt = now()
            model.update(from: purchase)
            try commit()
            return
        }
        if number <= purchase.paidBeforeCount { throw RepositoryError.invalidPayLater(.paidBeforeTracking) }
        let payments = try allTransactionModels().filter {
            $0.payLaterPurchaseID == purchaseID && $0.payLaterInstalment == number
                && $0.statusRaw == TransactionStatus.confirmed.rawValue
        }
        guard !payments.isEmpty else { throw RepositoryError.invalidPayLater(.paidElsewhere) }
        for payment in payments { context.delete(payment) }
        try commit()
    }

    /// Records automatic plan payments due from the day the plan was added up to today, once each.
    func generateDuePayLaterPayments() throws {
        let today = Ledger.calendar.startOfDay(for: now())
        let models = try payLaterPurchaseModels().filter {
            $0.tracksInBills && $0.paymentModeRaw == SubscriptionPayment.automatic.rawValue && $0.paidFromAccountID != nil
        }
        guard !models.isEmpty else { return }
        for model in models {
            var purchase = model.value
            guard let from = purchase.paidFromAccountID else { continue }
            let start = max(Ledger.calendar.startOfDay(for: purchase.createdAt),
                            purchase.autoProcessedThrough.flatMap { Ledger.calendar.date(byAdding: .day, value: 1, to: $0) } ?? .distantPast)
            for line in try payLaterLedger().lines(for: purchase.id)
            where line.remainingSen > 0 && line.dueDate >= start && line.dueDate <= today {
                try recordPayLaterPayment(accountID: purchase.accountID, fromAccountID: from, amountSen: line.remainingSen,
                                          date: line.dueDate, note: nil, purchaseID: purchase.id,
                                          instalment: line.number, checkRepeat: false)
            }
            purchase.autoProcessedThrough = today
            model.update(from: purchase)
            try commit()
        }
    }

    /// Settles a plan early for the amount the lender quoted. A lower quote becomes an early-settlement rebate
    /// on future instalments, a higher one a fee correction, then one payment clears the rest.
    func settlePayLaterPurchase(purchaseID: UUID, quotedSen: Int, date: Date, fromAccountID: UUID) throws {
        guard let model = try payLaterPurchaseModels().first(where: { $0.id == purchaseID }) else { throw RepositoryError.notFound }
        let purchase = model.value
        let remaining = try payLaterLedger().remainingSen(for: purchaseID)
        guard quotedSen > 0 || remaining > 0 else { throw RepositoryError.invalidPayLater(.noChange) }
        if quotedSen != remaining {
            try addPayLaterAdjustment(purchaseID: purchaseID, PayLaterAdjustment(
                kind: .feeCorrection, date: date, principalDeltaSen: 0, feeDeltaSen: quotedSen - remaining,
                note: "Early settlement quote"))
        }
        if quotedSen > 0 {
            try recordPayLaterPayment(accountID: purchase.accountID, fromAccountID: fromAccountID, amountSen: quotedSen,
                                      date: date, note: "Settled in full", purchaseID: purchaseID)
        }
    }

    // MARK: Helpers

    private func upsertExpense(id: UUID?, amountSen: Int, date: Date, accountID: UUID, categoryID: UUID?,
                               merchant: String?, note: String?) throws -> UUID {
        let draft = TransactionDraft(type: .expense, amountSen: amountSen, occurredAt: date, accountID: accountID,
                                     categoryID: categoryID, merchant: merchant, note: note)
        try checkDraft(draft, editing: id)
        if let id, let model = try transactionModel(id) {
            model.typeRaw = TransactionType.expense.rawValue
            model.amountSen = amountSen
            model.occurredAt = date
            model.accountID = accountID
            model.categoryID = categoryID
            model.categoryIsAutomatic = categoryID.map { _ in false }
            model.merchant = clean(merchant)
            model.note = clean(note)
            model.statusRaw = TransactionStatus.confirmed.rawValue
            model.updatedAt = now()
            return id
        }
        return insertConfirmedTransaction(draft).id
    }

    private func categoryExists(_ id: UUID) throws -> Bool {
        try context.fetch(FetchDescriptor<CategoryModel>()).contains { $0.id == id }
    }
}
