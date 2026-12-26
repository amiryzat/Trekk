import SwiftData
import SwiftUI

enum LoanSettings {
    static let repaymentBudgetKey = "trekk.repaymentBudgetSen"
}

private enum LoansSheet: Identifiable {
    case addPlan
    case addPostpaid
    case addAccount
    case budget

    var id: String {
        switch self {
        case .addPlan: "add-plan"
        case .addPostpaid: "add-postpaid"
        case .addAccount: "add-account"
        case .budget: "budget"
        }
    }
}

/// The loans in Bills & Debt: every provider with its plans, the share of income they take, and the repayment budget.
struct LoansCard: View {
    let repository: Repository
    let open: (PayLaterRoute) -> Void

    @Query private var accountModels: [AccountModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @Query private var purchaseModels: [PayLaterPurchaseModel]
    @Query private var transactionModels: [TransactionModel]
    @Query private var recurringModels: [RecurringTransactionModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @AppStorage(LoanSettings.repaymentBudgetKey) private var budgetSen = 0
    @State private var sheet: LoansSheet?
    @State private var showingDSRInfo = false

    var body: some View {
        let snapshot = PayLaterSnapshot(accounts: accountModels, profiles: profileModels, purchases: purchaseModels,
                                        transactions: transactionModels)
        let ledger = snapshot.ledger
        let today = Date.now
        let thisMonth = ledger.monthlyCommitments(from: today, months: 1).first
        let dueThisMonth = (thisMonth?.confirmedSen ?? 0) + (thisMonth?.estimatedSen ?? 0)
        let income = monthlyIncome(snapshot)
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Button { showingDSRInfo = true } label: {
                        HStack(spacing: 3) {
                            Text(income > 0 ? "DSR \(dueThisMonth * 100 / income)%" : "DSR –")
                            Image(systemName: "info.circle")
                        }
                        .font(Theme.font(.caption, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel(income > 0 ? "Debt service ratio \(dueThisMonth * 100 / income) percent" : "Debt service ratio unavailable")
                    Spacer(minLength: 4)
                    Menu {
                        Button("Loan or instalment (BNPL)", systemImage: "bag") { sheet = .addPlan }
                        Button("Postpaid plan (Grab PayLater, etc.)", systemImage: "calendar.badge.plus") { sheet = .addPostpaid }
                        Button("PayLater account", systemImage: "creditcard") { sheet = .addAccount }
                    } label: {
                        Label("Add", systemImage: "plus")
                            .font(Theme.font(.caption, weight: .semibold))
                            .foregroundStyle(Theme.apricot)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.raised, in: .capsule)
                    }
                    .accessibilityLabel("Add loan or PayLater plan")
                }

                if budgetSen > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: min(Double(dueThisMonth) / Double(budgetSen), 1))
                            .tint(dueThisMonth > budgetSen ? Theme.warning : Theme.controlAccent)
                        Text("\(Money.format(dueThisMonth)) due this month of a \(Money.format(budgetSen)) repayment budget")
                            .font(Theme.font(.caption))
                            .foregroundStyle(dueThisMonth > budgetSen ? Theme.warning : Theme.muted)
                    }
                }

                let groups = groups(snapshot)
                ForEach(groups, id: \.accountID) { group in
                    if group.accountID != groups.first?.accountID { Divider().padding(.leading, 52) }
                    Button {
                        let running = snapshot.profile(group.accountID)?.isRunningBalance == true
                        open(group.plans.count == 1 && !running ? .purchase(group.plans[0].id) : .provider(group.accountID))
                    } label: {
                        row(group, snapshot: snapshot)
                    }
                    .buttonStyle(.press)
                }
                if groups.isEmpty {
                    Text("Add a PayLater plan or loan to see what's left and what's due each month.")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.muted)
                }

