import Foundation
import Testing
@testable import Trekk

/// What Bills & Debt shows, against figures worked out by hand. `BillsOverviewTest` on Android has the same cases. Synthetic data only.
@Suite("Bills & Debt figures")
struct BillsOverviewTests {
    private func day(_ month: Int, _ day: Int) -> Date { Ledger.calendar.date(from: DateComponents(year: 2027, month: month, day: day))! }
    private var today: Date { day(2, 15) }
    private let first = UUID(), second = UUID(), bank = UUID()

    /// 3 × RM10 from 10 January and tracked in Bills: the first paid two days late, RM4 paid towards the second.
    private var tracked: PayLaterPurchase {
        var plan = PayLaterPurchase(id: first, accountID: first, item: "Synthetic phone", purchaseDate: day(1, 1))
        plan.schedule = PayLaterMath.schedule(total: 3_000, count: 3, firstDue: day(1, 10))
        plan.tracksInBills = true
        plan.paidFromAccountID = bank
        return plan
    }
    /// 2 × RM5 from 20 February with another provider, not in Bills.
    private var other: PayLaterPurchase {
        var plan = PayLaterPurchase(id: second, accountID: second, item: "Synthetic bag", purchaseDate: day(1, 1))
        plan.schedule = PayLaterMath.schedule(total: 1_000, count: 2, firstDue: day(2, 20))
        return plan
    }
    private var ledger: PayLaterLedger {
        PayLaterLedger(purchases: [tracked, other], payments: [
            PayLaterPayment(id: UUID(), accountID: first, date: day(1, 12), amountSen: 1_000, purchaseID: first, instalment: 1),
            PayLaterPayment(id: UUID(), accountID: first, date: day(2, 1), amountSen: 400, purchaseID: first),
        ])
    }
    private var bill: Subscription {
        Subscription(name: "Synthetic water", amountSen: 300, nextBillingDate: day(1, 5), showsInBills: true, payment: .onCheck, accountID: bank, billingDay: 5)
    }
    private func overview(_ month: Date) -> BillsOverview {
        BillsOverview(month: month, today: today, subscriptions: [bill], transactions: [], purchases: [tracked, other], ledger: ledger)
    }

    private func sums(_ o: BillsOverview) -> [Int] { [o.totalSen, o.paidSen, o.leftSen] }

    @Test func thisMonthAlsoHoldsWhatIsStillUnpaid() {
        let now = overview(today)
        #expect(now.toPay.map(\.dueDate) == [day(1, 5), day(2, 5), day(2, 10)])
        #expect(now.paid.isEmpty)
        #expect(sums(now) == [1_600, 400, 1_200])
        #expect(now.coverage == [BillsOverview.Coverage(id: bank, totalSen: 1_600, moneyInSen: 0)])
    }

    @Test func otherMonthsHoldOnlyTheirOwn() {
        let past = overview(day(1, 1)), next = overview(day(3, 1))
        #expect(sums(past) == [1_300, 1_000, 300])
        #expect(past.paid.map(\.name) == ["Synthetic phone"])
        #expect(next.toPay.map(\.dueDate) == [day(3, 5), day(3, 10)])
        #expect(next.leftSen == 1_300)
    }

    @Test func aPartlyPaidInstalmentIsStillOverdue() {
        #expect(ledger.lines(for: first).map { $0.status(today: today) } == [.paidLate, .overdue, .upcoming])
        #expect(ledger.lines(for: first).map(\.remainingSen) == [0, 600, 1_000])
        #expect(ledger.outstandingSen == 2_600)
    }

    @Test func overdueComesFirstThenEachProvidersNextBill() {
        #expect(ledger.upcoming(today: today).map(\.dueDate) == [day(2, 10), day(2, 20), day(3, 10)])
        #expect(ledger.upcoming(today: today).map(\.remainingSen) == [600, 500, 1_000])
        #expect(ledger.upcoming(today: today, limit: 1).map(\.dueDate) == [day(2, 10), day(2, 20)])
        #expect(ledger.lastDue() == day(3, 20))
        #expect(ledger.lastDue(for: first) == day(3, 10))
    }

    @Test func theMonthsBurdenBesideIncomeAndBudget() {
        var salary = RecurringTransaction(id: UUID(), type: .income, amountSen: 10_000, accountID: bank, dayOfMonth: 1, nextDueDate: day(3, 1),
                                          isActive: true, createdAt: day(1, 1), updatedAt: day(1, 1))
        salary.setRunning(true)
        let load = RepaymentLoad(ledger: ledger, recurring: [salary], transactions: [], budgetSen: 1_200, today: today)
        #expect(load.dueSen == 1_500)
        #expect(load.ratio == 15)
        #expect(load.budgetLeftSen == -300)
        #expect(RepaymentLoad(ledger: ledger, recurring: [], transactions: [], budgetSen: 0, today: today).ratio == nil)
    }

    @Test func aPlanSaysHowItEnded() {
        var plan = other
        #expect(plan.endTitle == "Paid off")
        #expect(plan.emptyInstalmentTitle == "Nothing due")
        plan.adjustments = [PayLaterAdjustment(kind: .refund, date: today, principalDeltaSen: -1_000, feeDeltaSen: 0)]
        #expect(plan.endTitle == "Refunded")
        plan.adjustments = [PayLaterAdjustment(kind: .cancellation, date: today, principalDeltaSen: -1_000, feeDeltaSen: 0)]
        #expect(plan.endTitle == "Cancelled")
        #expect(plan.emptyInstalmentTitle == "Cancelled")
    }
}
