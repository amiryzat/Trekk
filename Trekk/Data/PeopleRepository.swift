import Foundation
import SwiftData

extension TransactionModel {
    var details: TransactionExtra { .read(extraData) }

    var pick: CategoryPick { CategoryPick(categoryID, details) }
    /// The category with its subcategory, or neither.
    func take(_ pick: CategoryPick?) {
        categoryID = pick?.categoryID
        let old = details
        var extra = old
        extra.take(pick)
        if extra != old { extraData = extra.stored }
    }
}

/// Debts and bill splits. Money that moves is always an ordinary transaction, written in the same save as the debt or
/// split it belongs to. The same rules as Android's `PeopleRepository.kt`; change both.
extension Repository {
    private func item<T: SyncedItem>(_ id: UUID?, _ type: T.Type) throws -> T? {
        guard let id else { return nil }
        return try items(type).first { $0.id == id }
    }

    private func checkAmount(_ sen: Int) throws {
        if sen <= 0 { throw RepositoryError.invalid([.amountNotPositive]) }
        if sen > Money.maxSen { throw RepositoryError.invalid([.amountTooLarge]) }
    }

    // MARK: Paybacks

    func paybacks() throws -> PaybackLedger {
        let payments = try items(BillPayment.self)
        return PaybackLedger(debts: try items(Debt.self), bills: try items(SharedBill.self).map { $0.including(payments) },
                             payments: try items(PersonPayment.self), transactions: try transactions())
    }

    /// Finance with one of the subcategories Paybacks fills in.
    private func financePick(_ detail: String) throws -> CategoryPick? { try categories().pick(named: "Finance", detail: detail) }

    /// A payment that is already in Transactions, such as one a bank alert logged, when it can still become a part of Paybacks.
    private func freeRow(_ id: UUID, _ type: TransactionType) throws -> TransactionModel {
        guard let row = try transactionModel(id), row.value.availableForSplit, row.typeRaw == type.rawValue, try !isPayLaterRecord(id) else {
            throw PeopleProblem("That transaction changed. Choose it again.")
        }
        return row
    }

    /// From now on it only moves its account. Doesn't save.
    private func link(_ row: TransactionModel, as detail: String, _ change: (inout TransactionExtra) -> Void) throws {
        let before = row.categoryID == nil || row.categoryIsAutomatic == true ? nil : row.pick
        if let pick = try financePick(detail) { row.take(pick); row.categoryIsAutomatic = false }
        var extra = row.details
        extra.before = before
        extra.leftOut = true
        extra.linkedPerson = true
        extra.notPayback = nil
        change(&extra)
        row.extraData = extra.stored
        row.updatedAt = now()
    }

    /// It counts normally again, and Trekk doesn't link it by itself any more. Doesn't save.
    private func unlink(_ row: TransactionModel) throws {
        var extra = row.details
        let before = extra.before, wasFilledIn = [CategoryRules.repayment, CategoryRules.lending].contains(extra.detail)
        extra.notPayback = true; extra.before = nil; extra.leftOut = nil; extra.linkedPerson = nil; extra.personID = nil; extra.person = nil; extra.debtID = nil
        row.extraData = extra.stored
        if wasFilledIn, let before, try categories().contains(where: { $0.id == before.categoryID }) {
            row.take(before)
        } else if wasFilledIn {
            row.take(nil)  // or the suggestion finds this row itself
            let pick = try suggestedCategory(for: extra.detected ?? row.merchant, note: row.note, type: row.value.type)
            row.take(pick)
            row.categoryIsAutomatic = pick.map { _ in true }
        }
        row.updatedAt = now()
    }

