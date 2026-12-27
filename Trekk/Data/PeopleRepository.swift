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

    // MARK: Who Owes Who

    private func debtRows(_ id: UUID) throws -> [TransactionModel] {
        try allTransactionModels().filter { $0.statusRaw == TransactionStatus.confirmed.rawValue && $0.details.debtID == id }
            .sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }

    private func debtDraft(_ debt: Debt, _ type: TransactionType, sen: Int, date: Date, accountID: UUID) -> TransactionDraft {
        TransactionDraft(type: type, amountSen: sen, occurredAt: date, accountID: accountID, merchant: debt.person,
                         note: type == debt.direction.start ? debt.direction.title : "Paid back",
                         extra: TransactionExtra(leftOut: true, debtID: debt.id))
    }

    /// Adds a debt or saves an edit. With an account, the money moves there as a row that is neither spending nor
    /// income; without one, a row from before the edit is removed.
    func saveDebt(_ input: Debt, accountID: UUID?) throws {
        var debt = input
        debt.person = try validName(input.person, existing: [])
        debt.note = clean(input.note)
        try checkAmount(debt.amountSen)
        if let accountID, try accountModel(accountID) == nil { throw RepositoryError.missingReference }
        let old = try item(debt.id, Debt.self)
        // A payment recorded while the form was open stays.
        if let old { debt.payments = old.payments }
        let was = old ?? debt
        let rows = try debtRows(debt.id), stamp = now()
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

    /// Part or all of a debt, into or out of an account, or outside Trekk.
    func payBack(debtID: UUID, amountSen: Int, date: Date, accountID: UUID?) throws {
        guard var debt = try item(debtID, Debt.self) else { throw RepositoryError.notFound }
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

    /// Rows that stay keep their link, which then means nothing, and stay out of spending and income.
    func deleteDebt(id: UUID, withTransactions: Bool) throws {
        guard try item(id, Debt.self) != nil else { throw RepositoryError.notFound }
        if withTransactions { for row in try debtRows(id) { context.delete(row) } }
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
            if try item(extra.debtID, Debt.self) != nil { throw PeopleProblem.debtRow }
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