                Button { sheet = .budget } label: {
                    HStack {
                        Text(budgetSen > 0 ? "Repayment budget \(Money.format(budgetSen))/mo" : "Set a repayment budget")
                            .font(Theme.font(.subheadline, weight: .semibold))
                        Image(systemName: "chevron.right").font(Theme.font(.caption, weight: .semibold))
                    }
                    .foregroundStyle(Theme.apricot)
                }
                .buttonStyle(.press)
            }
            .padding(16)
            .card(radius: 18)
            .cardListRow()
            .alert("Debt service ratio", isPresented: $showingDSRInfo) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(income > 0
                     ? "PayLater and loan instalments due this month (\(Money.format(dueThisMonth))) as a share of monthly income (\(Money.format(income))). Income comes from More → Recurring, or last month's income when none is set up."
                     : "Add your salary in More → Recurring, or record income, so Trekk can compare instalments with what you earn.")
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .addPlan:
                    PayLaterPurchaseForm(repository: repository, snapshot: snapshot, categories: categoryModels.map(\.value), editing: nil)
                case .addPostpaid:
                    PayLaterPurchaseForm(repository: repository, snapshot: snapshot, categories: categoryModels.map(\.value),
                                         editing: nil, kind: .runningBalance)
                case .addAccount:
                    PayLaterAccountForm(repository: repository, account: nil, profile: nil)
                case .budget:
                    RepaymentBudgetForm()
                }
            }
        } header: {
            Text("Loans & BNPL").font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).textCase(nil).cardAlignedHeader()
        }
    }

    struct Group {
        let accountID: UUID
        let plans: [PayLaterPurchase]
    }

    private func groups(_ snapshot: PayLaterSnapshot) -> [Group] {
        let ledger = snapshot.ledger
        let all = snapshot.payLaterAccounts.map { account in
            Group(accountID: account.id, plans: snapshot.purchases
                .filter { $0.accountID == account.id && !$0.isCharge && ledger.remainingSen(for: $0.id) > 0 }
                .sorted { $0.purchaseDate < $1.purchaseDate })
        }
        // Providers with nothing owed stay reachable, below the others.
        return all.filter { ledger.outstandingSen(for: $0.accountID) > 0 } + all.filter { ledger.outstandingSen(for: $0.accountID) <= 0 }
    }

    private func row(_ group: Group, snapshot: PayLaterSnapshot) -> some View {
        let ledger = snapshot.ledger
        let name = snapshot.name(group.accountID)
        let profile = snapshot.profile(group.accountID)
        let provider = profile?.provider ?? .custom
        if profile?.isRunningBalance == true {
            let bill = ledger.bills.first { $0.accountID == group.accountID && $0.remainingSen > 0 }
            return LoanRow(provider: provider, logo: profile?.logo, title: name,
                           subtitle: ["Running balance", bill.map { "due \(PayLaterFormat.day($0.dueDate))" }].compactMap { $0 }.joined(separator: " · "),
                           amount: ledger.outstandingSen(for: group.accountID), monthly: nil,
                           overdue: bill?.status(today: .now) == .overdue)
        }
        if group.plans.count == 1, let plan = group.plans.first {
            let next = ledger.nextLine(for: plan.id)
            return LoanRow(provider: provider, logo: plan.logo, title: plan.item,
                           subtitle: [name, "\(ledger.paidCount(for: plan.id)) of \(ledger.lines(for: plan.id).count) paid",
                                      next.map { "due \(PayLaterFormat.day($0.dueDate))" }].compactMap { $0 }.joined(separator: " · "),
                           amount: ledger.remainingSen(for: plan.id), monthly: next?.remainingSen,
                           overdue: next.map { $0.dueDate < Ledger.calendar.startOfDay(for: .now) } ?? false)
        }
        let bill = ledger.bills.first { $0.accountID == group.accountID && $0.remainingSen > 0 }
        return LoanRow(provider: provider, logo: profile?.logo, title: name,
                       subtitle: [profile == nil ? "Tap to finish setup" : group.plans.isEmpty && bill == nil ? "Nothing owed"
                                  : "\(group.plans.count) plan\(group.plans.count == 1 ? "" : "s")",
                                  bill.map { "due \(PayLaterFormat.day($0.dueDate))" }].compactMap { $0 }.joined(separator: " · "),
                       amount: ledger.outstandingSen(for: group.accountID), monthly: bill?.remainingSen,
                       overdue: bill?.status(today: .now) == .overdue)
    }

    /// Recurring monthly income, or last month's confirmed income when none is set up.
    private func monthlyIncome(_ snapshot: PayLaterSnapshot) -> Int {
        let recurring = recurringModels.map(\.value).filter { $0.isRunning && $0.type == .income }.reduce(0) { $0 + $1.monthlySen }
        if recurring > 0 { return recurring }
        let lastMonth = Ledger.calendar.date(byAdding: .month, value: -1, to: .now) ?? .now
        return Ledger.totals(for: snapshot.transactions, inMonthOf: lastMonth).incomeSen
    }
}