    /// What one of them paid the other, for whatever is open between them: a payment that is in Transactions already, a new one
    /// in an account, or one outside Trekk.
    func settleUp(with person: String, incoming: Bool, amountSen: Int, date: Date, accountID: UUID?, transactionID: UUID? = nil) throws {
        let payee = try paybacks().payee(named: try validName(person, existing: []))
        let type: TransactionType = incoming ? .income : .expense
        if let transactionID {
            try link(try freeRow(transactionID, type), as: CategoryRules.repayment) { $0.personID = payee.id; $0.person = payee.name }
            return try commit()
        }
        try checkAmount(amountSen)
        guard let accountID else {
            return try save(PersonPayment(personID: payee.id, person: payee.name, incoming: incoming, amountSen: amountSen, date: date))
        }
        var extra = TransactionExtra(leftOut: true, personID: payee.id, person: payee.name)
        let pick = try financePick(CategoryRules.repayment)
        extra.take(pick)
        try addTransaction(TransactionDraft(type: type, amountSen: amountSen, occurredAt: date, accountID: accountID, categoryID: pick?.categoryID,
                                            merchant: payee.name, note: "Paid back", extra: extra))
    }

    // MARK: The bank's alerts

    /// The bank's payments of the last week that may belong to somebody in Paybacks (`PaybackMatch`).
    func paybackMatches() throws -> [PaybackMatch.Match] {
        let all = try transactions(), since = now().addingTimeInterval(-7 * PaybackMatch.day)
        let fresh = try all.filter { t in
            guard t.source == .notification, t.extra.notPayback != true, t.availableForSplit, t.occurredAt! > since else { return false }
            return try !all.contains { $0.linkedTransactionID == t.id } && !isPayLaterRecord(t.id)
        }
        guard !fresh.isEmpty else { return [] }
        return PaybackMatch.find(fresh, ledger: try paybacks(), outside: try items(PersonPayment.self), all: all)
    }

    private static let untoldPaybacksKey = "trekk.paybacks.untold"
    private var untoldPaybackIDs: [String] {
        get { defaults.stringArray(forKey: Self.untoldPaybacksKey) ?? [] }
        set { defaults.set(newValue, forKey: Self.untoldPaybacksKey) }
    }

    /// Links the payments that surely paid somebody back. Runs after every alert and sync and when Trekk opens, because what
    /// it pays can be recorded last.
    @discardableResult
    func matchPaybacks() throws -> [UUID] {
        var linked: [UUID] = []
        while let match = try paybackMatches().first(where: \.sure) {
            try settleUp(with: match.person.name, incoming: match.incoming, amountSen: 0, date: now(), accountID: nil, transactionID: match.payment.id)
            untoldPaybackIDs.append(match.payment.id.uuidString)
            linked.append(match.payment.id)
        }
        return linked
    }

    /// Those Trekk linked by itself, until this phone has told the user.
    func untoldPaybacks() -> [Transaction] {
        let ids = Set(untoldPaybackIDs)
        guard !ids.isEmpty else { return [] }
        return ((try? transactions()) ?? []).filter { ids.contains($0.id.uuidString) && $0.extra.personID != nil && $0.extra.linkedPerson == true }
    }

    func toldPaybacks(_ ids: [UUID]) { untoldPaybackIDs.removeAll { ids.map(\.uuidString).contains($0) } }

    func undoPaybacks(_ ids: [UUID]) throws {
        for payment in untoldPaybacks() where ids.contains(payment.id) { if let row = try transactionModel(payment.id) { try unlink(row) } }
        try commit()
        toldPaybacks(ids)
    }

