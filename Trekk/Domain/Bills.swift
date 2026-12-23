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

struct BillsMonth {
    struct Coverage: Identifiable {
        let id: UUID?
        let totalSen: Int
        let moneyInSen: Int
    }

    let bills: [BillOccurrence]
    let moneyInSen: Int
    let coverage: [Coverage]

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

        bills = subscriptions.filter(\.showsInBills).flatMap { subscription -> [BillOccurrence] in
            var byDate: [Date: BillOccurrence] = [:]
            for billingDate in subscription.billingDates(through: end) where start <= billingDate && billingDate < end {
                byDate[billingDate] = BillOccurrence(subscription: subscription, date: billingDate)
            }
            for billingDate in subscription.reminderDates where start <= billingDate && billingDate < end {
                byDate[billingDate] = BillOccurrence(subscription: subscription, date: billingDate, reminderCompleted: true)
            }
            for transaction in paid[subscription.id, default: []] {
                guard let billingDate = transaction.subscriptionPayment?.billingDate,
                      start <= billingDate, billingDate < end else { continue }
                byDate[billingDate] = BillOccurrence(subscription: subscription, date: billingDate, transaction: transaction)
            }
            return Array(byDate.values)
        }.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            if $0.subscription.name != $1.subscription.name { return $0.subscription.name < $1.subscription.name }
            return $0.subscription.id.uuidString < $1.subscription.id.uuidString
        }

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
        coverage = Dictionary(grouping: bills, by: \.accountID).map { accountID, accountBills in
            Coverage(id: accountID, totalSen: accountBills.reduce(0) { $0 + $1.amountSen },
                     moneyInSen: accountID.map { inflowsByAccount[$0, default: 0] } ?? 0)
        }
    }
}
