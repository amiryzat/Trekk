import Foundation
import SwiftData

extension Transaction {
    var availableForSplit: Bool {
        status == .confirmed && accountID != nil && (amountSen ?? 0) > 0 && occurredAt != nil &&
        (type == .expense || type == .income) && !extra.isBetweenPeople && extra.splitID == nil &&
        extra.matchedPayment == nil && extra.leftOut != true &&
        !paysPlan && subscriptionPayment == nil && linkedTransactionID == nil
    }

    static func billMatches(_ rows: [Transaction], type: TransactionType, sen: Int, date: Date,
                            account: UUID?, merchant: String) -> [Transaction] {
        guard sen > 0 else { return [] }
        let key = CategoryRules.merchantKey(merchant)
        func gap(_ t: Transaction) -> TimeInterval { abs((t.occurredAt ?? .distantPast).timeIntervalSince(date)) }
        func rank(_ t: Transaction) -> Int {
            (t.accountID == account ? 2 : 0) + (key != nil && [t.merchant, t.extra.detected].contains { CategoryRules.merchantKey($0) == key } ? 1 : 0)
        }
        return rows.filter { $0.type == type && $0.amountSen == sen && $0.availableForSplit && gap($0) <= 7 * 86_400 }
            .sorted { (-rank($0), gap($0)) < (-rank($1), gap($1)) }
    }
}

extension SharedBill {
    var heading: String { title.isEmpty ? (merchant.isEmpty ? "Shared bill" : merchant) : title }

    func hasLinks(_ rows: [UUID: Transaction]) -> Bool {
        guard let me, let result = try? calculate(), let share = result.shares[me.id] else { return false }
        if let expenseID {
            guard let t = rows[expenseID], t.status == .confirmed, t.type == .expense, t.extra.groupID == id,
                  t.extra.personalSen == share, t.amountSen == (me.paidSen == 0 ? share : me.paidSen),
                  (t.accountID == nil) == (me.paidSen == 0) else { return false }
        } else if me.paidSen != 0 || share != 0 { return false }
        return payments.allSatisfy { payment in
            guard payment.from == me.id || payment.to == me.id else { return payment.transactionID == nil }
            guard let key = payment.transactionID, let t = rows[key] else { return false }
            return t.extra.groupID == id && t.status == .confirmed && t.extra.leftOut == true && t.accountID != nil &&
                t.type == (payment.from == me.id ? .expense : .income) && t.amountSen == payment.amountSen
        }
    }

    func including(_ records: [BillPayment]) -> SharedBill {
        var bill = self
        bill.payments = records.filter { $0.billID == id }.sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
        return bill
    }
}

extension Repository {
    private static let billChanged = PeopleProblem("The split or a linked payment changed. Reopen it and check the latest amounts.")

    func sharedBill(_ id: UUID) throws -> SharedBill? {
        try items(SharedBill.self).first { $0.id == id }?.including(items(BillPayment.self))
    }

