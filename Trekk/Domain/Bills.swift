import Foundation

struct BillOccurrence: Identifiable {
    struct ID: Hashable {
        let subscriptionID: UUID
        let date: Date
    }

    let subscription: Subscription
    let date: Date
    var transaction: Transaction? = nil
    var reminderCompleted = false

    var id: ID { ID(subscriptionID: subscription.id, date: date) }
    var isPaid: Bool { transaction != nil || reminderCompleted }
    var amountSen: Int { transaction?.amountSen ?? subscription.amountSen }
    var accountID: UUID? { transaction?.accountID ?? subscription.accountID }
}

/// The bills of one month and the money that came in.
struct BillsMonth {
    let bills: [BillOccurrence]
    /// Still unpaid from the months before.
    let earlier: [BillOccurrence]
    /// Income and refunds.
    let moneyInSen: Int
    /// Income, refunds and transfers in, per account.
    let inflows: [UUID: Int]

    var totalSen: Int { bills.reduce(0) { $0 + $1.amountSen } }
    var paidSen: Int { bills.reduce(0) { $0 + ($1.isPaid ? $1.amountSen : 0) } }
    var remainingSen: Int { totalSen - paidSen }

    init(containing date: Date, subscriptions: [Subscription], transactions: [Transaction]) {
        let start = Ledger.startOfMonth(containing: date)
        let end = Ledger.calendar.date(byAdding: .month, value: 1, to: start) ?? start
        let confirmed = transactions.filter { $0.status == .confirmed }
        let paid = Dictionary(grouping: confirmed.filter { $0.subscriptionPayment != nil }) {
            $0.subscriptionPayment?.subscriptionID
        }

        let all = subscriptions.filter(\.showsInBills).flatMap { subscription -> [BillOccurrence] in
            var byDate: [Date: BillOccurrence] = [:]
            for date in subscription.billingDates(through: end) { byDate[date] = BillOccurrence(subscription: subscription, date: date) }
            for date in subscription.reminderDates { byDate[date] = BillOccurrence(subscription: subscription, date: date, reminderCompleted: true) }
            for transaction in paid[subscription.id, default: []] {
                guard let date = transaction.subscriptionPayment?.billingDate else { continue }
                byDate[date] = BillOccurrence(subscription: subscription, date: date, transaction: transaction)
            }
            return Array(byDate.values)
        }.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.subscription.name != $1.subscription.name { return $0.subscription.name < $1.subscription.name }
            return $0.subscription.id.uuidString < $1.subscription.id.uuidString
        }
        bills = all.filter { start <= $0.date && $0.date < end }
        earlier = all.filter { $0.date < start && !$0.isPaid }

        var externalInflow = 0
        var inflowsByAccount: [UUID: Int] = [:]
        for transaction in confirmed {
            guard let at = transaction.occurredAt, start <= at, at < end,
                  let amount = transaction.amountSen else { continue }
            switch transaction.type {
            case .income, .refund:
                if transaction.extra.leftOut != true { externalInflow += amount }
                if let id = transaction.accountID { inflowsByAccount[id, default: 0] += amount }
            case .transfer:
                if let id = transaction.destinationAccountID { inflowsByAccount[id, default: 0] += amount }
            default: break
            }
        }
        moneyInSen = externalInflow
        inflows = inflowsByAccount
    }
}

/// One thing to pay in Bills: a bill, or an instalment of a plan that is tracked there.
enum BillItem: Identifiable {
    case bill(BillOccurrence)
    case instalment(PayLaterPurchase, PayLaterLine)

    enum ID: Hashable {
        case bill(BillOccurrence.ID)
        case instalment(PayLaterLine.ID)
    }

    var id: ID {
        switch self {
        case .bill(let bill): .bill(bill.id)
        case .instalment(_, let line): .instalment(line.id)
        }
    }
    var dueDate: Date {
        switch self {
        case .bill(let bill): bill.date
        case .instalment(_, let line): line.dueDate
        }
    }
    var amountSen: Int {
        switch self {
        case .bill(let bill): bill.amountSen
        case .instalment(_, let line): line.amountSen
        }
    }
    var paidSen: Int {
        switch self {
        case .bill(let bill): bill.isPaid ? bill.amountSen : 0
        case .instalment(_, let line): line.paidSen
        }
    }
    var isPaid: Bool {
        switch self {
        case .bill(let bill): bill.isPaid
        case .instalment(_, let line): line.remainingSen == 0
        }
    }
    /// The account it is paid from.
    var accountID: UUID? {
        switch self {
        case .bill(let bill): bill.accountID
        case .instalment(let purchase, _): purchase.paidFromAccountID
        }
    }
    var name: String {
        switch self {
        case .bill(let bill): bill.subscription.name
        case .instalment(let purchase, _): purchase.title
        }
    }
}

/// A month in Bills & Debt → Bills, and the same figures on Home. The current month also holds what is still unpaid from
/// earlier ones. Ported to Android in `domain/Bills.kt`; change both.
struct BillsOverview {
    struct Coverage: Identifiable, Equatable {
        /// The paying account, nil for bills without one.
        let id: UUID?
        let totalSen: Int
        let moneyInSen: Int
    }

    /// The earliest due first, so overdue ones lead.
    let toPay: [BillItem]
    let paid: [BillItem]
    let moneyInSen: Int
    let coverage: [Coverage]

    var totalSen: Int { (toPay + paid).reduce(0) { $0 + $1.amountSen } }
    var paidSen: Int { (toPay + paid).reduce(0) { $0 + $1.paidSen } }
    var leftSen: Int { totalSen - paidSen }

    init(month date: Date, today: Date, subscriptions: [Subscription], transactions: [Transaction],
         purchases: [PayLaterPurchase], ledger: PayLaterLedger) {
        let month = Ledger.startOfMonth(containing: date), isCurrent = month == Ledger.startOfMonth(containing: today)
        let summary = BillsMonth(containing: month, subscriptions: subscriptions, transactions: transactions)
        let tracked = Dictionary(purchases.filter(\.tracksInBills).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let instalments = tracked.isEmpty ? [] : ledger.lines.compactMap { line -> BillItem? in
            guard let purchase = tracked[line.purchaseID] else { return nil }
            let due = Ledger.startOfMonth(containing: line.dueDate)
            return due == month || (isCurrent && due < month && line.remainingSen > 0) ? .instalment(purchase, line) : nil
        }
        let items = (((isCurrent ? summary.earlier : []) + summary.bills).map(BillItem.bill) + instalments).enumerated().sorted {
            ($0.element.dueDate, $0.element.name, $0.offset) < ($1.element.dueDate, $1.element.name, $1.offset)
        }.map(\.element)
        toPay = items.filter { !$0.isPaid }
        paid = items.filter(\.isPaid)
        moneyInSen = summary.moneyInSen
        coverage = Dictionary(grouping: items, by: \.accountID).map { id, mine in
            Coverage(id: id, totalSen: mine.reduce(0) { $0 + $1.amountSen }, moneyInSen: id.flatMap { summary.inflows[$0] } ?? 0)
        }
    }
}