private struct LoanRow: View {
    let provider: PayLaterProvider
    let logo: Data?
    let title: String
    let subtitle: String
    let amount: Int
    let monthly: Int?
    let overdue: Bool

    var body: some View {
        HStack(spacing: 12) {
            ProviderBadge(provider: provider, logo: logo, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text(subtitle).font(Theme.font(.caption)).foregroundStyle(overdue ? Theme.warning : Theme.muted).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.format(amount)).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                if let monthly {
                    Text("\(Money.format(monthly))/mo").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
            }
            .lineLimit(1)
            .layoutPriority(1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct RepaymentBudgetForm: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LoanSettings.repaymentBudgetKey) private var budgetSen = 0
    @State private var text = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Monthly repayment budget") { MoneyField(title: "0.00", text: $text) }
                } footer: {
                    Text("The most you want to spend on PayLater and loan instalments each month. Bills & Debt shows how this month's instalments compare. Leave empty to turn it off.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
            }
            .themedForm()
            .navigationTitle("Repayment budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if text.trimmingCharacters(in: .whitespaces).isEmpty { budgetSen = 0; dismiss(); return }
                        switch Money.parse(text) {
                        case .success(let sen): budgetSen = sen; dismiss()
                        case .failure(let error): errorMessage = message(for: error)
                        }
                    }
                }
            }
            .onAppear { text = budgetSen > 0 ? Money.plain(budgetSen) : "" }
            .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }
}

// MARK: - Provider

/// One provider: what is due this month, each plan in that bill, and the payment button.
struct PayLaterProviderView: View {
    let repository: Repository
    let accountID: UUID

