import SwiftData
import SwiftUI

/// Everything the PayLater screens derive from the store, rebuilt on every change so figures stay current.
struct PayLaterSnapshot {
    let accounts: [Account]
    let profiles: [PayLaterAccount]
    let purchases: [PayLaterPurchase]
    let transactions: [Transaction]
    let ledger: PayLaterLedger

    init(accounts: [AccountModel], profiles: [PayLaterAccountModel], purchases: [PayLaterPurchaseModel],
         transactions: [TransactionModel]) {
        self.accounts = accounts.map(\.value).inOrder
        self.profiles = profiles.map(\.value)
        self.purchases = purchases.map(\.value)
        self.transactions = transactions.map(\.value)
        ledger = PayLaterLedger(purchases: self.purchases, payments: PayLaterLedger.payments(
            from: self.transactions, purchases: self.purchases,
            accountIDs: Set(self.purchases.map(\.accountID) + self.profiles.map(\.id))))
    }

    var payLaterAccounts: [Account] { accounts.filter { $0.provider == .paylater } }
    var cashAccounts: [Account] { accounts.filter { $0.provider != .paylater } }
    var hasCashAccount: Bool { accounts.contains { $0.provider != .paylater && $0.provider != .creditCard } }

    func name(_ accountID: UUID?) -> String {
        accounts.first { $0.id == accountID }?.name ?? "Unknown account"
    }

    func profile(_ accountID: UUID) -> PayLaterAccount? { profiles.first { $0.id == accountID } }

    /// Payments for this account's plans (and transfers into it from builds before 65), newest first.
    func payments(for accountID: UUID) -> [Transaction] {
        let plans = Set(purchases.filter { $0.accountID == accountID }.map(\.id))
        return transactions.filter {
            $0.status == .confirmed && ($0.payLaterPurchaseID.map(plans.contains) == true
                || ($0.type == .transfer && $0.destinationAccountID == accountID))
        }.sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) }
    }

    func cashBalanceSen() -> Int { CashForecastBuilder.cashBalanceSen(accounts: accounts, transactions: transactions) }

    func events(today: Date, through end: Date, recurring: [RecurringTransaction], subscriptions: [Subscription]) -> [CashEvent] {
        CashForecastBuilder.events(today: today, through: end, recurring: recurring, subscriptions: subscriptions, payLater: ledger)
    }

    func forecast(today: Date, days: Int, recurring: [RecurringTransaction], subscriptions: [Subscription],
                  essentialMonthlySen: Int, bufferSen: Int) -> CashForecast {
        let end = Ledger.calendar.date(byAdding: .day, value: days, to: today) ?? today
        return CashForecast(today: today, startBalanceSen: cashBalanceSen(),
                            events: events(today: today, through: end, recurring: recurring, subscriptions: subscriptions),
                            essentialMonthlySen: essentialMonthlySen, bufferSen: bufferSen, horizonDays: days)
    }
}

enum PayLaterFormat {
    static let locale = Locale(identifier: "en_MY")
    static func day(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).day().month(.abbreviated).locale(locale))
    }
    static func dayYear(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).day().month(.abbreviated).year().locale(locale))
    }
    static func monthTitle(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).month(.wide).locale(locale))
    }
    static func month(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).month(.abbreviated).year().locale(locale))
    }
    static func stamp(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone).locale(locale))
    }

    static func color(_ status: PayLaterBillStatus) -> Color {
        switch status {
        case .overdue: Theme.warning
        case .dueToday: Theme.amber
        case .paid, .paidLate: Theme.income
        case .partiallyPaid: Theme.apricot
        case .upcoming: Theme.muted
        }
    }
}

/// Small label that keeps confirmed, estimated and possible amounts visibly apart.
struct AmountKindTag: View {
    enum Kind { case estimate, possible, confirmed }
    let kind: Kind

    var body: some View {
        Text(kind == .estimate ? "Estimate" : kind == .possible ? "Possible fee" : "Confirmed")
            .font(Theme.font(.caption2, weight: .semibold))
            .foregroundStyle(kind == .possible ? Theme.warning : kind == .estimate ? Theme.apricot : Theme.income)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .overlay {
                Capsule().strokeBorder(kind == .possible ? Theme.warning : kind == .estimate ? Theme.apricot : Theme.income,
                                       style: StrokeStyle(lineWidth: 1, dash: kind == .confirmed ? [] : [3, 2]))
            }
    }
}

struct CashSettings {
    static let bufferKey = "trekk.cashBufferSen"
    static let essentialKey = "trekk.essentialMonthlySen"
}

enum PayLaterRoute: Hashable {
    case bill(PayLaterBill.ID)
    case purchase(UUID)
    case provider(UUID)
}

enum PayLaterSheet: Identifiable {
    case addAccount
    case editAccount(Account)
    case addPurchase
    case payment(accountID: UUID, amountSen: Int?)
    case cashSettings

    var id: String {
        switch self {
        case .addAccount: "add-account"
        case .editAccount(let account): "account-\(account.id)"
        case .addPurchase: "add-purchase"
        case .payment(let id, _): "payment-\(id)"
        case .cashSettings: "cash-settings"
        }
    }
}

struct PayLaterView: View {
    let repository: Repository

