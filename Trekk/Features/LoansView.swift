import SwiftData
import SwiftUI

enum LoanSettings {
    static let repaymentBudgetKey = "trekk.repaymentBudgetSen"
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
                    Text("The most you want to spend on instalments each month.")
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

    @Debts private var debts
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var route: PayLaterRoute?
    @State private var paying = false
    @State private var editingAccount = false
    @State private var addingPlan = false
    @State private var addingStatement = false

    var body: some View {
        let snapshot = debts
        let ledger = snapshot.ledger
        let thisMonth = Ledger.startOfMonth(containing: .now)
        let running = snapshot.profile(accountID)?.isRunningBalance == true
        // An overdue bill comes before this month's.
        let bill = ledger.bills.first { $0.accountID == accountID && $0.remainingSen > 0 }
        let plans = snapshot.purchases.filter { $0.accountID == accountID && !$0.isCharge }
        let profile = snapshot.profile(accountID)
        CardPage {
            VStack(alignment: .leading, spacing: 6) {
                if let bill { DueText(PayLaterFormat.due(bill.dueDate), warns: bill.status(today: .now) == .overdue) }
                RollingText(bill.map { Money.format($0.remainingSen) } ?? "Nothing due", font: Theme.font(.largeTitle, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                let owed = ledger.outstandingSen(for: accountID)
                if owed != bill?.remainingSen && owed > 0 { RollingText("\(Money.format(owed)) owed in total", font: Theme.font(.subheadline), color: Theme.muted) }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: 22)
            .cardListRow()

            if let bill {
                Text(bill.month > thisMonth ? "Next bill" : "This bill").foregroundStyle(Theme.text).cardAlignedHeader().accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(bill.lines) { line in
                        if line.id != bill.lines.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5) }
                        let purchase = snapshot.purchases.first { $0.id == line.purchaseID }
                        Button { route = .purchase(line.purchaseID) } label: {
                            ScheduleRow(provider: profile?.provider ?? .custom, logo: purchase?.logo ?? profile?.logo, title: line.item, line: line)
                        }.buttonStyle(.press)
                    }
                }
                .padding(.horizontal, 14)
                .card(radius: 20)
                .cardListRow()
            }

            let others = plans.filter { plan in bill?.lines.contains { $0.purchaseID == plan.id } != true }
            planRows("Other plans", others.filter { ledger.remainingSen(for: $0.id) > 0 }, snapshot)
            planRows("Completed", others.filter { ledger.remainingSen(for: $0.id) <= 0 }, snapshot)
        }
        .themedScroll()
        .debtPages($route, repository: repository)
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
                        Button("Add this month's bill", glyph: "plus") { addingStatement = true }
                    } else {
                        Button("Add plan", glyph: "bag") { addingPlan = true }
                    }
                    Button("Provider settings", glyph: "slider.horizontal.3") { editingAccount = true }
                } label: { Label("More", glyph: "ellipsis") }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if running && bill == nil {
                BottomButton("Add this month's bill") { addingStatement = true }
            } else if bill != nil {
                BottomButton("Record payment") { paying = true }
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

    @ViewBuilder private func planRows(_ title: String, _ plans: [PayLaterPurchase], _ snapshot: PayLaterSnapshot) -> some View {
        if !plans.isEmpty {
            let ledger = snapshot.ledger
            Text(title).foregroundStyle(Theme.text).cardAlignedHeader().accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(plans.sorted { $0.purchaseDate > $1.purchaseDate }) { plan in
                    let left = ledger.remainingSen(for: plan.id)
                    Button { route = .purchase(plan.id) } label: {
                        DebtRow(provider: nil, title: plan.item,
                                status: left > 0 ? "\(ledger.paidCount(for: plan.id)) of \(ledger.lines(for: plan.id).count) paid" : plan.endTitle, warns: false,
                                amount: Money.format(left > 0 ? left : plan.totalRepaymentSen), quiet: left <= 0)
                    }
                    .buttonStyle(.press)
                }
            }
            .padding(.horizontal, 14)
            .card(radius: 20)
            .cardListRow()
        }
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
                    AccountPicker(title: "Paid from", accounts: snapshot.cashAccounts, selection: $fromAccountID)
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