    @Query private var accountModels: [AccountModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @Query private var purchaseModels: [PayLaterPurchaseModel]
    @Query private var transactionModels: [TransactionModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var route: PayLaterRoute?
    @State private var paying = false
    @State private var editingAccount = false
    @State private var addingPlan = false
    @State private var addingStatement = false

    var body: some View {
        let snapshot = PayLaterSnapshot(accounts: accountModels, profiles: profileModels, purchases: purchaseModels,
                                        transactions: transactionModels)
        let ledger = snapshot.ledger
        let thisMonth = Ledger.startOfMonth(containing: .now)
        let running = snapshot.profile(accountID)?.isRunningBalance == true
        let bills = ledger.bills.filter { $0.accountID == accountID }
        let bill = bills.first { $0.month == thisMonth && $0.remainingSen > 0 } ?? bills.first { $0.remainingSen > 0 }
        let plans = snapshot.purchases.filter { $0.accountID == accountID && !$0.isCharge }
        let profile = snapshot.profile(accountID)
        List {
            VStack(alignment: .leading, spacing: 8) {
                Text(bill == nil ? "Nothing due" : bill?.month == thisMonth ? "Due this month" : "Next bill")
                    .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(.white.opacity(0.56))
                Text(Money.format(bill?.remainingSen ?? 0)).font(Theme.font(.largeTitle, weight: .bold)).foregroundStyle(.white)
                if let bill {
                    let status = bill.status(today: .now)
                    let open = bill.lines.filter { $0.remainingSen > 0 }.count
                    Text("\(open) \(running ? "bill" : "instalment")\(open == 1 ? "" : "s"), \(status == .overdue ? "overdue since" : "due") \(PayLaterFormat.day(bill.dueDate))")
                        .font(Theme.font(.subheadline)).foregroundStyle(status == .overdue ? Theme.accountAccent : .white.opacity(0.62))
                } else {
                    Text(running ? "Add this month's bill when it arrives." : "Nothing left to pay.")
                        .font(Theme.font(.subheadline)).foregroundStyle(.white.opacity(0.62))
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: 24, account: true)
            .cardListRow()

            if let bill {
                Section {
                    VStack(spacing: 0) {
                        ForEach(bill.lines) { line in
                            if line.id != bill.lines.first?.id { Divider() }
                            Button { route = .purchase(line.purchaseID) } label: { planLine(line, ledger: ledger, running: running) }
                                .buttonStyle(.press)
                                .disabled(line.isCharge)
                        }
                    }
                    .padding(.horizontal, 14)
                    .card(radius: 20)
                    .cardListRow()
                } header: {
                    HStack {
                        Text("This bill").foregroundStyle(Theme.muted).font(Theme.font(.headline, weight: .semibold))
                        Spacer()
                        Text("\(Money.format(ledger.outstandingSen(for: accountID))) left in total")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                    .textCase(nil)
                    .cardAlignedHeader()
                }
            }

            let others = plans.filter { plan in bill?.lines.contains { $0.purchaseID == plan.id } != true && ledger.remainingSen(for: plan.id) > 0 }
                .sorted { ledger.remainingSen(for: $0.id) > ledger.remainingSen(for: $1.id) }
            if !others.isEmpty {
                Section {
                    VStack(spacing: 0) {
                        ForEach(others) { plan in
                            if plan.id != others.first?.id { Divider() }
                            Button { route = .purchase(plan.id) } label: {
                                LoanRow(provider: profile?.provider ?? .custom, logo: plan.logo, title: plan.item,
                                        subtitle: "\(ledger.paidCount(for: plan.id)) of \(ledger.lines(for: plan.id).count) paid",
                                        amount: ledger.remainingSen(for: plan.id), monthly: ledger.nextLine(for: plan.id)?.remainingSen,
                                        overdue: false)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.press)
                        }
                    }
                    .padding(.horizontal, 14)
                    .card(radius: 20)
                    .cardListRow()
                } header: {
                    Text("Other plans").foregroundStyle(Theme.muted).font(Theme.font(.headline, weight: .semibold)).textCase(nil).cardAlignedHeader()
                }
            }

            if let profile, !profile.isRunningBalance {
                Text(profile.provider.summary).font(Theme.font(.caption)).foregroundStyle(Theme.muted).cardListRow()
            }
        }
        .listStyle(.plain)
        .themedScroll()
        .navigationDestination(item: $route) { route in
            switch route {
            case .bill(let id): PayLaterBillDetailView(repository: repository, billID: id)
            case .purchase(let id): PayLaterPurchaseDetailView(repository: repository, purchaseID: id)
            case .provider(let id): PayLaterProviderView(repository: repository, accountID: id)
            }
        }
        .navigationTitle(snapshot.name(accountID))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 10) {
                    ProviderBadge(provider: profile?.provider ?? .custom, logo: profile?.logo, size: 34)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(snapshot.name(accountID)).font(Theme.font(.headline, weight: .semibold))
                        let open = plans.filter { ledger.remainingSen(for: $0.id) > 0 }.count
                        Text(running ? "Running balance" : "\(open) plan\(open == 1 ? "" : "s")")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if running {
                        Button("Add this month's bill", systemImage: "plus") { addingStatement = true }
                    } else {
                        Button("Add plan", systemImage: "bag") { addingPlan = true }
                    }
                    if let bill { Button("Bill details", systemImage: "list.bullet") { route = .bill(bill.id) } }
                    Button("Provider settings", systemImage: "slider.horizontal.3") { editingAccount = true }
                } label: { Label("More", systemImage: "ellipsis") }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if running && bill == nil {
                bottomButton("Add this month's bill") { addingStatement = true }
            } else if let bill {
                bottomButton("Pay \(Money.format(bill.remainingSen))") { paying = true }
            }
        }
        .sheet(isPresented: $paying) {
            PayLaterPaymentForm(repository: repository, snapshot: snapshot, accountID: accountID, suggestedSen: bill?.remainingSen)
        }
        .sheet(isPresented: $editingAccount) {
            if let account = snapshot.accounts.first(where: { $0.id == accountID }) {
                PayLaterAccountForm(repository: repository, account: account, profile: profile)
            }
        }
        .sheet(isPresented: $addingStatement) {
            PayLaterStatementForm(repository: repository, accountID: accountID,
                                  previous: plans.max { $0.purchaseDate < $1.purchaseDate }, cashAccounts: snapshot.cashAccounts)
        }
        .sheet(isPresented: $addingPlan) {
            PayLaterPurchaseForm(repository: repository, snapshot: snapshot, categories: categoryModels.map(\.value),
                                 editing: nil, accountID: accountID)
        }
    }

    private func bottomButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(.headline, weight: .semibold))
                .foregroundStyle(Theme.onAction)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Theme.actionFill, in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.press)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background {
            Theme.canvas.ignoresSafeArea()
                .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
        }
    }

    private func planLine(_ line: PayLaterLine, ledger: PayLaterLedger, running: Bool) -> some View {
        let paid = ledger.paidCount(for: line.purchaseID)
        let count = max(ledger.lines(for: line.purchaseID).count, 1)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(line.item).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                if line.isEstimate { AmountKindTag(kind: .estimate) }
                Spacer()
                Text(Money.format(line.remainingSen > 0 ? line.remainingSen : line.amountSen))
                    .font(Theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(line.remainingSen > 0 ? Theme.text : Theme.muted)
            }
            if !running { ProgressView(value: Double(paid), total: Double(count)).tint(Theme.controlAccent) }
            Text(line.isCharge ? "Confirmed late charge"
                 : running ? (line.remainingSen == 0 ? "Paid" : "Due \(PayLaterFormat.day(line.dueDate))")
                 : "\(paid) of \(count) paid · \(line.remainingSen == 0 ? "paid" : "due \(PayLaterFormat.day(line.dueDate))")")
                .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Settle in full

struct PayLaterSettleForm: View {
    let repository: Repository
    let snapshot: PayLaterSnapshot
    let purchase: PayLaterPurchase

    @Environment(\.dismiss) private var dismiss
    @State private var quoteText: String
    @State private var fromAccountID: UUID?
    @State private var date = Date.now
    @State private var errorMessage: String?
    @State private var question: LoggedPaymentQuestion?

    init(repository: Repository, snapshot: PayLaterSnapshot, purchase: PayLaterPurchase) {
        self.repository = repository
        self.snapshot = snapshot
        self.purchase = purchase
        _quoteText = State(initialValue: Money.plain(snapshot.ledger.remainingSen(for: purchase.id)))
        _fromAccountID = State(initialValue: purchase.paidFromAccountID ?? snapshot.cashAccounts.first?.id)
    }

    var body: some View {
        let remaining = snapshot.ledger.remainingSen(for: purchase.id)
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Amount quoted") { MoneyField(text: $quoteText) }
                    Picker("Paid from", selection: $fromAccountID) {
                        if fromAccountID == nil { Text("Choose").tag(UUID?.none) }
                        ForEach(snapshot.cashAccounts) { Text($0.name).tag(Optional($0.id)) }
                    }
                    DatePicker("Paid on", selection: $date, displayedComponents: .date)
                        .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                } footer: {
                    let note: String = {
                        guard case .success(let quote) = Money.parse(quoteText) else { return "" }
                        if quote < remaining { return " The \(Money.format(remaining - quote)) you save is recorded as an early-settlement rebate." }
                        if quote > remaining { return " The extra \(Money.format(quote - remaining)) is recorded as a fee correction." }
                        return ""
                    }()
                    Text("\(Money.format(remaining)) is left on this plan. Enter the amount your lender quoted to pay it off now.\(note)")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }
                .listRowBackground(Theme.card)
            }
            .themedForm()
            .navigationTitle("Settle in full")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .loggedPaymentQuestion($question)
            .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func save(_ logged: LoggedPaymentFound.Answer = .ask) {
        guard let fromAccountID else { errorMessage = "Choose the account the payment came from."; return }
        switch Money.parse(quoteText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let quote):
            do {
                try repository.settlePayLaterPurchase(purchaseID: purchase.id, quotedSen: quote, date: date,
                                                      fromAccountID: fromAccountID, logged: logged)
                dismiss()
            } catch let found as LoggedPaymentFound {
                question = LoggedPaymentQuestion(payments: found.payments, record: save)
            } catch { errorMessage = userMessage(for: error) }
        }
    }
}