    /// The user's answer to a question of `PaybackMatch`. Yes links the payment, and its name teaches Trekk who that is.
    func answerPayback(_ match: PaybackMatch.Match, yes: Bool) throws {
        guard let row = try transactionModel(match.payment.id), row.value.availableForSplit else { return }
        if !yes {
            var extra = row.details
            extra.notPayback = true
            row.extraData = extra.stored
            row.updatedAt = now()
            return try commit()
        }
        guard let id = match.recorded, let typed = try transactionModel(id) else {
            if let id = match.recorded, try items(PersonPayment.self).contains(where: { $0.id == id }) { try deleteItem(id) }
            return try settleUp(with: match.person.name, incoming: match.incoming, amountSen: 0, date: now(), accountID: nil, transactionID: row.id)
        }
        // Loans, splits and repayments point at the user's own row, so that one stays and takes the bank's name.
        var extra = typed.details
        extra.detected = row.value.detectedName ?? typed.merchant ?? match.person.name
        extra.renamed = true
        if extra.groupID == nil { extra.linkedPerson = true }
        typed.extraData = extra.stored
        typed.paymentMethodRaw = typed.paymentMethodRaw ?? row.paymentMethodRaw
        typed.updatedAt = now()
        // Discarded, not deleted: its text is kept for the parsers.
        row.statusRaw = TransactionStatus.discarded.rawValue
        row.reviewReason = PaybackMatch.sameReason
        row.updatedAt = now()
        try commit()
    }

    /// The name in every record. One that somebody else has makes them one person.
    func renamePerson(_ person: Payee, to name: String) throws {
        let name = try validName(name, existing: []), ledger = try paybacks()
        let known = ledger.people.first { $0.id != person.id && DebtLedger.key($0.name) == DebtLedger.key(name) }
        let new = Payee(id: known?.id ?? person.id, name: name)
        var loans = Set<UUID>()
        for var debt in try items(Debt.self) where (debt.personID ?? PaybackLedger.id(of: debt.person)) == person.id {
            (debt.personID, debt.person) = (new.id, name)
            loans.insert(debt.id)
            try put(debt)
        }
        for var bill in try items(SharedBill.self) {
            let old = bill.people
            for i in old.indices where !old[i].isMe && (old[i].personID ?? PaybackLedger.id(of: old[i].name)) == person.id {
                (bill.people[i].personID, bill.people[i].name) = (new.id, name)
            }
            if bill.people != old { try put(bill) }
        }
        for var payment in try items(PersonPayment.self) where payment.personID == person.id {
            (payment.personID, payment.person) = (new.id, name)
            try put(payment)
        }
        for row in try allTransactionModels() {
            var extra = row.details
            guard extra.personID == person.id || extra.debtID.map(loans.contains) == true else { continue }
            if extra.personID != nil { (extra.personID, extra.person) = (new.id, name); row.extraData = extra.stored }
            if row.merchant == person.name { try rename(row, to: name, learning: false) }
            row.updatedAt = now()
        }
        try commit()
    }

    /// Takes one thing out of a person's history. A transaction that was there before stays and counts again.
    func remove(_ entry: PaybackLedger.Entry) throws {
        if let row = entry.transaction, row.extra.linkedPerson == true, entry.isPayment, let model = try transactionModel(row.id) {
            try unlink(model)
            return try commit()
        }
        switch entry.source {
        case .debt(let debt): try deleteDebt(id: debt.id, withTransactions: true)
        case .bill(let bill): try deleteSharedBill(bill)
        case .billPayment(let payment): try undoSettlement(payment)
        case .payment(let payment): try deleteItem(payment.id)
        case .debtPayment(let debt):
            if let row = entry.transaction { try deleteTransaction(id: row.id) }
            else if let id = UUID(uuidString: entry.id) { try removeDebtPayment(debtID: debt.id, paymentID: id) }
        case .row: if let row = entry.transaction { try deleteTransaction(id: row.id) }
        }
    }

    private func debtRows(_ id: UUID) throws -> [TransactionModel] {
        try allTransactionModels().filter { $0.statusRaw == TransactionStatus.confirmed.rawValue && $0.details.debtID == id }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }

