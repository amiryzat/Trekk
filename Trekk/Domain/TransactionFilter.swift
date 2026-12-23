import Foundation

/// What the Transactions tab shows. Saved ones have a name. The dates are the first and last day, both included.
struct TransactionFilter: SyncedItem {
    static let kind = "filter"
    var id = UUID()
    var name = ""
    var query: String?
    var type: TransactionType?
    var categoryID: UUID?
    var accountID: UUID?
    var from: Date?
    var to: Date?

    /// The types to choose from. Balance adjustments aren't payments.
    static let types: [TransactionType] = [.expense, .income, .transfer, .refund]

    /// Whether type, category or account leaves anything out. Search and dates have their own controls.
    var isOn: Bool { type != nil || categoryID != nil || accountID != nil }

    /// Only type, category and account; `Ledger.filter` does the search and the dates.
    func matches(_ t: Transaction) -> Bool {
        (type == nil || t.type == type) && (categoryID == nil || t.categoryID == categoryID)
            && (accountID == nil || t.accountID == accountID || t.destinationAccountID == accountID)
    }

    /// "Expense · Food · Synthetic Bank". The search and dates come last.
    func summary(accounts: [Account], categories: [Category]) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "en_MY"), timeZone: Ledger.timeZone).day().month(.abbreviated).year()
        let dates = from.map { from in
            let to = to ?? from
            return from == to ? from.formatted(style) : "\(from.formatted(style)) – \(to.formatted(style))"
        }
        return [type?.rawValue.capitalized, categories.first { $0.id == categoryID }?.name, accounts.first { $0.id == accountID }?.name,
                query.map { "“\($0)”" }, dates].compactMap(\.self).joined(separator: " · ")
    }

    /// A deleted account or category leaves nothing to filter by.
    func without(missingFrom accounts: [Account], _ categories: [Category]) -> TransactionFilter {
        var filter = self
        if !accounts.contains(where: { $0.id == accountID }) { filter.accountID = nil }
        if !categories.contains(where: { $0.id == categoryID }) { filter.categoryID = nil }
        return filter
    }
}

extension Transaction {
    /// The same payment again, as typed in now: nothing of where it came from or what it was linked to.
    func duplicate(at date: Date) -> TransactionDraft {
        var extra = extra
        // Left out because it was a debt; the copy isn't one.
        if extra.debtID != nil { extra.leftOut = nil }
        extra.debtID = nil
        extra.splitID = nil
        extra.matchedPayment = nil
        return TransactionDraft(type: type, amountSen: amountSen, occurredAt: date, accountID: accountID,
                                destinationAccountID: destinationAccountID, categoryID: categoryID, merchant: merchant, note: note,
                                paymentMethod: paymentMethod, extra: extra)
    }
}
