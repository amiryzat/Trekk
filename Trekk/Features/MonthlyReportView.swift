import SwiftData
import SwiftUI

struct MonthlyReportView: View {
    let repository: Repository

    @Query private var transactionModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Query private var budgetModels: [BudgetModel]
    @Query private var goalModels: [SavingsGoalModel]
    @Query private var subscriptionModels: [SubscriptionModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @Query private var purchaseModels: [PayLaterPurchaseModel]
    /// Nil shows the last finished month.
    @State private var chosen: ReportPeriod?

    var body: some View {
        let transactions = transactionModels.map(\.value)
        let months = MonthlyReport.months(transactions, today: .now)
        List {
            if let month = months.last(where: { $0 == chosen }) ?? months.last {
                PeriodStepper(title: month.title, back: month == months.first ? nil : { chosen = month.moved(by: -1) },
                              forward: month == months.last ? nil : { chosen = month.moved(by: 1) })
                    .cardListRow()
                content(report(month, transactions))
            }
        }
        .listStyle(.plain)
        .themedScroll()
        .emptyPage(months.isEmpty, "No finished month yet", systemImage: "calendar")
        .navigationTitle("Monthly Report")
    }

    private func report(_ month: ReportPeriod, _ transactions: [Transaction]) -> MonthlyReport {
        let snapshot = PayLaterSnapshot(accounts: accountModels, profiles: profileModels, purchases: purchaseModels, transactions: transactionModels)
        return MonthlyReport(month, transactions: transactions, accounts: snapshot.accounts, categories: categoryModels.map(\.value),
                             budgets: budgetModels.map(\.value), subscriptions: subscriptionModels.map(\.value), ledger: snapshot.ledger,
                             plansInBills: Set(snapshot.purchases.filter(\.tracksInBills).map(\.id)), today: .now)
    }

    @ViewBuilder private func content(_ monthly: MonthlyReport) -> some View {
        let report = monthly.report
        score(monthly).cardListRow()

        ReportCard(title: "Key Figures") {
            FigureRow(label: "Spent", value: Money.format(report.totals.spendingSen), note: report.before.map { report.change(report.totals.spendingSen, $0.spendingSen) })
            FigureRow(label: "Earned", value: Money.format(report.totals.incomeSen), note: report.before.map { report.change(report.totals.incomeSen, $0.incomeSen) })
            FigureRow(label: "Left", value: Money.format(report.leftSen), color: report.leftSen < 0 ? Theme.warning : Theme.income)
        }
        .cardListRow()

        let spending = Ledger.categorySpending(for: report.rows, categories: categoryModels.map(\.value))
        if !spending.slices.isEmpty {
            CategoryRingCard(title: "Spending by Category", notes: [], summary: spending, categories: categoryModels.map(\.value)).cardListRow()
        }

        if !monthly.changes.isEmpty {
            ReportCard(title: "Biggest Changes", note: "Against \(report.compared.before.title)") {
                ForEach(monthly.changes.prefix(5)) { change in
                    FigureRow(label: change.name, value: (change.changeSen > 0 ? "+" : "") + Money.format(change.changeSen),
                              note: "\(Money.format(change.nowSen)), before \(Money.format(change.beforeSen))")
                }
            }
            .cardListRow()
        }

        if !monthly.budgets.isEmpty || monthly.otherBudgets > 0 {
            ReportCard(title: "Budgets", note: "Checked against the limits set now." + (monthly.otherBudgets > 0 ? " Only monthly budgets are checked here." : "")) {
                ForEach(monthly.budgets) { budget in
                    FigureRow(label: budget.name, value: budget.kept ? "Kept" : "Over",
                              note: "\(Money.format(budget.spentSen)) of \(Money.format(budget.limitSen))", color: budget.kept ? Theme.income : Theme.warning)
                }
            }
            .cardListRow()
        }

        if monthly.billCount > 0 {
            ReportCard(title: "Bills") {
                FigureRow(label: "Paid", value: "\(monthly.billsPaid) of \(monthly.billCount)", note: "\(Money.format(monthly.billsPaidSen)) of \(Money.format(monthly.billsSen))")
            }
            .cardListRow()
        }

        if !goalModels.isEmpty {
            ReportCard(title: "Savings Goals", note: "As they are today") {
                ForEach(goalModels.map(\.value).sorted { $0.name < $1.name }) { goal in
                    FigureRow(label: goal.name, value: goal.targetSen > 0 ? "\(goal.savedSen * 100 / goal.targetSen)%" : "–",
                              note: "\(Money.format(goal.savedSen)) of \(Money.format(goal.targetSen))")
                }
            }
            .cardListRow()
        }

        AIExplanationCard(facts: monthly.facts).cardListRow()
    }

    private func score(_ monthly: MonthlyReport) -> some View {
        ReportCard(title: "Health Score", note: monthly.score == nil
                   ? "Not enough data for a score. It needs at least \(MonthlyReport.partsNeeded) of these parts."
                   : "The parts below, weighted. A part without data doesn't count.") {
            if let score = monthly.score {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    RollingText("\(score)", font: Theme.font(.largeTitle, weight: .bold))
                    Text("of 100").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                ProgressView(value: Double(score), total: 100).tint(Theme.controlAccent).accessibilityHidden(true)
            }
            ForEach(monthly.parts) { part in
                Rectangle().fill(Theme.divider).frame(height: 0.5)
                VStack(alignment: .leading, spacing: 3) {
                    FigureRow(label: part.title, value: part.points.map { "\($0) of 100" } ?? "Not counted", color: part.points == nil ? Theme.muted : Theme.text)
                    RollingText(part.figures, font: Theme.font(.caption))
                    Text("\(part.rule) Weight \(part.weight).").font(Theme.font(.caption2)).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}