    private func debtDraft(_ debt: Debt, _ type: TransactionType, sen: Int, date: Date, accountID: UUID) -> TransactionDraft {
        let starts = type == debt.direction.start
        let pick = try? financePick(starts ? CategoryRules.lending : CategoryRules.repayment)
        var extra = TransactionExtra(leftOut: true, debtID: debt.id)
        extra.take(pick)
        return TransactionDraft(type: type, amountSen: sen, occurredAt: date, accountID: accountID, categoryID: pick?.categoryID, merchant: debt.person,
                                note: starts ? debt.direction.title : "Paid back", extra: extra)
    }

    /// Adds a debt or saves an edit. With an account, the money moves there as a row that is neither spending nor
    /// income; without one, a row from before the edit is removed. `transactionID`: the money that moved is in Transactions already.
    func saveDebt(_ input: Debt, accountID: UUID?, transactionID: UUID? = nil) throws {
        var debt = input
        let payee = try paybacks().payee(named: try validName(input.person, existing: []))
        (debt.personID, debt.person) = (payee.id, payee.name)
        debt.note = clean(input.note)
        try checkAmount(debt.amountSen)
        if let accountID, try accountModel(accountID) == nil { throw RepositoryError.missingReference }
        let old = try item(debt.id, Debt.self)
        // A payment recorded while the form was open stays.
        if let old { debt.payments = old.payments }
        let was = old ?? debt
        let rows = try debtRows(debt.id), stamp = now()
        // One that was there before belongs to the user's bank: its money and direction stay.
        if let linked = rows.first(where: { $0.details.linkedPerson == true && $0.typeRaw == was.direction.start.rawValue }) {
            guard was.direction == debt.direction else { throw PeopleProblem.debtRow }
            debt.amountSen = linked.amountSen ?? debt.amountSen
            debt.date = linked.occurredAt ?? debt.date
            for row in rows where row.merchant == was.person && was.person != debt.person { try rename(row, to: debt.person, learning: false); row.updatedAt = stamp }
            return try save(debt)
        }
        if let transactionID {
            let row = try freeRow(transactionID, debt.direction.start)
            debt.amountSen = row.amountSen ?? debt.amountSen
            debt.date = row.occurredAt ?? debt.date
            for old in rows where old.typeRaw == debt.direction.start.rawValue { context.delete(old) }
            try link(row, as: CategoryRules.lending) { $0.debtID = debt.id }
            return try save(debt)
        }
        for row in rows where was.person != debt.person || was.direction != debt.direction {
            if row.merchant == was.person { try rename(row, to: debt.person, learning: false) }
            if row.typeRaw == was.direction.back.rawValue { row.typeRaw = debt.direction.back.rawValue }
            else if row.typeRaw == was.direction.start.rawValue {
                row.typeRaw = debt.direction.start.rawValue
                if row.note == was.direction.title { row.note = debt.direction.title }
            }
            row.updatedAt = stamp
        }
        var start = rows.filter { $0.typeRaw == debt.direction.start.rawValue }
        if let accountID {
            if let row = start.first {
                start.removeFirst()
                row.amountSen = debt.amountSen; row.occurredAt = debt.date; row.accountID = accountID; row.updatedAt = stamp
            } else {
                // The same id on every phone, so two that add the account before they sync make one row.
                _ = insertConfirmedTransaction(debtDraft(debt, debt.direction.start, sen: debt.amountSen, date: debt.date, accountID: accountID),
                                               id: UUID(stable: "debt|\(debt.id.uuidString)"))
            }
        }
        for row in start { context.delete(row) }
        try save(debt)
    }

    /// Part or all of this debt, into or out of an account, or outside Trekk. `settleUp` is for whatever is open.
    func payBack(debtID: UUID, amountSen: Int, date: Date, accountID: UUID?, transactionID: UUID? = nil) throws {
        guard var debt = try item(debtID, Debt.self) else { throw RepositoryError.notFound }
        if let transactionID {
            try link(try freeRow(transactionID, debt.direction.back), as: CategoryRules.repayment) { $0.debtID = debt.id }
            return try commit()
        }
        try checkAmount(amountSen)
        if let accountID {
            try addTransaction(debtDraft(debt, debt.direction.back, sen: amountSen, date: date, accountID: accountID))
        } else {
            // ponytail: kept inside the debt, so two phones adding one before they sync keep only the later. Make payments
            // items of their own if that ever happens.
            debt.payments = (debt.payments ?? []) + [Debt.Payment(amountSen: amountSen, date: date)]
            try save(debt)
        }
    }

