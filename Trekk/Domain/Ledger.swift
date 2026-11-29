import Foundation

struct MonthTotals: Equatable, Sendable {
    /// Expenses minus refunds. Can be negative.
    var spendingSen: Int
    var incomeSen: Int
}

struct DayGroup: Identifiable, Equatable, Sendable {
    /// Start of the day in Asia/Kuala_Lumpur.
    var day: Date
    var transactions: [Transaction]
    var id: Date { day }
}

enum Ledger {
    static let timeZone = TimeZone(identifier: "Asia/Kuala_Lumpur")!

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }()

    /// Totals for the calendar month (KL time) containing `date`. Only confirmed transactions count;
    /// transfers count as neither spending nor income.
    static func totals(for transactions: [Transaction], inMonthOf date: Date) -> MonthTotals {
        guard let month = calendar.dateInterval(of: .month, for: date) else {
            return MonthTotals(spendingSen: 0, incomeSen: 0)
        }
        var spending = 0
        var income = 0
        for t in transactions where t.status == .confirmed {
            // DateInterval.contains includes its end instant, which is the first moment of next month.
            guard let amount = t.amountSen, let when = t.occurredAt,
                  when >= month.start, when < month.end else { continue }
            switch t.type {
            case .expense: spending += amount
            case .refund: spending -= amount
            case .income: income += amount
            case .transfer, nil: break
            }
        }
        return MonthTotals(spendingSen: spending, incomeSen: income)
    }

    /// Transactions with a date, grouped by KL day, newest day first, newest transaction first within a day.
    static func groupedByDay(_ transactions: [Transaction]) -> [DayGroup] {
        let dated = transactions.compactMap { t in t.occurredAt.map { (t, $0) } }
        let byDay = Dictionary(grouping: dated) { calendar.startOfDay(for: $0.1) }
        return byDay
            .map { day, items in
                DayGroup(day: day, transactions: items.sorted { $0.1 > $1.1 }.map(\.0))
            }
            .sorted { $0.day > $1.day }
    }
}
