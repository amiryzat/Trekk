import SwiftData
import SwiftUI

/// Everything owed on one page: what to pay this month, and the debt behind it.
struct BillsAndDebtView: View {
    let repository: Repository

    @State private var showsDebt = false
    /// Kept here, so a look at Debt doesn't lose the chosen month.
    @State private var month = Ledger.startOfMonth(containing: .now)

    var body: some View {
        Group {
            if showsDebt { PayLaterView(repository: repository) } else { BillsView(repository: repository, month: $month) }
        }
        .safeAreaBar(edge: .top) {
            Picker("Show", selection: $showsDebt) {
                Text("Bills").tag(false)
                Text("Debt").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .navigationTitle("Bills & Debt")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { BillSplitView(repository: repository) } label: { Label("Bill Splits", systemImage: "divide.circle") }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The same page opened on top of another one.
struct BillsAndDebtSheet: View {
    let repository: Repository
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BillsAndDebtView(repository: repository)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// The monthly checklist.
struct BillsView: View {
    let repository: Repository
    @Binding var month: Date

    private static let ordinalDayFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_MY")
        formatter.numberStyle = .ordinal
        return formatter
    }()

    @Query private var subscriptionModels: [SubscriptionModel]
    @Query private var transactions: [TransactionModel]
    @Query(sort: \AccountModel.name) private var accounts: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categories: [CategoryModel]
    @Query private var payLaterProfiles: [PayLaterAccountModel]
    @Query private var payLaterPurchases: [PayLaterPurchaseModel]
    @State private var form: SubscriptionForm.Presentation?
    /// A bill whose amount changes, waiting for what was paid.
    @State private var paying: BillOccurrence?
    @State private var paidText = ""
    @State private var errorMessage: String?
    @State private var paidCount = 0
    @State private var question: LoggedPaymentQuestion?

    var body: some View {
        let summary = BillsMonth(containing: month, subscriptions: subscriptionModels.map(\.value),
                                 transactions: transactions.map(\.value))
        let plans = planItems()
        let planTotal = plans.reduce(0) { $0 + $1.line.amountSen }
        let planPaid = plans.reduce(0) { $0 + ($1.line.remainingSen == 0 ? $1.line.amountSen : $1.line.paidSen) }
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                monthPicker
                summaryCard(summary, planTotal: planTotal, planPaid: planPaid)
                if !summary.coverage.isEmpty {
                    coverageSection(summary.coverage)
                }
                if summary.bills.isEmpty && plans.isEmpty {
                    ContentUnavailableView("No bills this month", systemImage: "calendar.badge.checkmark")
                        .belowCards()
                } else if !summary.bills.isEmpty {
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
                if !plans.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("PayLater & loans")
                            .font(Theme.font(.headline, weight: .semibold))
                            .accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(plans, id: \.line.id) { item in
                                if item.line.id != plans.first?.line.id { Divider().padding(.leading, 56) }
                                planRow(item.purchase, item.line)
                            }
                        }
                        .padding(.horizontal, 12)
                        .card(radius: 22)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .themedScroll()
        .sensoryFeedback(.success, trigger: paidCount)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Add", systemImage: "plus", action: addBill) }
        }
        .sheet(item: $form) { presentation in
            SubscriptionForm(repository: repository, accounts: accounts.map(\.value),
                             categories: categories.map(\.value), presentation: presentation)
        }
        .alert("Pay \(paying?.subscription.name ?? "bill")", isPresented: Binding(
            get: { paying != nil }, set: { if !$0 { paying = nil } }
        ), presenting: paying) { bill in
            TextField("Amount (RM)", text: $paidText).keyboardType(.decimalPad)
                .onChange(of: paidText) { _, value in let limited = Money.limitDecimals(value); if limited != value { paidText = limited } }
            Button("Mark paid") { pay(bill) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("How much was it this time?") }
        .alert("Couldn't update bill", isPresented: Binding(
            get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
        .loggedPaymentQuestion($question)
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
        .buttonStyle(.press)
        .accessibilityLabel(label)
    }

    private func summaryCard(_ summary: BillsMonth, planTotal: Int, planPaid: Int) -> some View {
        let total = summary.totalSen + planTotal
        let paid = summary.paidSen + planPaid
        let difference = summary.moneyInSen - total
        let progress = total > 0 ? CGFloat(paid) / CGFloat(total) : 0
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(month == Ledger.startOfMonth(containing: .now) ? "Remaining this month" : "Remaining")
                    .font(Theme.font(.subheadline))
                    .foregroundStyle(Theme.muted)
                Text(Money.format(total - paid))
                    .font(Theme.font(.largeTitle, weight: .bold))
                    .foregroundStyle(Theme.text)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) { metrics(paid: paid, total: total, moneyIn: summary.moneyInSen) }
                    .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) { metrics(paid: paid, total: total, moneyIn: summary.moneyInSen) }
            }
            ProgressView(value: min(max(progress, 0), 1))
                .tint(Theme.controlAccent)
                .accessibilityLabel("Bills paid")
            Text(coverageCaption(difference, hasBills: total != 0))
                .font(Theme.font(.caption))
                .foregroundStyle(difference < 0 ? Theme.warning : Theme.muted)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
    }

    @ViewBuilder private func metrics(paid: Int, total: Int, moneyIn: Int) -> some View {
        metric("Paid", paid, color: Theme.income)
        metric("Total", total, color: Theme.text)
        metric("Money in", moneyIn, color: Theme.income)
    }

    /// Instalments of plans tracked in Bills that fall in the selected month.
    private func planItems() -> [(purchase: PayLaterPurchase, line: PayLaterLine)] {
        let purchases = payLaterPurchases.map(\.value)
        let tracked = Dictionary(purchases.filter(\.tracksInBills).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        guard !tracked.isEmpty else { return [] }
        let ledger = PayLaterLedger(purchases: purchases, payments: PayLaterLedger.payments(
            from: transactions.map(\.value), purchases: purchases, accountIDs: Set(purchases.map(\.accountID) + payLaterProfiles.map(\.id))))
        return ledger.lines.compactMap { line in
            guard let purchase = tracked[line.purchaseID], Ledger.startOfMonth(containing: line.dueDate) == month else { return nil }
            return (purchase, line)
        }
        .sorted { $0.line.dueDate == $1.line.dueDate ? $0.purchase.item < $1.purchase.item : $0.line.dueDate < $1.line.dueDate }
    }

    private func planRow(_ purchase: PayLaterPurchase, _ line: PayLaterLine) -> some View {
        let today = Ledger.calendar.startOfDay(for: .now)
        let paid = line.remainingSen == 0
        let overdue = !paid && line.dueDate < today
        let needsAccount = !paid && purchase.paymentMode != .reminder && purchase.paidFromAccountID == nil
        let profile = payLaterProfiles.first { $0.id == purchase.accountID }?.value
        let accountName = accounts.first { $0.id == purchase.accountID }?.name
        // A running balance's bill is shown under its line's name.
        let title = profile?.isRunningBalance == true ? (accountName ?? purchase.item) : purchase.item
        let prefix = profile?.isRunningBalance == true ? purchase.item : "\(line.number) of \(line.count)"
        let day = Ledger.calendar.component(.day, from: line.dueDate)
        let ordinal = Self.ordinalDayFormatter.string(from: NSNumber(value: day)) ?? String(day)
        let status = paid ? (line.paidOutside ? "Paid" : "Paid · \(Money.format(line.amountSen))")
            : overdue ? "Overdue since \(ordinal)" : line.paidSen > 0 ? "\(Money.format(line.paidSen)) paid · due \(ordinal)" : "Due \(ordinal)"
        return HStack(spacing: 8) {
            Button { togglePlan(purchase, line) } label: {
                Image(systemName: paid ? "checkmark.circle.fill" : "circle")
                    .font(Theme.font(.title2))
                    .foregroundStyle(paid ? Theme.income : Theme.accentIcon)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityLabel(paid ? "Undo payment for \(title)" : "Mark \(title) paid")
            .disabled(!paid && purchase.paymentMode == .automatic && line.dueDate > today)
            ProviderBadge(provider: profile?.provider ?? .custom, logo: purchase.logo ?? profile?.logo, size: 36)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Theme.font(.subheadline, weight: .semibold))
                    .strikethrough(paid)
                    .foregroundStyle(paid ? Theme.muted : Theme.text)
                Text("\(prefix) · \(status)\(needsAccount ? " · Choose account" : "")")
                    .font(Theme.font(.caption))
                    .foregroundStyle(overdue || needsAccount ? Theme.warning : Theme.muted)
            }
            Spacer(minLength: 4)
            Text(Money.format(paid ? line.amountSen : line.remainingSen))
                .font(Theme.font(.subheadline, weight: .semibold))
                .foregroundStyle(paid ? Theme.muted : Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
        }
        .frame(minHeight: 54)
        .padding(.vertical, 4)
    }

    private func togglePlan(_ purchase: PayLaterPurchase, _ line: PayLaterLine, logged: LoggedPaymentFound.Answer = .ask) {
        do {
            if line.remainingSen == 0 {
                try repository.untickPayLaterInstalment(purchaseID: purchase.id, number: line.number)
            } else {
                try repository.tickPayLaterInstalment(purchaseID: purchase.id, number: line.number, logged: logged)
                paidCount += 1
            }
        } catch let found as LoggedPaymentFound {
            question = LoggedPaymentQuestion(payments: found.payments) { togglePlan(purchase, line, logged: $0) }
        } catch {
            errorMessage = userMessage(for: error)
        }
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
            .buttonStyle(.press)
            .accessibilityLabel(bill.isPaid ? "Undo payment for \(subscription.name)" : "Mark \(subscription.name) paid")
            .disabled(!bill.isPaid && subscription.payment == .automatic && !subscription.asksAmount && bill.date > today)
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
                    Text(bill.isPaid && bill.transaction != nil ? Money.format(bill.amountSen) : subscription.amountText)
                        .font(Theme.font(.subheadline, weight: .semibold))
                        .foregroundStyle(bill.isPaid ? Theme.muted : Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(1)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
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
            } else if bill.subscription.asksAmount {
                paidText = bill.amountSen > 0 ? Money.plain(bill.amountSen) : ""
                paying = bill
            } else {
                try repository.tickSubscriptionBill(id: bill.subscription.id, billingDate: bill.date)
                paidCount += 1
            }
        } catch {
            errorMessage = userMessage(for: error)
        }
    }

    private func pay(_ bill: BillOccurrence) {
        switch Money.parse(paidText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            do {
                try repository.tickSubscriptionBill(id: bill.subscription.id, billingDate: bill.date, amountSen: sen)
                paidCount += 1
            }
            catch { errorMessage = userMessage(for: error) }
        }
    }
}