    func removeDebtPayment(debtID: UUID, paymentID: UUID) throws {
        guard var debt = try item(debtID, Debt.self) else { throw RepositoryError.notFound }
        debt.payments = debt.payments?.filter { $0.id != paymentID }
        if debt.payments?.isEmpty == true { debt.payments = nil }
        try save(debt)
    }

    /// Rows that stay keep their link, which then means nothing, and stay out of spending and income. Those that were there
    /// before the debt always stay, and count again.
    func deleteDebt(id: UUID, withTransactions: Bool) throws {
        guard try item(id, Debt.self) != nil else { throw RepositoryError.notFound }
        for row in try debtRows(id) {
            if row.details.linkedPerson == true { try unlink(row) } else if withTransactions { context.delete(row) }
        }
        try deleteItem(id)
    }

    // MARK: Bill Split

    private func refundModels(_ split: BillSplit) throws -> [UUID: TransactionModel] {
        let rows = Dictionary(uniqueKeysWithValues: try allTransactionModels().map { ($0.id, $0) })
        let state = split.state(in: rows.mapValues(\.value))
        return state.refunds.compactMapValues { rows[$0.id] }
    }

    /// The row a split uses says so. Doesn't save.
    private func linkSplit(_ splitID: UUID?, on id: UUID?, replacing old: UUID) throws {
        guard let id, let row = try transactionModel(id) else { return }
        var extra = row.details
        guard extra.splitID != splitID, splitID != nil || extra.splitID == old else { return }
        extra.splitID = splitID
        row.extraData = extra.stored
        row.updatedAt = now()
    }

    /// Works out everybody's part and saves. Who has paid is kept from the stored split, not from the form.
    @discardableResult
    func saveSplit(_ input: BillSplit) throws -> BillSplit {
        var split = input
        split.title = clean(input.title)
        if let id = split.expenseID {
            guard let expense = try transactionModel(id)?.value, expense.status == .confirmed, expense.type == .expense, expense.extra.groupID == nil, let sen = expense.amountSen else {
                throw PeopleProblem("That expense no longer exists.")
            }
            split.totalSen = sen
        }
        let old = try item(split.id, BillSplit.self)
        for i in split.parts.indices {
            if split.parts[i].isMe != true { split.parts[i].name = try validName(split.parts[i].name, existing: []) }
            split.parts[i].paidOutside = old?.parts.first { $0.id == split.parts[i].id }?.paidOutside
        }
        split = try split.sharedOut().get()
        if let old {
            let paid = try refundModels(old)
            if old.expenseID != split.expenseID, !paid.isEmpty { throw PeopleProblem.paidBack }
            if paid.keys.contains(where: { id in !split.parts.contains { $0.id == id } }) { throw PeopleProblem.stillPaid }
            if old.expenseID != split.expenseID { try linkSplit(nil, on: old.expenseID, replacing: split.id) }
        }
        try linkSplit(split.id, on: split.expenseID, replacing: split.id)
        try save(split)
        return split
    }

