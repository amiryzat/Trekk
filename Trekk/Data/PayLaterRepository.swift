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
        let purchases = try payLaterPurchases()
        return PayLaterLedger(purchases: purchases, payments: PayLaterLedger.payments(
            from: try transactions(), purchases: purchases, accountIDs: Set(accounts.map(\.id))))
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

    /// One month's bill on a running balance. It counts as spending when it is paid. `editing` changes that bill
    /// and keeps the payments made for it.
    @discardableResult
    func addStatement(accountID: UUID, balanceSen: Int, dueDate: Date, paidFromAccountID: UUID?,
                      tracksInBills: Bool, paymentMode: SubscriptionPayment, editing: PayLaterPurchase? = nil) throws -> PayLaterPurchase {
        var statement = editing ?? PayLaterPurchase(accountID: accountID, item: "", purchaseDate: now(),
                                                    originalPriceSen: 0, tenure: 1, method: .confirmedTotal, schedule: [])
        statement.item = "\(PayLaterFormat.monthTitle(dueDate)) bill"
        statement.originalPriceSen = balanceSen
        statement.schedule = [PayLaterInstalment(number: 1, dueDate: dueDate, amountSen: balanceSen)]
        statement.chargeMode = .none
        statement.paidFromAccountID = paidFromAccountID
        statement.tracksInBills = tracksInBills
        // Bills change each month, so they are never paid automatically.
        statement.paymentMode = paymentMode == .automatic ? .onCheck : paymentMode
        return try savePayLaterPurchase(statement)
    }

    func uniqueAccountName(_ base: String) throws -> String {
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
        // Adding a plan is not spending: each instalment becomes an expense when it is paid. An expense written
        // for the whole plan by an earlier build is removed here.
        if let id = purchase.expenseTransactionID {
            for refund in try allTransactionModels() where refund.linkedTransactionID == id { refund.linkedTransactionID = nil }
            if let model = try transactionModel(id) { context.delete(model) }
            purchase.expenseTransactionID = nil
        }
        // A down payment is money that left an account at checkout, so it is spending on the purchase date.
        if purchase.downPaymentSen > 0, let from = purchase.downPaymentAccountID {
            purchase.downPaymentTransactionID = try upsertExpense(
                id: purchase.downPaymentTransactionID, amountSen: purchase.downPaymentSen, date: purchase.purchaseDate,
                accountID: from, pick: purchase.pick, merchant: title, note: "Down payment")
        } else if let id = purchase.downPaymentTransactionID {
            if let model = try transactionModel(id) { context.delete(model) }
            purchase.downPaymentTransactionID = nil
        }
        // Payments made for the plan follow its category. A plan that never had one leaves theirs alone.
        for payment in try allTransactionModels() where payment.payLaterPurchaseID == purchase.id
            && (purchase.categoryID != nil || existing?.categoryID != nil)
            && payment.typeRaw == TransactionType.expense.rawValue
            // A subcategory the user gave one payment stays until the plan's own changes.
            && (payment.categoryID != purchase.categoryID || existing?.value.pick != purchase.pick && payment.pick != purchase.pick) {
            payment.take(purchase.pick)
            payment.categoryIsAutomatic = nil
            payment.updatedAt = stamp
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
        // The plan may be what was missing to explain a payment that is already there.
        try combinePlanPayments()
        return purchase
    }

    /// Removes the plan. Its payments and down payment stay in Transactions, since that money really left the
    /// account; they are only unlinked. Records written by earlier builds for the whole plan are removed.
    func deletePayLaterPurchase(id: UUID) throws {
        guard let model = try payLaterPurchaseModels().first(where: { $0.id == id }) else { throw RepositoryError.notFound }
        let purchase = model.value
        // Refunds link to the expense, so they go first.
        for transactionID in purchase.adjustments.compactMap(\.transactionID) + [purchase.expenseTransactionID].compactMap({ $0 }) {
            if let transaction = try transactionModel(transactionID) { context.delete(transaction) }
        }
        let stamp = now()
        for payment in try allTransactionModels() where payment.payLaterPurchaseID == id {
            payment.payLaterPurchaseID = nil
            payment.payLaterInstalment = nil
            payment.updatedAt = stamp
        }
        for payment in try allTransactionModels() where payment.value.planParts.contains(where: { $0.purchaseID == id }) {
            try unlinkMatched(payment, plan: id)
        }
        context.delete(model)
        try commit()
    }

    /// Records a refund, cancellation or fee correction. It changes what is still owed, not past spending.
    func addPayLaterAdjustment(purchaseID: UUID, _ input: PayLaterAdjustment) throws {
        guard let model = try payLaterPurchaseModels().first(where: { $0.id == purchaseID }) else { throw RepositoryError.notFound }
        try adjust(model, input)
        do { try commit() } catch { context.rollback(); throw error }
    }

    /// Without saving, so that what belongs to it can go into the same save.
    private func adjust(_ model: PayLaterPurchaseModel, _ input: PayLaterAdjustment) throws {
        var purchase = model.value
        var adjustment = input
        adjustment.note = clean(adjustment.note)
        let delta = adjustment.totalDeltaSen
        guard delta != 0 else { throw RepositoryError.invalidPayLater(.noChange) }
        guard delta.magnitude <= UInt(Money.maxSen) else { throw RepositoryError.invalidPayLater(.amountTooLarge) }
        if delta < 0, -delta > purchase.totalRepaymentSen { throw RepositoryError.invalidPayLater(.reductionTooLarge) }

        // Only the schedule changes: nothing was spent until instalments are paid. Money a provider sends back
        // to a bank account is recorded as income or a refund there by the user.
        adjustment.transactionID = nil
        purchase.adjustments.append(adjustment)
        purchase.updatedAt = now()
        model.update(from: purchase)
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
        // A second tap must not charge the bill twice.
        guard try !payLaterPurchases().contains(where: {
            $0.isCharge && $0.accountID == accountID && $0.schedule.first.map { Ledger.startOfMonth(containing: $0.dueDate) } == Ledger.startOfMonth(containing: billDueDate)
        }) else { return }
        let purchase = PayLaterPurchase(
            accountID: accountID, item: "Late charge", purchaseDate: billDueDate, originalPriceSen: amountSen,
            tenure: 1, method: .confirmedTotal,
            schedule: [PayLaterInstalment(number: 1, dueDate: billDueDate, amountSen: amountSen)], isCharge: true)
        try savePayLaterPurchase(purchase)
    }

    // MARK: Payments

    /// A repayment is an expense from the paying account, in the plan's category: that is when the purchase
    /// counts as spending, once. A payment for the whole bill is split per plan, oldest instalment first.
    /// `purchaseID` and `instalment` aim it at one plan or instalment. Edit or delete it like any expense.
    /// With `logged: .ask` it throws `LoggedPaymentFound` when the payment may already be in Transactions, by itself or as part
    /// of one payment to the lender for several instalments (`PlanPayments`).
    @discardableResult
    func recordPayLaterPayment(accountID: UUID, fromAccountID: UUID, amountSen: Int, date: Date, note: String?,
                               purchaseID: UUID? = nil, instalment: Int? = nil, checkRepeat: Bool = true,
                               stableName: String? = nil, logged: LoggedPaymentFound.Answer = .another) throws -> Transaction {
        guard let provider = try payLaterAccountModel(accountID)?.value.provider else { throw RepositoryError.invalidPayLater(.notPayLaterAccount) }
        guard let source = try accountModel(fromAccountID), source.providerRaw != Provider.paylater.rawValue else {
            throw RepositoryError.invalidPayLater(.downPaymentAccount)
        }
        guard amountSen > 0, amountSen <= Money.maxSen else { throw RepositoryError.invalid([.amountNotPositive]) }
        let purchases = try payLaterPurchases().filter { $0.accountID == accountID }
        let stamp = now()
        // A double tap or a repeated save must not pay twice.
        if checkRepeat {
            let planIDs = Set(purchases.map(\.id))
            let recent = try allTransactionModels().filter {
                $0.statusRaw == TransactionStatus.confirmed.rawValue && $0.accountID == fromAccountID
                    && $0.payLaterPurchaseID.map(planIDs.contains) == true && abs($0.createdAt.timeIntervalSince(stamp)) < 120
            }
            let same = purchaseID == nil
                ? recent.reduce(0) { $0 + ($1.amountSen ?? 0) } == amountSen
                : recent.contains { $0.payLaterPurchaseID == purchaseID && $0.payLaterInstalment == instalment && $0.amountSen == amountSen }
            if same { throw RepositoryError.duplicatePayment }
        }

        var parts: [(purchase: PayLaterPurchase, instalment: Int?, sen: Int)] = []
        if let purchaseID {
            guard let purchase = purchases.first(where: { $0.id == purchaseID }) else { throw RepositoryError.notFound }
            parts = [(purchase, instalment, amountSen)]
        } else {
            let lines = try payLaterLedger().lines.filter { $0.accountID == accountID && $0.remainingSen > 0 }
                .sorted { $0.dueDate == $1.dueDate ? $0.number < $1.number : $0.dueDate < $1.dueDate }
            var left = amountSen
            for line in lines where left > 0 {
                guard let purchase = purchases.first(where: { $0.id == line.purchaseID }) else { continue }
                let take = min(left, line.remainingSen)
                if let index = parts.firstIndex(where: { $0.purchase.id == purchase.id }) {
                    parts[index].sen += take
                } else {
                    parts.append((purchase, nil, take))
                }
                left -= take
            }
            // Paying more than is owed: the rest sits with the latest plan as credit.
            if left > 0 {
                guard let latest = parts.last?.purchase ?? purchases.max(by: { $0.purchaseDate < $1.purchaseDate }) else {
                    throw RepositoryError.invalidPayLater(.noChange)
                }
                if let index = parts.firstIndex(where: { $0.purchase.id == latest.id }) { parts[index].sen += left }
                else { parts.append((latest, nil, left)) }
            }
        }

        switch logged {
        case .another:
            // The user said that none of these is it, so Trekk must not put it there by itself either.
            if checkRepeat {
                for row in PlanPayments.offers(amountSen, provider: provider, from: fromAccountID, on: date, in: try transactions()) where row.extra.plans == nil {
                    guard let model = try transactionModel(row.id) else { continue }
                    var extra = model.details
                    extra.plans = []
                    model.extraData = extra.stored
                    model.updatedAt = stamp
                }
            }
        case .ask:
            try askAboutLogged(amountSen, provider, from: fromAccountID, on: date, exact: parts.count > 1 || canMatch(parts[0].purchase, instalment))
        case .this(let id):
            guard let model = try transactionModel(id) else { throw RepositoryError.notFound }
            let isExact = !LoggedPaymentFound.candidates(amountSen, from: fromAccountID, on: date, in: [model.value]).isEmpty
            guard isExact, parts.count == 1 else {
                let covered = PlanPayments.parts(amountSen, purchaseID: purchaseID, instalment: instalment,
                                                 lines: try payLaterLedger().lines.filter { $0.accountID == accountID })
                guard !covered.isEmpty, isExact || !PlanPayments.offers(amountSen, provider: provider, from: fromAccountID, on: date, in: [model.value]).isEmpty
                else { throw RepositoryError.notFound }
                store(PlanPayments.link(model.value, covered, purchases), in: model)
                try commit()
                return model.value
            }
            guard try canMatch(parts[0].purchase, instalment) else { throw RepositoryError.notFound }
            let part = parts[0]
            model.payLaterPurchaseID = part.purchase.id
            if part.purchase.categoryID != nil {
                // One already in the plan's category keeps the subcategory it has.
                if model.categoryID != part.purchase.categoryID || part.purchase.pick.detail != nil { model.take(part.purchase.pick) }
                model.categoryIsAutomatic = false
            }
            var extra = model.details
            extra.matchedPayment = part.instalment ?? 0
            model.extraData = extra.stored
            model.updatedAt = stamp
            try commit()
            return model.value
        }

        let accountName = try accountModel(accountID)?.name
        var last: Transaction?
        do {
            for part in parts {
                let draft = TransactionDraft(type: .expense, amountSen: part.sen, occurredAt: date, accountID: fromAccountID,
                                             categoryID: part.purchase.categoryID,
                                             merchant: part.purchase.item,
                                             note: clean(note) ?? accountName.map { "\($0) instalment" })
                try checkDraft(draft)
                let transaction = Transaction(
                    id: try stableName.map(freeID) ?? UUID(), type: .expense, amountSen: part.sen, occurredAt: date, accountID: fromAccountID,
                    categoryID: draft.categoryID, merchant: clean(draft.merchant), note: clean(draft.note), source: .manual,
                    status: .confirmed, createdAt: stamp, updatedAt: stamp,
                    categoryIsAutomatic: draft.categoryID.map { _ in false },
                    payLaterPurchaseID: part.purchase.id, payLaterInstalment: part.instalment)
                let model = TransactionModel(transaction)
                model.take(part.purchase.pick)
                context.insert(model)
                last = model.value
            }
            guard let last else { throw RepositoryError.invalidPayLater(.noChange) }
            try commit()
            return last
        } catch { context.rollback(); throw error }  // all parts of a payment, or none
    }

    /// An older app version counts a matched payment towards the plan's first unpaid instalment. On an automatic plan it
    /// would then pay a later one again by itself.
    private func canMatch(_ purchase: PayLaterPurchase, _ instalment: Int?) throws -> Bool {
        guard purchase.paymentMode == .automatic, let instalment else { return true }
        return try payLaterLedger().lines(for: purchase.id).first { $0.remainingSen > 0 }?.number == instalment
    }

    /// `exact`: whether a row of just this amount may be it.
    private func askAboutLogged(_ amountSen: Int, _ provider: PayLaterProvider, from accountID: UUID, on date: Date, exact: Bool) throws {
        let all = try transactions()
        let same = exact ? LoggedPaymentFound.candidates(amountSen, from: accountID, on: date, in: all) : []
        let shared = PlanPayments.offers(amountSen, provider: provider, from: accountID, on: date, in: all)
            .filter { row in row.freeSen != amountSen || !row.planParts.isEmpty }
        let found = try (same + shared).filter { try !isPayLaterRecord($0.id) }
        if !found.isEmpty { throw LoggedPaymentFound(payments: Array(found.prefix(3)), amountSen: amountSen) }
    }

    private func store(_ payment: Transaction, in model: TransactionModel) {
        model.payLaterPurchaseID = payment.payLaterPurchaseID
        model.categoryID = payment.categoryID
        model.categoryIsAutomatic = payment.categoryIsAutomatic
        model.extraData = payment.extra.stored
        model.updatedAt = now()
    }

    /// Ticks the instalments that a payment from the bank covered. See `PlanPayments`. Runs after every alert and sync, when
    /// Trekk opens and when a plan is saved, because either can come last.
    @discardableResult
    func combinePlanPayments() throws -> [PlanPayments.Match] {
        let purchases = try payLaterPurchases()
        guard !purchases.isEmpty else { return [] }
        let matches = PlanPayments.find(try transactions(), purchases: purchases, accounts: try payLaterAccounts())
        guard !matches.isEmpty else { return [] }
        let untold = untoldPlanPayments().map(\.id.uuidString)  // before they change
        for match in matches {
            guard let model = try transactionModel(match.payment) else { continue }
            store(PlanPayments.link(model.value, match.parts, purchases), in: model)
            for id in match.replaced { if let recorded = try transactionModel(id) { context.delete(recorded) } }
        }
        do { try commit() } catch { context.rollback(); throw error }
        defaults.set(untold + matches.map(\.payment.uuidString), forKey: Self.untoldKey)
        return matches
    }

    private static let untoldKey = "trekk.planTicks.untold"

    /// Payments whose instalments Trekk ticked by itself, until this phone has told the user.
    func untoldPlanPayments() -> [Transaction] {
        let all = (try? transactions()) ?? []
        // The first time: what was ticked before Trekk said so.
        let ids = defaults.stringArray(forKey: Self.untoldKey).map(Set.init) ?? Set(all.filter { !$0.planParts.isEmpty }.map(\.id.uuidString))
        defaults.set(Array(ids), forKey: Self.untoldKey)
        return all.filter { ids.contains($0.id.uuidString) && (!$0.planParts.isEmpty || $0.extra.matchedPayment != nil) }
    }

    func toldPlanPayments(_ ids: [UUID]) {
        let told = Set(ids.map(\.uuidString))
        defaults.set((defaults.stringArray(forKey: Self.untoldKey) ?? []).filter { !told.contains($0) }, forKey: Self.untoldKey)
    }

    /// Takes the instalments off again. The payments stay, and Trekk doesn't tick by them again.
    func undoPlanTicks(_ ids: [UUID]) throws {
        // One that no longer covers anything would be deleted instead.
        for payment in untoldPlanPayments() where ids.contains(payment.id) { try reversePayLaterPayment(id: payment.id) }
        toldPlanPayments(ids)
    }

    /// Takes a payment back. One that was already in Transactions when it was linked stays there. With a `plan`, a payment
    /// for several instalments only loses that plan's.
    func reversePayLaterPayment(id: UUID, plan: UUID? = nil) throws {
        guard let model = try transactionModel(id) else { throw RepositoryError.notFound }
        guard try unlinkMatched(model, plan: plan) else { return try deleteTransaction(id: id) }
        try commit()
    }

    /// Takes instalments off a payment that stays in Transactions. False for one that Trekk recorded itself.
    @discardableResult
    private func unlinkMatched(_ model: TransactionModel, plan: UUID? = nil, number: Int? = nil) throws -> Bool {
        var extra = model.details
        if extra.plans?.isEmpty == false {
            extra.plans?.removeAll { (plan == nil || $0.purchaseID == plan) && (number == nil || $0.instalment == number) }
        } else {
            guard extra.matchedPayment != nil else { return false }
            extra.matchedPayment = nil
            // Without a list, Trekk would put it back by itself.
            if let account = try payLaterPurchases().first(where: { $0.id == model.payLaterPurchaseID })?.accountID,
               try payLaterAccountModel(account)?.value.provider.isNamed(in: model.value.detectedName) == true { extra.plans = [] }
            model.payLaterPurchaseID = nil
        }
        model.extraData = extra.stored
        model.updatedAt = now()
        return true
    }

    /// Moves data written by builds before 65 to the pay-as-you-go model, once: removes the whole-plan expenses
    /// and adjustment records, and turns transfers into PayLater accounts into expenses for the plan they paid.
    func migratePayLaterToPaidAsSpent() throws {
        let key = "trekk.didMigratePayLaterToPaidAsSpent"
        guard !defaults.bool(forKey: key) else { return }
        let models = try payLaterPurchaseModels()
        let profiles = Set(try payLaterAccounts().map(\.id))
        let transactions = try allTransactionModels()
        let stamp = now()
        for model in models {
            var purchase = model.value
            let legacy = Set(purchase.adjustments.compactMap(\.transactionID) + [purchase.expenseTransactionID].compactMap { $0 })
            for transaction in transactions where legacy.contains(transaction.id) { context.delete(transaction) }
            purchase.expenseTransactionID = nil
            purchase.adjustments = purchase.adjustments.map { var a = $0; a.transactionID = nil; return a }
            model.update(from: purchase)
        }
        let purchases = models.map(\.value)
        for transfer in transactions where transfer.typeRaw == TransactionType.transfer.rawValue
            && transfer.destinationAccountID.map(profiles.contains) == true {
            let account = transfer.destinationAccountID
            let plan = purchases.first { $0.id == transfer.payLaterPurchaseID }
                ?? purchases.filter { $0.accountID == account }.min { $0.purchaseDate < $1.purchaseDate }
            guard let plan else { continue }
            transfer.typeRaw = TransactionType.expense.rawValue
            transfer.destinationAccountID = nil
            transfer.take(plan.pick)
            transfer.categoryIsAutomatic = nil
            transfer.payLaterPurchaseID = plan.id
            transfer.merchant = plan.merchant ?? plan.item
            transfer.paymentMethodRaw = nil
            transfer.updatedAt = stamp
        }
        try commit()
        defaults.set(true, forKey: key)
    }

    // MARK: Bills checklist

    /// Ticks one instalment in Bills: reminder-only plans mark it paid; others record its remaining amount
    /// as a payment from the plan's paying account.
    func tickPayLaterInstalment(purchaseID: UUID, number: Int, on date: Date? = nil, logged: LoggedPaymentFound.Answer = .another) throws {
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
                                  date: date ?? now(), note: nil, purchaseID: purchaseID, instalment: number, logged: logged)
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
            $0.statusRaw == TransactionStatus.confirmed.rawValue
                && ($0.payLaterPurchaseID == purchaseID && $0.value.paidInstalment == number
                    || $0.value.planParts.contains { $0.purchaseID == purchaseID && $0.instalment == number })
        }
        guard !payments.isEmpty else { throw RepositoryError.invalidPayLater(.paidElsewhere) }
        for payment in payments where try !unlinkMatched(payment, plan: purchaseID, number: number) { context.delete(payment) }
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
                                          instalment: line.number, checkRepeat: false,
                                          stableName: "paylater|\(purchase.id)|\(line.number)")
            }
            purchase.autoProcessedThrough = today
            model.update(from: purchase)
            try commit()
        }
    }

    /// Settles a plan early for the amount the lender quoted. A lower quote becomes an early-settlement rebate
    /// on future instalments, a higher one a fee correction, then one payment clears the rest.
    func settlePayLaterPurchase(purchaseID: UUID, quotedSen: Int, date: Date, fromAccountID: UUID,
                                logged: LoggedPaymentFound.Answer = .another) throws {
        guard let model = try payLaterPurchaseModels().first(where: { $0.id == purchaseID }) else { throw RepositoryError.notFound }
        let accountID = model.value.accountID
        let remaining = try payLaterLedger().remainingSen(for: purchaseID)
        guard quotedSen > 0 || remaining > 0 else { throw RepositoryError.invalidPayLater(.noChange) }
        if case .ask = logged, quotedSen > 0, let provider = try payLaterAccountModel(accountID)?.value.provider {
            try askAboutLogged(quotedSen, provider, from: fromAccountID, on: date, exact: true)
        }
        // One save: a payment that is refused must not leave its fee correction behind.
        do {
            if quotedSen != remaining {
                try adjust(model, PayLaterAdjustment(kind: .feeCorrection, date: date, principalDeltaSen: 0, feeDeltaSen: quotedSen - remaining,
                                                     note: "Early settlement quote"))
            }
            if quotedSen > 0 {
                try recordPayLaterPayment(accountID: accountID, fromAccountID: fromAccountID, amountSen: quotedSen,
                                          date: date, note: "Settled in full", purchaseID: purchaseID, logged: logged)
            } else { try commit() }
        } catch { context.rollback(); throw error }
    }

    // MARK: Helpers

    private func upsertExpense(id: UUID?, amountSen: Int, date: Date, accountID: UUID, pick: CategoryPick,
                               merchant: String?, note: String?) throws -> UUID {
        var extra = TransactionExtra()
        extra.take(pick)
        let draft = TransactionDraft(type: .expense, amountSen: amountSen, occurredAt: date, accountID: accountID,
                                     categoryID: pick.categoryID, merchant: merchant, note: note, extra: extra)
        try checkDraft(draft, editing: id)
        if let id, let model = try transactionModel(id) {
            model.typeRaw = TransactionType.expense.rawValue
            model.amountSen = amountSen
            model.occurredAt = date
            model.accountID = accountID
            if model.pick != pick { model.take(pick) }
            model.categoryIsAutomatic = pick.categoryID.map { _ in false }
            try rename(model, to: merchant, learning: false)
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