    @Query private var accountModels: [AccountModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @Query private var purchaseModels: [PayLaterPurchaseModel]
    @Query private var transactionModels: [TransactionModel]
    @Query private var recurringModels: [RecurringTransactionModel]
    @Query private var subscriptionModels: [SubscriptionModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @AppStorage(CashSettings.bufferKey) private var bufferSen = 0
    @AppStorage(CashSettings.essentialKey) private var essentialMonthlySen = 0
    @State private var sheet: PayLaterSheet?
    @State private var route: PayLaterRoute?
    @State private var errorMessage: String?

    var body: some View {
        let snapshot = PayLaterSnapshot(accounts: accountModels, profiles: profileModels, purchases: purchaseModels,
                                        transactions: transactionModels)
        let today = Date.now
        let forecast = snapshot.forecast(today: today, days: 90, recurring: recurringModels.map(\.value),
                                         subscriptions: subscriptionModels.map(\.value),
                                         essentialMonthlySen: essentialMonthlySen, bufferSen: bufferSen)
        List {
            Section {
                summaryCard(snapshot, today: today).cardListRow()
                let possible = snapshot.ledger.possibleLateCharges(accounts: snapshot.profiles, purchases: snapshot.purchases, today: today)
                if !possible.isEmpty { possibleFeesCard(possible, snapshot: snapshot).cardListRow() }
                commitmentsCard(snapshot, today: today).cardListRow()
                forecastCard(forecast).cardListRow()
            }

            billsSection(snapshot, today: today)

            Section {
                if snapshot.payLaterAccounts.isEmpty {
                    Text("Add your SPayLater, TikTok PayLater or other PayLater account to start tracking purchases.")
                        .font(Theme.font(.subheadline))
                        .foregroundStyle(Theme.muted)
                        .cardListRow()
                }
                ForEach(snapshot.payLaterAccounts) { account in
                    Button {
                        if snapshot.profile(account.id) == nil { sheet = .editAccount(account) } else { route = .provider(account.id) }
                    } label: { accountRow(account, snapshot: snapshot) }
                        .buttonStyle(.press)
                        .cardListRow()
                }
            } header: {
                header("PayLater accounts") { sheet = .addAccount }
            }

            Section {
                let purchases = snapshot.purchases.filter { !$0.isCharge }
                    .sorted { $0.purchaseDate > $1.purchaseDate }
                if purchases.isEmpty {
                    Text(snapshot.profiles.isEmpty ? "Add a PayLater account first." : "No purchases yet.")
                        .font(Theme.font(.subheadline))
                        .foregroundStyle(Theme.muted)
                        .cardListRow()
                }
                ForEach(purchases) { purchase in
                    Button { route = .purchase(purchase.id) } label: { purchaseRow(purchase, snapshot: snapshot) }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("paylater-purchase")
                        .cardListRow()
                }
            } header: {
                header("Purchases", add: snapshot.profiles.isEmpty ? nil : { sheet = .addPurchase })
            }

            Section {
                NavigationLink { AffordabilityView(repository: repository) } label: {
                    CardRow(symbol: "scalemass", title: "Can I afford it?", subtitle: "Check a new instalment against your cash")
                }
                .buttonStyle(.press)
                .cardListRow()
                NavigationLink { SpendingInsightsView() } label: {
                    CardRow(symbol: "lightbulb", title: "Spending insights", subtitle: "Patterns, bill clusters and low-cash dates")
                }
                .buttonStyle(.press)
                .cardListRow()
            } header: {
                Text("Tools").font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).textCase(nil).cardAlignedHeader()
            }
        }
        .listStyle(.plain)
        .navigationLinkIndicatorVisibility(.hidden)
        .themedScroll()
        .navigationDestination(item: $route) { route in
            switch route {
            case .bill(let id): PayLaterBillDetailView(repository: repository, billID: id)
            case .purchase(let id): PayLaterPurchaseDetailView(repository: repository, purchaseID: id)
            case .provider(let id): PayLaterProviderView(repository: repository, accountID: id)
            }
        }
        .navigationTitle("Bills & Debt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Add PayLater Account", systemImage: "calendar.badge.plus") { sheet = .addAccount }
                    Button("Add Plan", systemImage: "bag") { sheet = .addPurchase }
                        .disabled(snapshot.profiles.isEmpty)
                    if let first = snapshot.payLaterAccounts.first(where: { snapshot.profile($0.id) != nil }) {
                        Button("Record Payment", systemImage: "arrow.right.circle") {
                            sheet = .payment(accountID: snapshot.ledger.nextBill()?.accountID ?? first.id, amountSen: nil)
                        }
                    }
                    Button("Cash Forecast Settings", systemImage: "slider.horizontal.3") { sheet = .cashSettings }
                } label: { Label("Add", systemImage: "plus") }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .addAccount:
                PayLaterAccountForm(repository: repository, account: nil, profile: nil)
            case .editAccount(let account):
                PayLaterAccountForm(repository: repository, account: account, profile: snapshot.profile(account.id))
            case .addPurchase:
                PayLaterPurchaseForm(repository: repository, snapshot: snapshot, categories: categoryModels.map(\.value), editing: nil)
            case .payment(let accountID, let amount):
                PayLaterPaymentForm(repository: repository, snapshot: snapshot, accountID: accountID, suggestedSen: amount)
            case .cashSettings:
                CashSettingsForm()
            }
        }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func header(_ title: String, add: (() -> Void)?) -> some View {
        HStack {
            Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
            Spacer()
            if let add { AddPill(action: add).accessibilityLabel("Add to \(title)") }
        }
        .textCase(nil)
        .cardAlignedHeader()
    }

    // MARK: Cards

    private func summaryCard(_ snapshot: PayLaterSnapshot, today: Date) -> some View {
        let ledger = snapshot.ledger
        let credit = ledger.creditSen.values.reduce(0, +)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("PayLater debt").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                Text(Money.format(ledger.outstandingSen))
                    .font(Theme.font(.largeTitle, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .contentTransition(.numericText())
                if credit > 0 {
                    Text("Plus \(Money.format(credit)) paid in advance (credit)")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.income)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach([7, 30, 90], id: \.self) { days in
                    let due = ledger.dueWithin(days: days, today: today)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Next \(days) days").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        Text(Money.format(due.confirmedSen + due.estimatedSen))
                            .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                        if due.estimatedSen > 0 {
                            Text("\(Money.format(due.estimatedSen)) est.").font(Theme.font(.caption2)).foregroundStyle(Theme.apricot)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
            if let bill = ledger.nextBill() {
                let status = bill.status(today: today)
                Button { sheet = .payment(accountID: bill.accountID, amountSen: bill.remainingSen) } label: {
                    HStack(spacing: 10) {
                        IconBadge(symbol: "calendar", highlighted: status == .overdue || status == .dueToday)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Next bill · \(snapshot.name(bill.accountID))")
                                .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                            Text("\(status.title) · due \(PayLaterFormat.day(bill.dueDate))")
                                .font(Theme.font(.caption)).foregroundStyle(PayLaterFormat.color(status))
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Money.format(bill.remainingSen)).font(Theme.font(.subheadline, weight: .semibold))
                            Text("Pay").font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press)
            }
            Text("From amounts you entered in Trekk. Shopee and TikTok balances do not update here automatically.")
                .font(Theme.font(.caption2)).foregroundStyle(Theme.muted)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
    }

    private func possibleFeesCard(_ possible: [(bill: PayLaterBill, sen: Int)], snapshot: PayLaterSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Possible late charges").font(Theme.font(.headline, weight: .semibold))
                Spacer()
                AmountKindTag(kind: .possible)
            }
            ForEach(possible, id: \.bill.id) { item in
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(snapshot.name(item.bill.accountID)) · \(PayLaterFormat.month(item.bill.month)) bill")
                            .font(Theme.font(.subheadline, weight: .semibold))
                        Text("Up to \(Money.format(item.sen)) if the provider charges it. Not added to your debt.")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 4)
                    Button("Charged") {
                        do { try repository.confirmLateCharge(accountID: item.bill.accountID, billDueDate: item.bill.dueDate, amountSen: item.sen) }
                        catch { errorMessage = userMessage(for: error) }
                    }
                    .font(Theme.font(.caption, weight: .semibold))
                    .buttonStyle(.bordered)
                    .accessibilityHint("Adds the late charge to this bill")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
    }

    private func commitmentsCard(_ snapshot: PayLaterSnapshot, today: Date) -> some View {
        let months = snapshot.ledger.monthlyCommitments(from: today, months: 6)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Monthly commitments").font(Theme.font(.headline, weight: .semibold))
            ForEach(months, id: \.month) { month in
                HStack {
                    Text(PayLaterFormat.month(month.month)).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                    Spacer()
                    if month.estimatedSen > 0 {
                        Text("+\(Money.format(month.estimatedSen)) est.").font(Theme.font(.caption)).foregroundStyle(Theme.apricot)
                    }
                    Text(Money.format(month.confirmedSen)).font(Theme.font(.subheadline, weight: .semibold))
                }
                .accessibilityElement(children: .combine)
            }
            Text("Instalments due each month, before payments. Each instalment counts as spending when you pay it.")
                .font(Theme.font(.caption2)).foregroundStyle(Theme.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
    }

    private func forecastCard(_ forecast: CashForecast) -> some View {
        Button { sheet = .cashSettings } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Cash forecast · 90 days").font(Theme.font(.headline, weight: .semibold))
                    Spacer()
                    Image(systemName: "slider.horizontal.3").foregroundStyle(Theme.apricot).accessibilityHidden(true)
                }
                if let lowest = forecast.lowest {
                    HStack {
                        Text("Lowest balance").foregroundStyle(Theme.muted)
                        Spacer()
                        Text("\(Money.format(lowest.balanceSen)) on \(PayLaterFormat.day(lowest.date))")
                            .foregroundStyle(lowest.balanceSen < forecast.bufferSen ? Theme.warning : Theme.text)
                    }
                    .font(Theme.font(.subheadline, weight: .semibold))
                }
                if let shortfall = forecast.shortfalls.first {
                    Text("Shortfall from \(PayLaterFormat.day(shortfall)), even if the month ends positive.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.warning)
                } else if let breach = forecast.bufferBreaches.first {
                    Text("Below your \(Money.format(forecast.bufferSen)) buffer from \(PayLaterFormat.day(breach)).")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.warning)
                } else {
                    Text("Stays above your \(Money.format(forecast.bufferSen)) buffer.")
                        .font(Theme.font(.caption)).foregroundStyle(Theme.income)
                }
                Text(forecast.assumesIncome ? "Uses current balances, recurring income and expenses, subscriptions, essential spending and unpaid instalments."
                     : "No expected income is set up in More → Recurring, so none is assumed.")
                    .font(Theme.font(.caption2)).foregroundStyle(Theme.muted)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityHint("Opens cash buffer and essential spending settings")
    }

    @ViewBuilder private func billsSection(_ snapshot: PayLaterSnapshot, today: Date) -> some View {
        let thisMonth = Ledger.startOfMonth(containing: today)
        let bills = snapshot.ledger.bills.filter { $0.remainingSen > 0 || $0.month >= thisMonth }.prefix(12)
        if !bills.isEmpty {
            Section {
                VStack(spacing: 0) {
                    ForEach(Array(bills)) { bill in
                        if bill.id != bills.first?.id { Divider().padding(.leading, 52) }
                        // Buttons, not NavigationLinks: several links in one List row can push the wrong screen.
                        Button { route = .bill(bill.id) } label: { billRow(bill, snapshot: snapshot, today: today) }
                            .buttonStyle(.press)
                            .accessibilityIdentifier("paylater-bill")
                    }
                }
                .padding(.horizontal, 14)
                .card(radius: 20)
                .cardListRow()
            } header: {
                Text("PayLater bills").font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).textCase(nil).cardAlignedHeader()
            }
        }
    }

    private func billRow(_ bill: PayLaterBill, snapshot: PayLaterSnapshot, today: Date) -> some View {
        let status = bill.status(today: today)
        return HStack(spacing: 10) {
            IconBadge(symbol: status == .paid || status == .paidLate ? "checkmark.circle" : "calendar",
                      highlighted: status == .overdue)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(snapshot.name(bill.accountID)) · \(PayLaterFormat.month(bill.month))")
                    .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                Text("\(status.title) · due \(PayLaterFormat.day(bill.dueDate))")
                    .font(Theme.font(.caption)).foregroundStyle(PayLaterFormat.color(status))
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(Money.format(status == .paid || status == .paidLate ? bill.totalSen : bill.remainingSen))
                    .font(Theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(status == .paid || status == .paidLate ? Theme.muted : Theme.text)
                if bill.hasEstimate { AmountKindTag(kind: .estimate) }
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func accountRow(_ account: Account, snapshot: PayLaterSnapshot) -> some View {
        let profile = snapshot.profile(account.id)
        var details: [String] = []
        if let profile {
            details.append(profile.provider.title)
            if let limit = profile.creditLimitSen { details.append("Limit \(Money.format(limit))") }
            if let available = profile.availableLimitSen { details.append("Available \(Money.format(available))") }
        }
        let updated = profile?.limitsUpdatedAt.map { "Limits entered by you, updated \(PayLaterFormat.stamp($0))" }
        return VStack(alignment: .leading, spacing: 4) {
            CardRow(symbol: "calendar.badge.clock", title: account.name,
                    subtitle: profile == nil ? "Tap to finish setup" : details.joined(separator: " · "),
                    amount: Money.format(snapshot.ledger.outstandingSen(for: account.id)), caption: "owed",
                    drawsCard: false, compact: true)
            if let updated {
                Text(updated).font(Theme.font(.caption2)).foregroundStyle(Theme.muted).padding(.leading, 52)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .card(radius: 18)
    }

    private func purchaseRow(_ purchase: PayLaterPurchase, snapshot: PayLaterSnapshot) -> some View {
        let remaining = snapshot.ledger.remainingSen(for: purchase.id)
        let next = snapshot.ledger.nextLine(for: purchase.id)
        let subtitle = next.map { "Next \(Money.format($0.remainingSen)) on \(PayLaterFormat.day($0.dueDate))" }
            ?? (purchase.totalRepaymentSen == 0 ? "Cancelled or refunded" : "Fully paid")
        return CardRow(symbol: "bag", title: purchase.item,
                       subtitle: "\(snapshot.name(purchase.accountID)) · \(subtitle)",
                       amount: Money.format(remaining), caption: purchase.method.isEstimate ? "left · est." : "left")
    }
}

// MARK: - Bill detail

struct PayLaterBillDetailView: View {
    let repository: Repository
    let billID: PayLaterBill.ID

    @Query private var accountModels: [AccountModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @Query private var purchaseModels: [PayLaterPurchaseModel]
    @Query private var transactionModels: [TransactionModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var paying = false
    @State private var editingPayment: Transaction?
    @State private var errorMessage: String?

    var body: some View {
        let snapshot = PayLaterSnapshot(accounts: accountModels, profiles: profileModels, purchases: purchaseModels,
                                        transactions: transactionModels)
        let bill = snapshot.ledger.bills.first { $0.id == billID }
        let today = Date.now
        List {
            if let bill {
                let status = bill.status(today: today)
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(status.title) · due \(PayLaterFormat.dayYear(bill.dueDate))")
                        .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(PayLaterFormat.color(status))
                    Text(Money.format(bill.remainingSen)).font(Theme.font(.largeTitle, weight: .bold))
                    Text("left of \(Money.format(bill.totalSen)) · \(Money.format(bill.paidSen)) paid")
                        .font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                    if bill.remainingSen > 0 {
                        Button { paying = true } label: {
                            Text("Record payment").font(Theme.font(.headline, weight: .semibold)).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.controlAccent)
                        .padding(.top, 6)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 22)
                .cardListRow()

                Section {
                    VStack(spacing: 0) {
                        ForEach(bill.lines) { line in
                            if line.id != bill.lines.first?.id { Divider() }
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(line.item).font(Theme.font(.subheadline, weight: .semibold))
                                    Text(line.isCharge ? "Confirmed late charge" : "Instalment \(line.number) of \(line.count) · due \(PayLaterFormat.day(line.dueDate))")
                                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                                }
                                Spacer(minLength: 4)
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(Money.format(line.amountSen)).font(Theme.font(.subheadline, weight: .semibold))
                                    if line.paidSen > 0 {
                                        Text(line.remainingSen == 0 ? "Paid" : "\(Money.format(line.paidSen)) paid")
                                            .font(Theme.font(.caption)).foregroundStyle(Theme.income)
                                    }
                                    if line.isEstimate { AmountKindTag(kind: .estimate) }
                                }
                            }
                            .padding(.vertical, 10)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 14)
                    .card(radius: 20)
                    .cardListRow()
                } header: {
                    Text("In this bill").font(Theme.font(.headline, weight: .semibold)).textCase(nil).cardAlignedHeader()
                }
                if let possible = snapshot.ledger.possibleLateCharges(accounts: snapshot.profiles, purchases: snapshot.purchases, today: today)
                    .first(where: { $0.bill.id == billID }) {
                    HStack(spacing: 10) {
                        AmountKindTag(kind: .possible)
                        Text("A late charge of up to \(Money.format(possible.sen)) may apply. It isn't added until you confirm it was charged.")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                    .padding(14)
                    .card(radius: 16)
                    .cardListRow()
                }
            } else {
                ContentUnavailableView("Bill not found", systemImage: "calendar")
                    .cardListRow()
            }

            paymentHistory(snapshot)
        }
        .listStyle(.plain)
        .themedScroll()
        .navigationTitle(bill.map { "\(snapshot.name($0.accountID)) · \(PayLaterFormat.month($0.month))" } ?? "Bill")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $paying) {
            PayLaterPaymentForm(repository: repository, snapshot: snapshot, accountID: billID.accountID, suggestedSen: bill?.remainingSen)
        }
        .sheet(item: $editingPayment) { payment in
            TransactionFormView(repository: repository, accounts: snapshot.accounts,
                                categories: categoryModels.map(\.value), editing: payment)
        }
        .alert("Couldn't update", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    @ViewBuilder private func paymentHistory(_ snapshot: PayLaterSnapshot) -> some View {
        let payments = snapshot.payments(for: billID.accountID)
        Section {
            if payments.isEmpty {
                Text("No payments recorded for this account.")
                    .font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).cardListRow()
            } else {
                VStack(spacing: 0) {
                    ForEach(payments) { payment in
                        if payment.id != payments.first?.id { Divider() }
                        Button { editingPayment = payment } label: {
                            TransactionRow(transaction: payment, accounts: snapshot.accounts, categories: [],
                                           showDate: true, grouped: true, compact: true, smallText: true)
                        }
                        .buttonStyle(.press)
                        .contextMenu {
                            Button("Reverse payment", systemImage: "arrow.uturn.backward", role: .destructive) {
                                do { try repository.reversePayLaterPayment(id: payment.id) }
                                catch { errorMessage = userMessage(for: error) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .card(radius: 20)
                .cardListRow()
            }
        } header: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Payment history").font(Theme.font(.headline, weight: .semibold))
                Text("Payments clear the oldest unpaid instalment first. Tap to edit, hold to reverse.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            .textCase(nil)
            .cardAlignedHeader()
        }
    }
}

// MARK: - Purchase detail

struct PayLaterPurchaseDetailView: View {
    let repository: Repository
    let purchaseID: UUID

    @Environment(\.dismiss) private var dismiss
    @Query private var accountModels: [AccountModel]
    @Query private var profileModels: [PayLaterAccountModel]
    @Query private var purchaseModels: [PayLaterPurchaseModel]
    @Query private var transactionModels: [TransactionModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var editing = false
    @State private var adjusting: PayLaterAdjustmentKind?
    @State private var confirmingDelete = false
    @State private var errorMessage: String?

    var body: some View {
        let snapshot = PayLaterSnapshot(accounts: accountModels, profiles: profileModels, purchases: purchaseModels,
                                        transactions: transactionModels)
        let today = Date.now
        List {
            if let purchase = snapshot.purchases.first(where: { $0.id == purchaseID }) {
                let ledger = snapshot.ledger
                let next = ledger.nextLine(for: purchase.id)
                let lines = ledger.lines(for: purchase.id)
                let paidCount = ledger.paidCount(for: purchase.id)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Outstanding").font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(.white.opacity(0.56))
                        Spacer()
                        if purchase.method.isEstimate { AmountKindTag(kind: .estimate) }
                    }
                    Text(Money.format(ledger.remainingSen(for: purchase.id))).font(Theme.font(.largeTitle, weight: .bold))
                        .foregroundStyle(.white)
                    ProgressView(value: Double(paidCount), total: Double(max(lines.count, 1)))
                        .tint(.white)
                        .background(Capsule().fill(.white.opacity(0.16)))
                    Text("\(paidCount) of \(lines.count) instalments paid").font(Theme.font(.subheadline)).foregroundStyle(.white.opacity(0.62))
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 24, account: true)
                .cardListRow()

                let effective = purchase.effectiveInstalments
                let monthly = effective.dropFirst().first?.amountSen ?? effective.first?.amountSen ?? 0
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 14) {
                    GridRow {
                        gridCell("Monthly", Money.format(monthly),
                                 note: effective.last.map { $0.amountSen != monthly && effective.count > 1 ? "Last one \(Money.format($0.amountSen))" : nil } ?? nil)
                        gridCell("Total payable", Money.format(purchase.totalRepaymentSen))
                    }
                    Divider().gridCellColumns(2)
                    GridRow {
                        gridCell("Amount financed", Money.format(purchase.financedSen))
                        gridCell("Next due", next.map { PayLaterFormat.dayYear($0.dueDate) } ?? "Paid off")
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 20)
                .cardListRow()

                if !purchase.isCharge && ledger.remainingSen(for: purchase.id) > 0 {
                    Button { settling = true } label: {
                        CardRow(symbol: "checkmark.seal", title: "Settle in full",
                                subtitle: "Paying it off early? Record the quote.")
                    }
                    .buttonStyle(.press)
                    .cardListRow()
                }

                planPaymentHistory(purchase, snapshot: snapshot)
                providerNotes(purchase, snapshot: snapshot)

                Section {
                    VStack(spacing: 0) {
                        figure("Original price", purchase.originalPriceSen)
                        if purchase.discountSen > 0 { figure("Discount", -purchase.discountSen) }
                        if purchase.downPaymentSen > 0 {
                            figure("Down payment" + (purchase.downPaymentAccountID.map { " · \(snapshot.name($0))" } ?? ""), -purchase.downPaymentSen)
                        }
                        figure("Financed", purchase.financedSen)
                        if purchase.feesSen > 0 || purchase.taxSen > 0 {
                            figure(purchase.method.isEstimate ? "Estimated fees" : "Fees entered", purchase.feesSen)
                            figure(purchase.method.isEstimate ? "Estimated tax" : "Tax entered", purchase.taxSen)
                        }
                        figure("Total fees (extra cost)", purchase.extraCostSen, strong: true)
                        figure("Total repayment", purchase.totalRepaymentSen, strong: true)
                        figure("Amount paid", ledger.paidSen(for: purchase.id))
                        figure("Remaining debt", ledger.remainingSen(for: purchase.id), strong: true)
                    }
                    .padding(.horizontal, 14)
                    .card(radius: 20)
                    .cardListRow()
                    Text(methodNote(purchase))
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        .cardListRow()
                } header: { sectionHeader("Figures") }

                Section {
                    let lines = ledger.lines.filter { $0.purchaseID == purchase.id }
                    let effective = purchase.effectiveInstalments
                    VStack(spacing: 0) {
                        ForEach(effective) { instalment in
                            if instalment.number != effective.first?.number { Divider() }
                            let line = lines.first { $0.number == instalment.number }
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Instalment \(instalment.number)").font(Theme.font(.subheadline, weight: .semibold))
                                    Text("Due \(PayLaterFormat.dayYear(instalment.dueDate))").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(Money.format(instalment.amountSen)).font(Theme.font(.subheadline, weight: .semibold))
                                    Text(lineStatus(line, amount: instalment.amountSen, today: today))
                                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                                }
                            }
                            .padding(.vertical, 10)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 14)
                    .card(radius: 20)
                    .cardListRow()
                } header: { sectionHeader("Schedule") }

                Section {
                    if purchase.adjustments.isEmpty {
                        Text("No refunds, cancellations or fee corrections.")
                            .font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).cardListRow()
                    }
                    ForEach(purchase.adjustments.sorted { $0.date > $1.date }) { adjustment in
                        CardRow(symbol: adjustment.totalDeltaSen < 0 ? "arrow.uturn.backward" : "plus.circle",
                                title: adjustment.kind.title,
                                subtitle: [PayLaterFormat.dayYear(adjustment.date), adjustment.note].compactMap { $0 }.joined(separator: " · "),
                                amount: (adjustment.totalDeltaSen > 0 ? "+" : "") + Money.format(adjustment.totalDeltaSen))
                            .cardListRow()
                            .contextMenu {
                                Button("Undo adjustment", systemImage: "trash", role: .destructive) {
                                    do { try repository.deletePayLaterAdjustment(purchaseID: purchase.id, adjustmentID: adjustment.id) }
                                    catch { errorMessage = userMessage(for: error) }
                                }
                            }
                    }
                } header: { sectionHeader("Adjustments") }

                if !purchase.isCharge {
                    Section {
                        VStack(spacing: 10) {
                            HStack(spacing: 10) {
                                actionButton("Refund", "arrow.uturn.backward") { adjusting = .refund }
                                actionButton("Fee correction", "plusminus") { adjusting = .feeCorrection }
                            }
                            HStack(spacing: 10) {
                                actionButton("Cancel", "xmark.circle") { adjusting = .cancellation }
                                actionButton("Pay early", "bolt") { payingEarly = true }
                            }
                        }
                        .cardListRow()
                    }
                }

                Color.clear.frame(height: 1)
                    .cardListRow()
                    .confirmationDialog("Delete \(purchase.item)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        do { try repository.deletePayLaterPurchase(id: purchase.id); dismiss() }
                        catch { errorMessage = userMessage(for: error) }
                    }
                } message: {
                    Text("The plan and its schedule are removed. Payments and any down payment stay in Transactions, because that money really left your account.")
                }
            } else {
                ContentUnavailableView("Purchase not found", systemImage: "bag").cardListRow()
            }
        }
        .listStyle(.plain)
        .themedScroll()
        .safeAreaInset(edge: .bottom) {
            if snapshot.purchases.contains(where: { $0.id == purchaseID }) {
                HStack(spacing: 12) {
                    Button(role: .destructive) { confirmingDelete = true } label: {
                        Image(systemName: "trash")
                            .font(Theme.font(.title3, weight: .semibold))
                            .foregroundStyle(Theme.error)
                            .frame(width: 56, height: 56)
                            .card(radius: 16)
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel("Delete plan")
                    Button { showingBills = true } label: {
                        Text("Open Bills checklist")
                            .font(Theme.font(.headline, weight: .semibold))
                            .foregroundStyle(Theme.onAction)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(Theme.actionFill, in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.press)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .background {
                    Theme.canvas.ignoresSafeArea()
                        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
                }
            }
        }
        .sheet(isPresented: $showingBills) { BillsView(repository: repository) }
        .sheet(isPresented: $settling) {
            if let purchase = snapshot.purchases.first(where: { $0.id == purchaseID }) {
                PayLaterSettleForm(repository: repository, snapshot: snapshot, purchase: purchase)
            }
        }
        .sheet(isPresented: $editing) {
            if let purchase = snapshot.purchases.first(where: { $0.id == purchaseID }) {
                if snapshot.profile(purchase.accountID)?.isRunningBalance == true {
                    PayLaterStatementForm(repository: repository, accountID: purchase.accountID, previous: nil,
                                          cashAccounts: snapshot.cashAccounts, editing: purchase)
                } else { PayLaterPurchaseForm(repository: repository, snapshot: snapshot, categories: categoryModels.map(\.value), editing: purchase) }
            }
        }
        .sheet(item: $adjusting) { kind in
            if let purchase = snapshot.purchases.first(where: { $0.id == purchaseID }) {
                PayLaterAdjustmentForm(repository: repository, purchase: purchase, kind: kind,
                                       provider: snapshot.profile(purchase.accountID)?.provider ?? .custom,
                                       remainingSen: snapshot.ledger.remainingSen(for: purchase.id))
            }
        }
        .sheet(isPresented: $payingEarly) {
            if let purchase = snapshot.purchases.first(where: { $0.id == purchaseID }) {
                PayLaterPaymentForm(repository: repository, snapshot: snapshot, accountID: purchase.accountID,
                                    suggestedSen: snapshot.ledger.remainingSen(for: purchase.id))
            }
        }
        .navigationTitle(snapshot.purchases.first { $0.id == purchaseID }?.item ?? "Purchase")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let purchase = snapshot.purchases.first(where: { $0.id == purchaseID }) {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 10) {
                        let profile = snapshot.profile(purchase.accountID)
                        ProviderBadge(provider: profile?.provider ?? .custom, logo: purchase.logo ?? profile?.logo, size: 34)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(purchase.item).font(Theme.font(.headline, weight: .semibold)).lineLimit(1)
                            Text(snapshot.name(purchase.accountID)).font(Theme.font(.caption)).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                let running = snapshot.profile(purchase.accountID)?.isRunningBalance == true
                if !purchase.isCharge && (!running || purchase.schedule.count == 1) {
                    ToolbarItem(placement: .primaryAction) {
                        Button { editing = true } label: { Image(systemName: "square.and.pencil") }
                            .accessibilityLabel(running ? "Edit bill" : "Edit plan")
                    }
                }
            }
        }
        .alert("Couldn't update", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    @State private var payingEarly = false
    @State private var settling = false
    @State private var showingBills = false
    @State private var editingPayment: Transaction?

    private func gridCell(_ title: String, _ value: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            Text(value).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
            if let note { Text(note).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func planPaymentHistory(_ purchase: PayLaterPurchase, snapshot: PayLaterSnapshot) -> some View {
        let payments = snapshot.transactions.filter {
            $0.status == .confirmed && $0.payLaterPurchaseID == purchase.id
        }.sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) }
        let outside = snapshot.ledger.lines(for: purchase.id).filter(\.paidOutside).count
        Section {
            VStack(spacing: 0) {
                if payments.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "doc.text").font(Theme.font(.title3)).foregroundStyle(Theme.muted)
                        Text("No payments recorded for this plan yet.").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                }
                ForEach(payments) { payment in
                    if payment.id != payments.first?.id { Divider() }
                    Button { editingPayment = payment } label: {
                        TransactionRow(transaction: payment, accounts: snapshot.accounts, categories: [],
                                       showDate: true, grouped: true, compact: true, smallText: true)
                    }
                    .buttonStyle(.press)
                    .contextMenu {
                        Button("Reverse payment", systemImage: "arrow.uturn.backward", role: .destructive) {
                            do { try repository.reversePayLaterPayment(id: payment.id) }
                            catch { errorMessage = userMessage(for: error) }
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .card(radius: 20)
            .cardListRow()
            .sheet(item: $editingPayment) { payment in
                TransactionFormView(repository: repository, accounts: snapshot.accounts,
                                    categories: categoryModels.map(\.value), editing: payment)
            }
        } header: {
            HStack {
                Text("Payment history").font(Theme.font(.headline, weight: .semibold))
                Spacer()
                Text("\(payments.count) record\(payments.count == 1 ? "" : "s")").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            .textCase(nil)
            .cardAlignedHeader()
        }
        Text((outside > 0 ? "\(outside) instalment\(outside == 1 ? " was" : "s were") paid outside Trekk. " : "")
             + "General payments to \(snapshot.name(purchase.accountID)) clear its oldest instalment first.")
            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            .cardListRow()
    }

    @ViewBuilder private func providerNotes(_ purchase: PayLaterPurchase, snapshot: PayLaterSnapshot) -> some View {
        let provider = snapshot.profile(purchase.accountID)?.provider ?? .custom
        let rule = PayLaterRule.latest(for: provider)
        if let warning = lateChargeWarning(provider) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.amber)
                Text(warning).font(Theme.font(.subheadline)).foregroundStyle(Theme.text)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.amberWash, in: .rect(cornerRadius: 16))
            .cardListRow()
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("HOW IT WORKS").font(Theme.font(.caption, weight: .semibold)).tracking(0.8).foregroundStyle(Theme.muted)
            Text(provider.summary).font(Theme.font(.subheadline))
            if let rule {
                Text("CHARGES").font(Theme.font(.caption, weight: .semibold)).tracking(0.8).foregroundStyle(Theme.muted).padding(.top, 4)
                ForEach(rule.notes, id: \.self) { Text($0).font(Theme.font(.subheadline)) }
                Text("Source: \(rule.sourceDate). Your checkout or statement always takes priority.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
        .cardListRow()
    }

    private func lateChargeWarning(_ provider: PayLaterProvider) -> String? {
        switch provider {
        case .spaylater: "Miss a payment and SPayLater charges RM10, or the bill principal if that's lower. The account is frozen until it's paid."
        case .tiktok: "Miss a payment and TikTok PayLater charges RM10 for each missed bill or instalment."
        case .atome, .grab, .lazada, .boost, .custom: nil
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).textCase(nil).cardAlignedHeader()
    }

    private func figure(_ title: String, _ sen: Int, strong: Bool = false) -> some View {
        HStack {
            Text(title).foregroundStyle(strong ? Theme.text : Theme.muted)
            Spacer()
            Text(Money.format(sen)).foregroundStyle(Theme.text)
        }
        .font(Theme.font(.subheadline, weight: strong ? .semibold : .regular))
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private func actionButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(Theme.font(.subheadline, weight: .semibold))
                .foregroundStyle(Theme.apricot)
                .frame(maxWidth: .infinity, minHeight: 44)
                .card(radius: 14)
        }
        .buttonStyle(.press)
    }

    private func lineStatus(_ line: PayLaterLine?, amount: Int, today: Date) -> String {
        guard amount > 0 else { return "Nothing due" }
        guard let line else { return "" }
        if line.remainingSen == 0 {
            if let paidOn = line.paidOn, Ledger.calendar.startOfDay(for: paidOn) > line.dueDate { return "Paid late" }
            if let paidOn = line.paidOn, Ledger.calendar.startOfDay(for: paidOn) < line.dueDate { return "Paid early" }
            return "Paid"
        }
        if line.paidSen > 0 { return "\(Money.format(line.paidSen)) paid" }
        let day = Ledger.calendar.startOfDay(for: today)
        return line.dueDate < day ? "Overdue" : line.dueDate == day ? "Due today" : "Upcoming"
    }

    private func methodNote(_ purchase: PayLaterPurchase) -> String {
        switch purchase.method {
        case .exactSchedule:
            return "Confirmed: instalments and due dates entered from checkout or a statement."
        case .confirmedTotal:
            return "Confirmed: total repayment from the provider, split by Trekk into equal instalments (the last one carries any leftover sen)."
        case .estimate:
            let rule = PayLaterRule.all.first { $0.id == purchase.ruleID }
            let rate = purchase.monthlyRateBasisPoints.map { "\(Money.plain($0))% a month" } ?? "custom rate"
            let source = rule.map { " Rule \($0.id), \($0.sourceDate)." } ?? ""
            return "Estimate by Trekk at \(rate)\(purchase.taxBasisPoints.map { $0 > 0 ? " plus \(Money.plain($0))% tax on the fee" : "" } ?? "").\(source) Replace it with your checkout or statement amounts when you have them."
        }
    }
}

extension PayLaterAdjustmentKind: Identifiable {
    var id: String { rawValue }
}