    /// Ticks a friend. With an account their share comes in as a refund of the expense, so spending drops to the user's
    /// own part; without one it is only ticked.
    func markPaid(splitID: UUID, partID: UUID, accountID: UUID?) throws {
        guard var split = try item(splitID, BillSplit.self), let i = split.parts.firstIndex(where: { $0.id == partID }) else { throw RepositoryError.notFound }
        guard let accountID else {
            split.parts[i].paidOutside = true
            return try save(split)
        }
        guard let expense = try transactionModel(split.expenseID ?? splitID)?.value, expense.status == .confirmed, expense.type == .expense else {
            throw PeopleProblem("That expense no longer exists.")
        }
        let id = split.refundID(partID)
        guard try transactionModel(id) == nil else { return }  // ticked on another phone meanwhile
        var extra = TransactionExtra(leftOut: expense.extra.leftOut, splitID: split.id)
        extra.take(CategoryPick(expense.categoryID, expense.extra))
        let draft = TransactionDraft(type: .refund, amountSen: split.parts[i].amountSen, occurredAt: now(), accountID: accountID,
                                     categoryID: expense.categoryID, merchant: split.parts[i].name, note: "Paid back", linkedTransactionID: expense.id,
                                     extra: extra)
        try checkDraft(draft)
        _ = insertConfirmedTransaction(draft, id: id)
        try commit()
    }

    /// Takes the tick back, and the refund with it.
    func unmarkPaid(splitID: UUID, partID: UUID) throws {
        guard var split = try item(splitID, BillSplit.self), let i = split.parts.firstIndex(where: { $0.id == partID }) else { throw RepositoryError.notFound }
        if let row = try refundModels(split)[partID] { context.delete(row) }
        split.parts[i].paidOutside = nil
        try save(split)
    }

    func deleteSplit(id: UUID, withRefunds: Bool) throws {
        guard let split = try item(id, BillSplit.self) else { throw RepositoryError.notFound }
        if withRefunds { for row in try refundModels(split).values { context.delete(row) } }
        try linkSplit(nil, on: split.expenseID, replacing: id)
        try deleteItem(id)
    }

    // MARK: Changes made elsewhere

    /// Before a transaction is edited. A debt tells its rows apart by type, and a split its refunds, so those types stay.
    /// The refunds of a split follow their expense to its new category, and out of the totals.
    func checkPeople(_ model: TransactionModel, _ draft: TransactionDraft) throws {
        let extra = model.details
        let refunds = try allTransactionModels().filter { $0.linkedTransactionID == model.id && $0.details.splitID != nil }
        if model.typeRaw != draft.type?.rawValue {
            if try extra.personID != nil || item(extra.debtID, Debt.self) != nil { throw PeopleProblem.debtRow }
            if model.typeRaw == TransactionType.refund.rawValue, try item(extra.splitID, BillSplit.self) != nil { throw PeopleProblem.refundRow }
            if try refunds.contains(where: { try item($0.details.splitID, BillSplit.self) != nil }) { throw PeopleProblem.paidBack }
        }
        let leftOut = draft.extra.map(\.leftOut) ?? extra.leftOut
        let old = model.pick, new = CategoryPick(draft.categoryID, draft.extra ?? (model.categoryID == draft.categoryID ? extra : TransactionExtra()))
        for refund in refunds {
            let moves = refund.pick == old && old != new
            guard moves || leftOut != extra.leftOut else { continue }
            if moves { refund.take(new) }
            var details = refund.details
            if leftOut != extra.leftOut { details.leftOut = leftOut; refund.extraData = details.stored }
            refund.updatedAt = now()
        }
    }

    /// Before a transaction is deleted. A debt whose own row goes keeps what the row said last.
    func releasePeople(_ model: TransactionModel) throws {
        guard var debt = try item(model.details.debtID, Debt.self), model.typeRaw == debt.direction.start.rawValue,
              let sen = model.amountSen, try debtRows(debt.id).allSatisfy({ $0.id == model.id || $0.typeRaw != model.typeRaw }) else { return }
        debt.amountSen = sen
        debt.date = model.occurredAt ?? debt.date
        try put(debt)
    }

    /// Why a transaction with refunds linked to it can't be deleted.
    func refundProblem(_ refund: TransactionModel) throws -> any Error {
        try item(refund.details.splitID, BillSplit.self) == nil ? RepositoryError.hasLinkedRefunds : PeopleProblem.paidBack
    }
}
