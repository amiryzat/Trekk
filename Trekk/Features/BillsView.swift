import SwiftData
import SwiftUI

struct BillsView: View {
    let repository: Repository

    private static let ordinalDayFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_MY")
        formatter.numberStyle = .ordinal
        return formatter
    }()

    @Environment(\.dismiss) private var dismiss
    @Query private var subscriptionModels: [SubscriptionModel]
    @Query private var transactions: [TransactionModel]
    @Query(sort: \AccountModel.name) private var accounts: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categories: [CategoryModel]
    @State private var month = Ledger.startOfMonth(containing: .now)
    @State private var form: SubscriptionForm.Presentation?
    @State private var errorMessage: String?

    var body: some View {
        let summary = BillsMonth(containing: month, subscriptions: subscriptionModels.map(\.value),
                                 transactions: transactions.map(\.value))
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Monthly paid / unpaid checklist")
                        .font(Theme.font(.subheadline))
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity)
                    monthPicker
                    summaryCard(summary)
                    if !summary.coverage.isEmpty {
                        coverageSection(summary.coverage)
                    }
                    if summary.bills.isEmpty {
                        ContentUnavailableView("No bills this month", systemImage: "calendar.badge.checkmark",
                                               description: Text("Add a bill or enable Show in Bills for a subscription."))
                    } else {
                        VStack(spacing: 0) {
                            ForEach(summary.bills) { bill in
                                if bill.id != summary.bills.first?.id {
                                    Divider().padding(.leading, 56)
                                }
                                billRow(bill)
                            }
                        }
                        .padding(.horizontal, 12)
                        .card(radius: 22)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .themedScroll()
            .navigationTitle("Bills")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Add", action: addBill) }
            }
            .sheet(item: $form) { presentation in
                SubscriptionForm(repository: repository, accounts: accounts.map(\.value),
                                 categories: categories.map(\.value), presentation: presentation)
            }
            .alert("Couldn't update bill", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }

    private var monthPicker: some View {
        HStack {
            monthButton(-1, label: "Previous month", icon: "chevron.left")
            Spacer(minLength: 0)
            Text(month.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).month(.wide).year()))
                .font(Theme.font(.headline, weight: .semibold))
                .foregroundStyle(Theme.apricot)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            monthButton(1, label: "Next month", icon: "chevron.right")
        }
        .card(radius: 16)
    }

    private func monthButton(_ offset: Int, label: String, icon: String) -> some View {
        Button {
            if let date = Ledger.calendar.date(byAdding: .month, value: offset, to: month) { month = date }
        } label: {
            Image(systemName: icon)
                .foregroundStyle(Theme.apricot)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func summaryCard(_ summary: BillsMonth) -> some View {
        let difference = summary.moneyInSen - summary.totalSen
        let progress = summary.totalSen > 0 ? CGFloat(summary.paidSen) / CGFloat(summary.totalSen) : 0
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(month == Ledger.startOfMonth(containing: .now) ? "Remaining this month" : "Remaining")
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.muted)
                Text(Money.format(summary.remainingSen))
                    .font(Theme.font(.largeTitle, weight: .bold))
                    .foregroundStyle(Theme.text)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) { metrics(summary) }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) { metrics(summary) }
            }
            ProgressView(value: min(max(progress, 0), 1))
                .tint(Theme.controlAccent)
                .accessibilityLabel("Bills paid")
            Text(coverageCaption(difference, hasBills: summary.totalSen != 0))
                .font(Theme.font(.caption))
                .foregroundStyle(difference < 0 ? Theme.warning : Theme.muted)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
    }

    @ViewBuilder private func metrics(_ summary: BillsMonth) -> some View {
        metric("Paid", summary.paidSen, color: Theme.income)
        metric("Total", summary.totalSen, color: Theme.text)
        metric("Money in", summary.moneyInSen, color: Theme.income)
    }

    private func metric(_ title: String, _ amount: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundStyle(Theme.muted)
            Text(Money.format(amount)).foregroundStyle(color)
        }
        .font(Theme.font(.subheadline, weight: .semibold))
        .accessibilityElement(children: .combine)
    }

    private func coverageCaption(_ difference: Int, hasBills: Bool) -> String {
        guard hasBills else { return "No bills scheduled." }
        if difference < 0 { return "Bills are \(Money.format(-difference)) more than what came in this month." }
        if difference > 0 { return "Bills are covered with \(Money.format(difference)) to spare." }
        return "Money in covers this month's bills exactly."
    }

    private func coverageSection(_ coverage: [BillsMonth.Coverage]) -> some View {
        let names = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0.name) })
        let sorted = coverage.sorted {
            guard let left = $0.id else { return false }
            guard let right = $1.id else { return true }
            return (names[left] ?? "").localizedStandardCompare(names[right] ?? "") == .orderedAscending
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Bills by account")
                .font(Theme.font(.headline, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(sorted) { account in
                    if account.id != sorted.first?.id { Divider().padding(.leading, 48) }
                    coverageRow(account, name: account.id.flatMap { names[$0] })
                }
            }
            .padding(.horizontal, 14)
            .card(radius: 22)
            Text("Money in includes incoming transfers for each account.")
                .font(Theme.font(.caption))
                .foregroundStyle(Theme.muted)
        }
    }

    private func coverageRow(_ account: BillsMonth.Coverage, name: String?) -> some View {
        let shortfall = account.totalSen - account.moneyInSen
        return HStack(spacing: 10) {
            IconBadge(symbol: name == nil ? "questionmark.circle" : "creditcard")
            VStack(alignment: .leading, spacing: 3) {
                Text(name ?? "No account set")
                    .font(Theme.font(.subheadline, weight: .semibold))
                Text(name == nil ? "\(Money.format(account.totalSen)) in bills"
                     : "\(Money.format(account.totalSen)) in bills · \(Money.format(account.moneyInSen)) came in")
                    .font(Theme.font(.caption))
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 4)
            if name != nil {
                Text(shortfall > 0 ? "\(Money.format(shortfall)) short" : "Covered")
                    .font(Theme.font(.caption, weight: .semibold))
                    .foregroundStyle(shortfall > 0 ? Theme.warning : Theme.income)
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private func billRow(_ bill: BillOccurrence) -> some View {
        let subscription = bill.subscription
        let today = Ledger.calendar.startOfDay(for: .now)
        let missingAccount = !bill.isPaid && subscription.payment != .reminder && bill.accountID == nil
        let overdue = !bill.isPaid && bill.date < today
        return HStack(spacing: 8) {
            Button { toggle(bill) } label: {
                Image(systemName: bill.isPaid ? "checkmark.circle.fill" : "circle")
                    .font(Theme.font(.title2))
                    .foregroundStyle(bill.isPaid ? Theme.income : Theme.accentIcon)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(bill.isPaid ? "Undo payment for \(subscription.name)" : "Mark \(subscription.name) paid")
            .disabled(!bill.isPaid && subscription.payment == .automatic && bill.date > today)
            Button {
                form = .edit(subscription)
            } label: {
                HStack(spacing: 10) {
                    SubscriptionLogo(data: subscription.logo)
                        .frame(width: 36, height: 36)
                        .clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(subscription.name)
                            .font(Theme.font(.subheadline, weight: .semibold))
                            .strikethrough(bill.isPaid)
                            .foregroundStyle(bill.isPaid ? Theme.muted : Theme.text)
                        Text(billStatus(bill, needsAccount: missingAccount, overdue: overdue))
                            .font(Theme.font(.caption))
                            .foregroundStyle(overdue || missingAccount ? Theme.warning : Theme.muted)
                    }
                    Spacer(minLength: 4)
                    Text(Money.format(bill.amountSen))
                        .font(Theme.font(.subheadline, weight: .semibold))
                        .foregroundStyle(bill.isPaid ? Theme.muted : Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(1)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
    }

    private func billStatus(_ bill: BillOccurrence, needsAccount: Bool, overdue: Bool) -> String {
        if bill.transaction?.subscriptionPayment?.automatic == true { return "Paid automatically" }
        if bill.isPaid { return "Paid" }
        let day = Ledger.calendar.component(.day, from: bill.date)
        let ordinalDay = Self.ordinalDayFormatter.string(from: NSNumber(value: day)) ?? String(day)
        let due = overdue ? "Overdue since \(ordinalDay)" : "Due \(ordinalDay)"
        return needsAccount ? "\(due) · Choose account" : due
    }

    private func addBill() {
        var subscription = SubscriptionForm.newSubscription(categories: categories.map(\.value), showsInBills: true)
        if month != Ledger.startOfMonth(containing: .now) { subscription.nextBillingDate = month }
        form = .add(subscription)
    }

    private func toggle(_ bill: BillOccurrence) {
        do {
            if let transaction = bill.transaction {
                try repository.deleteTransaction(id: transaction.id)
            } else if bill.reminderCompleted {
                try repository.untickSubscriptionReminder(id: bill.subscription.id, billingDate: bill.date)
            } else if bill.subscription.payment != .reminder && bill.accountID == nil {
                form = .edit(bill.subscription)
            } else {
                try repository.tickSubscriptionBill(id: bill.subscription.id, billingDate: bill.date)
            }
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}