    private func checkNewItem(_ id: UUID) throws {
        guard try context.fetchCount(FetchDescriptor<ItemModel>(predicate: #Predicate { $0.id == id })) == 0 else {
            throw Self.billChanged
        }
    }

    private func requireCurrent(_ bill: SharedBill) throws {
        guard try sharedBill(bill.id) == bill,
              try bill.hasLinks(Dictionary(uniqueKeysWithValues: transactions().map { ($0.id, $0) })) else { throw Self.billChanged }
    }

    private func checkBillAccount(_ id: UUID?) throws {
        guard let id, let account = try accountModel(id), account.value.provider != .paylater else {
            throw RepositoryError.invalid([.missingAccount])
        }
    }

    private func linkedRow(_ id: UUID?, billID: UUID, purchase: Bool) throws -> TransactionModel {
        guard let id, let row = try transactionModel(id), row.details.groupID == billID,
              row.value.status == .confirmed, (row.details.personalSen != nil) == purchase else { throw Self.billChanged }
        return row
    }

    private func availableRow(_ id: UUID?, type: TransactionType, amount: Int) throws -> TransactionModel {
        guard let id, let row = try transactionModel(id), row.value.availableForSplit, row.value.type == type,
              row.amountSen == amount, try !allTransactionModels().contains(where: { $0.linkedTransactionID == id }),
              try !isPayLaterRecord(id) else { throw Self.billChanged }
        try checkBillAccount(row.accountID)
        return row
    }

    /// A nil account is deliberate when someone else advanced the money. Only personal spending is posted then.
    @discardableResult
    func saveSharedBill(_ input: SharedBill, replacing old: SharedBill? = nil) throws -> SharedBill {
        var bill = input
        if old == nil, bill.linked, let id = bill.expenseID { bill.id = UUID(stable: "linkedBill|\(id.uuidString)") }
        guard old?.payments ?? [] == bill.payments else { throw Self.billChanged }
        if let old {
            try requireCurrent(old)
            guard old.id == bill.id, old.expenseID == bill.expenseID, old.linked == bill.linked,
                  old.me?.id == bill.me?.id else { throw Self.billChanged }
        } else { try checkNewItem(bill.id) }
        let ledger = try paybacks()
        for i in bill.people.indices where !bill.people[i].isMe {
            if clean(bill.people[i].name) != nil { bill.people[i].personID = ledger.payee(named: bill.people[i].name).id }
        }
        let result = try bill.calculate()
        guard let me = bill.me, let personal = result.shares[me.id] else { throw Self.billChanged }
        let amount = me.paidSen > 0 ? me.paidSen : personal
        if me.paidSen > 0 { try checkBillAccount(bill.accountID) } else { bill.accountID = nil }
        if let category = bill.categoryID, try !categoryModels().contains(where: { $0.id == category }) {
            throw RepositoryError.missingReference
        }
        let row: TransactionModel?
        if let id = old?.expenseID {
            row = try linkedRow(id, billID: bill.id, purchase: true)
        } else if bill.linked {
            row = try availableRow(bill.expenseID, type: .expense, amount: me.paidSen)
        } else {
            guard bill.expenseID == nil else { throw Self.billChanged }
            row = nil
        }
        if bill.linked {
            guard let row, row.amountSen == me.paidSen, row.accountID == bill.accountID else {
                throw PeopleProblem("Your contribution must match the linked purchase.")
            }
            bill.categoryID = row.categoryID
            bill.take(row.pick)
        }
        let note = clean(bill.title) == clean(bill.merchant) ? nil : clean(bill.title)
        var extra = row?.details ?? TransactionExtra()
        extra.groupID = bill.id
        extra.personalSen = personal
        if !bill.linked {
            extra.take(CategoryPick(bill.categoryID, bill))
            extra.items = bill.lines.isEmpty ? nil : bill.lines.map { ReceiptLine(name: $0.name, amountSen: $0.amountSen, quantity: $0.quantity) }
        }
        if amount == 0 {
            if let row { context.delete(row) }
            bill.expenseID = nil
        } else if let row {
            if !bill.linked {
                row.accountID = bill.accountID
                row.categoryID = bill.categoryID
                row.occurredAt = bill.date
                row.amountSen = amount
                row.note = note ?? (clean(bill.merchant) == nil ? "Shared bill" : nil)
            }
            row.extraData = extra.stored
            if !bill.linked { try rename(row, to: bill.merchant, learning: false) }
            row.updatedAt = now()
        } else {
            let id = UUID(stable: "group|\(bill.id.uuidString)")
            guard try transactionModel(id) == nil else { throw Self.billChanged }
            let draft = TransactionDraft(type: .expense, amountSen: amount, occurredAt: bill.date, accountID: bill.accountID,
                                         categoryID: bill.categoryID, merchant: clean(bill.merchant), note: note ?? (clean(bill.merchant) == nil ? "Shared bill" : nil),
                                         source: bill.receipt.isEmpty ? .manual : .receipt, extra: extra)
            bill.expenseID = insertConfirmedTransaction(draft, id: id).id
        }
        do { try save(bill) } catch { context.rollback(); throw error }
        return bill
    }

    @discardableResult
    func settle(_ input: BillPayment, on bill: SharedBill, accountID: UUID?) throws -> BillPayment {
        var payment = input
        if payment.linked, let id = payment.transactionID { payment.id = UUID(stable: "linkedPayment|\(id.uuidString)") }
        try checkNewItem(payment.id)
        try requireCurrent(bill)
        guard bill.id == payment.billID else { throw Self.billChanged }
        var check = bill
        check.payments.append(payment)
        _ = try check.calculate()
        if payment.from == bill.me?.id || payment.to == bill.me?.id {
            let type: TransactionType = payment.from == bill.me?.id ? .expense : .income
            if payment.linked {
                let row = try availableRow(payment.transactionID, type: type, amount: payment.amountSen)
                var extra = row.details
                extra.groupID = bill.id
                extra.leftOut = true
                payment.date = row.occurredAt ?? payment.date
                row.extraData = extra.stored
                row.updatedAt = now()
            } else {
                try checkBillAccount(accountID)
                let id = UUID(stable: "repayment|\(payment.id.uuidString)")
                guard try transactionModel(id) == nil else { throw Self.billChanged }
                let other = type == .expense ? payment.to : payment.from
                let draft = TransactionDraft(type: type, amountSen: payment.amountSen, occurredAt: payment.date,
                                             accountID: accountID, merchant: bill.name(other), note: "Repayment · \(bill.heading)",
                                             extra: TransactionExtra(leftOut: true, groupID: bill.id))
                payment.transactionID = insertConfirmedTransaction(draft, id: id).id
            }
        } else if payment.transactionID != nil || payment.linked { throw Self.billChanged }
        do { try save(payment) } catch { context.rollback(); throw error }
        return payment
    }

    private func releaseBillRow(_ id: UUID, billID: UUID, linked: Bool, purchase: Bool) throws {
        let row = try linkedRow(id, billID: billID, purchase: purchase)
        if linked {
            var extra = row.details
            extra.groupID = nil
            extra.personalSen = nil
            if !purchase { extra.leftOut = nil }
            row.extraData = extra.stored
            row.updatedAt = now()
        } else {
            guard try !allTransactionModels().contains(where: { $0.linkedTransactionID == id }) else { throw RepositoryError.hasLinkedRefunds }
            context.delete(row)
        }
    }

    func undoSettlement(_ payment: BillPayment) throws {
        guard let bill = try sharedBill(payment.billID), bill.payments.contains(payment) else { throw Self.billChanged }
        try requireCurrent(bill)
        if let id = payment.transactionID {
            try releaseBillRow(id, billID: payment.billID, linked: payment.linked, purchase: false)
        }
        do { try deleteItem(payment.id) } catch { context.rollback(); throw error }
    }

    func deleteSharedBill(_ bill: SharedBill) throws {
        try requireCurrent(bill)
        guard bill.payments.isEmpty else { throw PeopleProblem("Undo repayments first. Deleting a split can’t erase payment history.") }
        if let id = bill.expenseID { try releaseBillRow(id, billID: bill.id, linked: bill.linked, purchase: true) }
        do { try deleteItem(bill.id) } catch { context.rollback(); throw error }
    }
}
