import SwiftData
import SwiftUI

/// Everything the PayLater screens derive from the store, rebuilt on every change so figures stay current.
struct PayLaterSnapshot: Equatable {
    let accounts: [Account]
    let profiles: [PayLaterAccount]
    let purchases: [PayLaterPurchase]
    let transactions: [Transaction]
    let ledger: PayLaterLedger

    init(accounts: [AccountModel], profiles: [PayLaterAccountModel], purchases: [PayLaterPurchaseModel],
         transactions: [Transaction]) {
        self.accounts = accounts.map(\.value).inOrder
        self.profiles = profiles.map(\.value)
        self.purchases = purchases.map(\.value)
        self.transactions = transactions
        ledger = PayLaterLedger(purchases: self.purchases, payments: PayLaterLedger.payments(
            from: self.transactions, purchases: self.purchases,
            accountIDs: Set(self.purchases.map(\.accountID) + self.profiles.map(\.id))))
    }

    /// The ledger follows from the rest.
    static func == (a: Self, b: Self) -> Bool {
        a.transactions == b.transactions && a.accounts == b.accounts && a.profiles == b.profiles && a.purchases == b.purchases
    }

    var payLaterAccounts: [Account] { accounts.filter { $0.provider == .paylater } }
    var cashAccounts: [Account] { accounts.filter { $0.provider != .paylater } }
    var hasCashAccount: Bool { accounts.contains { $0.provider != .paylater && $0.provider != .creditCard } }

    /// Where payments for this plan, or for this provider's next bill, come from.
    func payer(for accountID: UUID, plan: UUID? = nil) -> UUID? {
        let next = plan ?? ledger.lines.first { $0.accountID == accountID && $0.remainingSen > 0 }?.purchaseID
        return purchases.first { $0.id == next }?.paidFromAccountID
            ?? cashAccounts.first { $0.provider != .creditCard }?.id ?? cashAccounts.first?.id
    }

    func name(_ accountID: UUID?) -> String {
        accounts.first { $0.id == accountID }?.name ?? "Unknown account"
    }

    func profile(_ accountID: UUID) -> PayLaterAccount? { profiles.first { $0.id == accountID } }

    /// Payments for this account's plans (and transfers into it from builds before 65), newest first.
    func payments(for accountID: UUID) -> [Transaction] {
        let plans = Set(purchases.filter { $0.accountID == accountID }.map(\.id))
        return transactions.filter {
            $0.status == .confirmed && ($0.payLaterPurchaseID.map(plans.contains) == true || $0.planParts.contains { plans.contains($0.purchaseID) }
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

/// Accounts, plans and payments as the page may show them now. Held together until a saved payment can be seen, like `Payments`.
@MainActor @propertyWrapper struct Debts: @MainActor DynamicProperty {
    @Query private var accounts: [AccountModel]
    @Query private var profiles: [PayLaterAccountModel]
    @Query private var purchases: [PayLaterPurchaseModel]
    @Payments private var payments
    @Environment(\.tabRest) private var rest
    @State private var resting = Resting<PayLaterSnapshot>()

    init() {}

    /// Worked out anew each time: read it once per `body`.
    var wrappedValue: PayLaterSnapshot {
        resting.value(rest) { PayLaterSnapshot(accounts: accounts, profiles: profiles, purchases: purchases, transactions: payments) }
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
    /// How far away a due date is: near ones in days, others by their date.
    static func due(_ date: Date, today: Date = .now) -> String {
        let days = Ledger.calendar.dateComponents([.day], from: Ledger.calendar.startOfDay(for: today), to: Ledger.calendar.startOfDay(for: date)).day ?? 0
        return switch days {
        case ..<0: "\(-days) day\(days == -1 ? "" : "s") overdue"
        case 0: "Due today"
        case 1: "Due tomorrow"
        case 2...7: "Due in \(days) days"
        case 8...300: "Due \(day(date))"
        default: "Due \(dayYear(date))"
        }
    }
    static func stamp(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone).locale(locale))
    }

}

/// Small label that keeps confirmed, estimated and possible amounts visibly apart.
struct AmountKindTag: View {
    enum Kind { case estimate, possible, confirmed }
    let kind: Kind

    var body: some View {
        Text(kind == .estimate ? "Estimate" : kind == .possible ? "Possible fee" : "Confirmed")
            .font(Theme.font(.caption2, weight: .semibold))
            .foregroundStyle(kind == .possible ? Theme.warning : kind == .estimate ? Theme.financialHighlight : Theme.income)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .overlay {
                Capsule().strokeBorder(kind == .possible ? Theme.warning : kind == .estimate ? Theme.financialHighlight : Theme.income,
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
    case schedule
    case repayments
    case month(Date)
    /// All of Debt, from a page that shows a part of it.
    case debt
}

extension View {
    /// The pages behind Bills & Debt. One destination for all: several NavigationLinks in one row push the wrong page.
    func debtPages(_ route: Binding<PayLaterRoute?>, repository: Repository) -> some View {
        navigationDestination(item: route) { route in
            switch route {
            case .bill(let id): PayLaterBillDetailView(repository: repository, billID: id)
            case .purchase(let id): PayLaterPurchaseDetailView(repository: repository, purchaseID: id)
            case .provider(let id): PayLaterProviderView(repository: repository, accountID: id)
            case .schedule: RepaymentScheduleView(repository: repository)
            case .repayments: RepaymentsView(repository: repository)
            case .month(let month): BillsMonthView(month: month)
            case .debt: BillsAndDebtView(repository: repository, showsDebt: true)
            }
        }
    }
}

/// The sheets of the Debt half. `BillsAndDebtView` presents them.
enum DebtSheet: Identifiable {
    case addPlan
    case addPostpaid
    case addAccount
    case editAccount(Account)
    case payment(accountID: UUID, amountSen: Int?)

    var id: String {
        switch self {
        case .addPlan: "add-plan"
        case .addPostpaid: "add-postpaid"
        case .addAccount: "add-account"
        case .editAccount(let account): "account-\(account.id)"
        case .payment(let id, _): "payment-\(id)"
        }
    }
}

struct DebtSheetForm: View {
    let repository: Repository
    let sheet: DebtSheet
    @Debts private var debts
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]

    var body: some View {
        let snapshot = debts
        switch sheet {
        case .addPlan:
            PayLaterPurchaseForm(repository: repository, snapshot: snapshot, categories: categoryModels.map(\.value), editing: nil)
        case .addPostpaid:
            PayLaterPurchaseForm(repository: repository, snapshot: snapshot, categories: categoryModels.map(\.value),
                                 editing: nil, kind: .runningBalance)
        case .addAccount:
            PayLaterAccountForm(repository: repository, account: nil, profile: nil)
        case .editAccount(let account):
            PayLaterAccountForm(repository: repository, account: account, profile: snapshot.profile(account.id))
        case .payment(let accountID, let amount):
            PayLaterPaymentForm(repository: repository, snapshot: snapshot, accountID: accountID, suggestedSen: amount)
        }
    }
}

/// The Debt half of Bills & Debt: what is owed, what to pay next, then each debt. Everything else is one tap away.
struct PayLaterView: View {
    let repository: Repository
    @Binding var sheet: DebtSheet?

    @Debts private var debts
    @Query private var recurringModels: [RecurringTransactionModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @AppStorage(LoanSettings.repaymentBudgetKey) private var budgetSen = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var route: PayLaterRoute?
    @State private var showsAll = false
    @State private var showsManual = false
    @State private var errorMessage: String?

    /// More are behind Show all.
    private static let visibleDebts = 5

    var body: some View {
        let snapshot = debts
        let today = Date.now
        let upcoming = snapshot.ledger.upcoming(today: today)
        let active = DebtCard.all(in: snapshot)
        let isEmpty = snapshot.payLaterAccounts.isEmpty && snapshot.purchases.isEmpty
        CardStack {
            if isEmpty { ContentUnavailableView("No debts", glyph: "creditcard").belowCards() } else {
                overviewCard(snapshot, today: today).cardListRow()
                ForEach(snapshot.ledger.possibleLateCharges(accounts: snapshot.profiles, purchases: snapshot.purchases, today: today), id: \.bill.id) {
                    lateChargeCard($0.bill, sen: $0.sen, snapshot).cardListRow().transition(.opacity)
                }
                if !upcoming.isEmpty {
                    header("Upcoming") { MoreLink("Full schedule") { route = .schedule } }
                    VStack(spacing: 0) {
                        ForEach(upcoming) { bill in
                            VStack(spacing: 0) {
                                if bill.id != upcoming.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 52) }
                                upcomingRow(bill, snapshot)
                            }
                            .transition(.opacity)
                        }
                    }
                    .padding(.horizontal, 14)
                    .card(radius: 22)
                    .cardListRow()
                }
                if !active.isEmpty {
                    header("Active debts") {
                        if active.count > Self.visibleDebts {
                            Button(showsAll ? "Show less" : "Show all \(active.count)") { withAnimation(reduceMotion ? nil : .snappy) { showsAll.toggle() } }
                                .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.apricot)
                                .buttonStyle(.press)
                        }
                    }
                    ForEach(showsAll ? active : Array(active.prefix(Self.visibleDebts))) { debt in
                        Button { open(debt) } label: { debt }.buttonStyle(.press).cardListRow().transition(.opacity)
                    }
                }
                if snapshot.ledger.outstandingSen > 0 {
                    header("Monthly repayments") {}
                    Button { route = .repayments } label: { repaymentsCard(snapshot, today: today) }.buttonStyle(.press).cardListRow()
                }
                completed(snapshot).padding(.top, 16)
            }
        }
        // A payment outside Trekk changes only the plan, so nothing else would move it.
        .animation(reduceMotion ? nil : .snappy, value: upcoming.map(\.id))
        .debtPages($route, repository: repository)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Loan or instalment (BNPL)", glyph: "bag") { sheet = .addPlan }
                    Button("Postpaid plan (Grab PayLater, etc.)", glyph: "calendar.badge.plus") { sheet = .addPostpaid }
                    Button("PayLater account", glyph: "creditcard") { sheet = .addAccount }
                } label: { Label("Add loan or PayLater plan", glyph: "plus") }
            }
        }
        .alert("Tracked manually", isPresented: $showsManual) {
            Button("OK", role: .cancel) {}
        } message: { Text("These are the amounts you entered. Trekk doesn't read balances from your providers, and recording a payment here doesn't move any money.") }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func header<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing()
        }
        .cardAlignedHeader()
    }

    private func open(_ debt: DebtCard) {
        if case .unfinished(let account) = debt.kind { sheet = .editAccount(account) } else { route = debt.route }
    }

    // MARK: Cards

    private func overviewCard(_ snapshot: PayLaterSnapshot, today: Date) -> some View {
        let ledger = snapshot.ledger
        let credit = ledger.creditSen.values.reduce(0, +)
        let soon = ledger.dueWithin(days: 30, today: today)
        let late = ledger.bills.filter { $0.status(today: today) == .overdue }.reduce(0) { $0 + $1.remainingSen }
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Total owed").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                    Spacer(minLength: 8)
                    Button { showsManual = true } label: {
                        Label("Tracked manually", glyph: "info.circle").labelStyle(TrailingIcon())
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                            .padding(.vertical, 8).contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                    .padding(.vertical, -8)
                }
                RollingText(Money.format(ledger.outstandingSen), font: Theme.font(.largeTitle, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
                if credit > 0 { Text("\(Money.format(credit)) in credit").font(Theme.font(.caption)).foregroundStyle(Theme.income) }
            }
            if ledger.outstandingSen > 0 {
                let figures = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                figures {
                    figure("Next 30 days", Money.format(soon.confirmedSen + soon.estimatedSen))
                    if late > 0 { figure("Overdue", Money.format(late), color: Theme.warning) }
                    else if let next = ledger.nextBill() { figure("Next payment", PayLaterFormat.day(next.dueDate)) }
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
    }

    private func figure(_ title: String, _ value: String, color: Color = Theme.text) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            RollingText(value, font: Theme.font(.headline, weight: .semibold), color: color).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func lateChargeCard(_ bill: PayLaterBill, sen: Int, _ snapshot: PayLaterSnapshot) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Possible late charge").font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                Text("\(snapshot.name(bill.accountID)) · up to \(Money.format(sen)), not added").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Pill("Charged") {
                do { try repository.confirmLateCharge(accountID: bill.accountID, billDueDate: bill.dueDate, amountSen: sen) }
                catch { errorMessage = userMessage(for: error) }
            }
            .accessibilityHint("Adds the late charge to this bill")
        }
        .padding(14)
        .card(radius: 18)
    }

    private func upcomingRow(_ bill: PayLaterBill, _ snapshot: PayLaterSnapshot) -> some View {
        let profile = snapshot.profile(bill.accountID)
        let lines = bill.lines.filter { $0.remainingSen > 0 }
        let single = lines.count == 1 && profile?.isRunningBalance != true ? lines.first : nil
        let title = single?.item ?? snapshot.name(bill.accountID)
        let logo = single.flatMap { line in snapshot.purchases.first { $0.id == line.purchaseID }?.logo } ?? profile?.logo
        // On a line of its own, or it runs into the amount.
        let detail = [lines.count > 1 ? "\(lines.count)\u{00A0}instalments" : nil,
                      bill.paidSen > 0 && lines.count == 1 ? "\(Money.format(bill.paidSen)) paid" : nil, bill.hasEstimate ? "Estimate" : nil]
            .compactMap { $0 }.joined(separator: " · ")
        let large = textSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
        let amount = Money.format(bill.remainingSen)
        let open = { route = single.flatMap { bill.lines.count == 1 && !$0.isCharge ? .purchase($0.purchaseID) : nil } ?? .bill(bill.id) }
        return layout {
            Button(action: open) {
                DebtRow(provider: profile?.provider ?? .custom, logo: logo, title: title, status: PayLaterFormat.due(bill.dueDate),
                        warns: bill.status(today: .now) == .overdue, amount: nil, detail: detail.isEmpty ? nil : detail)
                    // A line each, or the rows grow with what is owed.
                    .lineLimit(large ? nil : 1).minimumScaleFactor(0.75)
            }
            .buttonStyle(.press)
            .accessibilityValue(amount)
            .accessibilityIdentifier("paylater-bill")
            // Over the button, not beside it: a large amount then takes no more of the name's room than it is long.
            VStack(alignment: large ? .leading : .trailing, spacing: 0) {
                Button(action: open) {
                    RollingText(amount, font: Theme.font(.subheadline, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .buttonStyle(.press)
                .accessibilityHidden(true)  // the row says it
                Pill("Record") { sheet = .payment(accountID: bill.accountID, amountSen: bill.remainingSen) }
                    .accessibilityLabel("Record payment for \(title)")
            }
            .layoutPriority(1)
        }
    }

    private func repaymentsCard(_ snapshot: PayLaterSnapshot, today: Date) -> some View {
        let months = snapshot.ledger.monthlyCommitments(from: today, months: 12).map { $0.confirmedSen + $0.estimatedSen }
        let load = RepaymentLoad(ledger: snapshot.ledger, recurring: recurringModels.map(\.value), transactions: snapshot.transactions,
                                 budgetSen: budgetSen, today: today)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                figure("This month", Money.format(load.dueSen))
                if let last = snapshot.ledger.lastDue() { figure("Debt-free by", PayLaterFormat.month(last)) }
                TrekkGlyph("chevron.right", size: 14).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            MonthBars(sen: months).frame(height: 44).accessibilityHidden(true)
            if load.budgetSen > 0 { BudgetLine(load: load) }
        }
        .padding(18)
        .card(radius: 22)
        .contentShape(Rectangle())
    }

    /// Plans with nothing left, and providers without a plan, which would otherwise be out of reach.
    @ViewBuilder private func completed(_ snapshot: PayLaterSnapshot) -> some View {
        let ledger = snapshot.ledger
        let plans = snapshot.purchases.filter { !$0.isCharge && ledger.remainingSen(for: $0.id) == 0 && snapshot.profile($0.accountID)?.isRunningBalance != true }
            .sorted { $0.purchaseDate > $1.purchaseDate }
        let idle = snapshot.payLaterAccounts.filter { account in
            guard let profile = snapshot.profile(account.id), ledger.outstandingSen(for: account.id) <= 0 else { return false }
            return profile.isRunningBalance || !plans.contains { $0.accountID == account.id }
        }
        if !plans.isEmpty || !idle.isEmpty {
            FoldCard(title: plans.isEmpty ? "Nothing owed" : "Completed", note: "\(plans.count + idle.count)") {
                VStack(spacing: 0) {
                    ForEach(plans) { plan in
                        let profile = snapshot.profile(plan.accountID)
                        Button { route = .purchase(plan.id) } label: {
                            DebtRow(provider: profile?.provider ?? .custom, logo: plan.logo ?? profile?.logo, title: plan.title,
                                    status: "\(plan.endTitle) · \(snapshot.name(plan.accountID))", warns: false, amount: Money.format(plan.totalRepaymentSen), quiet: true)
                        }
                        .buttonStyle(.press)
                    }
                    ForEach(idle) { account in
                        let profile = snapshot.profile(account.id)
                        Button { route = .provider(account.id) } label: {
                            DebtRow(provider: profile?.provider ?? .custom, logo: profile?.logo, title: account.name,
                                    status: "Nothing owed", warns: false, amount: nil, quiet: true)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
            .cardListRow()
        }
    }
}

/// The word first, then its icon.
private struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon }
    }
}

/// A small button beside a row.
struct Pill: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background(Theme.raised, in: .capsule)
                .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.press)
    }
}

/// A provider's logo, a name, one line about it and an amount.
struct DebtRow: View {
    /// Nil where the page or the card already says whose it is.
    let provider: PayLaterProvider?
    var logo: Data?
    let title: String
    let status: String
    let warns: Bool
    var paid: String?
    let amount: String?
    var quiet = false
    /// A third line, under the status.
    var detail: String?
    /// The name stays on one line, with as many of its words as fit, so that rows are equally high.
    var oneLine = false
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let texts = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 12) {
            if let provider { ProviderBadge(provider: provider, logo: logo, size: 46) }
            texts {
                VStack(alignment: .leading, spacing: 3) {
                    Group {
                        // At very large text one line would hold a single word.
                        if oneLine && !textSize.isAccessibilitySize { WholeWords(text: title) } else { Text(title).lineLimit(2) }
                    }
                    .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(quiet ? Theme.muted : Theme.text)
                    DueText(status, warns: warns, paid: paid)
                    if let detail { RollingText(detail, font: Theme.font(.caption), color: Theme.muted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let amount {
                    RollingText(amount, font: Theme.font(.subheadline, weight: .semibold), color: quiet ? Theme.muted : Theme.text)
                        .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(minHeight: 40)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A plan's name in the bar: one line with its lender, or the whole name on two lines without.
struct PlanHeading: View {
    let title: String
    let lender: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Theme.font(.headline, weight: .semibold)).lineLimit(1)
                if lender != title { Text(lender).font(Theme.font(.caption)).foregroundStyle(Theme.muted).lineLimit(1) }
            }
            Text(title).font(Theme.font(.subheadline, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A name on one line with the words that fit, and no "…". The plan's page has the whole name.
private struct WholeWords: View {
    let text: String

    var body: some View {
        let words = text.split(separator: " ")
        ViewThatFits(in: .horizontal) {
            ForEach(Array((1...max(words.count, 1)).reversed()), id: \.self) { count in
                // A first word too long by itself wraps.
                Text(words.prefix(count).joined(separator: " ")).lineLimit(count == 1 ? 2 : 1)
            }
        }
        .accessibilityLabel(text)
    }
}

/// One debt on the Debt page: what is left, what it costs a month and how far it is.
struct DebtCard: View, Identifiable {
    enum Kind {
        case plan(UUID)
        case charge(PayLaterBill.ID)
        /// All bills of a postpaid line.
        case running(UUID)
        /// An account without its PayLater settings.
        case unfinished(Account)
    }

    let id: UUID
    let kind: Kind
    let provider: PayLaterProvider
    let logo: Data?
    let title: String
    let lender: String?
    let remainingSen: Int
    var next: PayLaterLine?
    var paid: (count: Int, of: Int)?
    @Environment(\.dynamicTypeSize) private var textSize

    /// Its page. An account without its settings has none.
    var route: PayLaterRoute? {
        switch kind {
        case .plan(let id): .purchase(id)
        case .charge(let bill): .bill(bill)
        case .running(let id): .provider(id)
        case .unfinished: nil
        }
    }

    /// Every debt, the nearest payment first. Together they are the total owed.
    static func all(in snapshot: PayLaterSnapshot) -> [DebtCard] {
        let ledger = snapshot.ledger
        let plans = snapshot.purchases.filter { snapshot.profile($0.accountID)?.isRunningBalance != true && ledger.remainingSen(for: $0.id) > 0 }.map { plan in
            let profile = snapshot.profile(plan.accountID), lines = ledger.lines(for: plan.id), next = ledger.nextLine(for: plan.id)
            return DebtCard(id: plan.id, kind: plan.isCharge ? .charge(PayLaterBill.ID(accountID: plan.accountID, month: Ledger.startOfMonth(containing: next?.dueDate ?? plan.purchaseDate))) : .plan(plan.id),
                            provider: profile?.provider ?? .custom, logo: plan.logo ?? profile?.logo, title: plan.title, lender: snapshot.name(plan.accountID),
                            remainingSen: ledger.remainingSen(for: plan.id), next: next, paid: lines.count > 1 ? (ledger.paidCount(for: plan.id), lines.count) : nil)
        }
        let accounts = snapshot.payLaterAccounts.compactMap { account -> DebtCard? in
            guard let profile = snapshot.profile(account.id) else {
                return DebtCard(id: account.id, kind: .unfinished(account), provider: .custom, logo: nil, title: account.name, lender: "Finish setup", remainingSen: 0)
            }
            let owed = ledger.outstandingSen(for: account.id)
            guard profile.isRunningBalance, owed > 0 else { return nil }
            return DebtCard(id: account.id, kind: .running(account.id), provider: profile.provider, logo: profile.logo, title: account.name, lender: "Running balance",
                            remainingSen: owed, next: ledger.lines.first { $0.accountID == account.id && $0.remainingSen > 0 })
        }
        return (plans + accounts).sorted { ($0.next?.dueDate ?? .distantFuture, $0.title) < ($1.next?.dueDate ?? .distantFuture, $1.title) }
    }

    var body: some View {
        let overdue = next.map { $0.status(today: .now) == .overdue } ?? false
        let texts = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ProviderBadge(provider: provider, logo: logo, size: 44)
                texts {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(2)
                        if let lender, lender != title { Text(lender).font(Theme.font(.caption)).foregroundStyle(Theme.muted).lineLimit(1) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if remainingSen > 0 {
                        VStack(alignment: textSize.isAccessibilitySize ? .leading : .trailing, spacing: 3) {
                            RollingText(Money.format(remainingSen), font: Theme.font(.headline, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                            Text("remaining").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                        }
                        .layoutPriority(1)
                    }
                }
            }
            if let paid {
                ProgressView(value: Double(paid.count), total: Double(max(paid.of, 1))).tint(Theme.controlAccent).accessibilityHidden(true)
            }
            if let next {
                texts {
                    // With one payment left there is nothing monthly about it.
                    DueText(overdue ? PayLaterFormat.due(next.dueDate) : paid == nil ? PayLaterFormat.due(next.dueDate) : "\(Money.format(next.amountSen))/month", warns: overdue)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let paid { RollingText("\(paid.count) of \(paid.of) paid", font: Theme.font(.caption), color: Theme.muted) }
                }
            }
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .card(radius: 20)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Bill detail

struct PayLaterBillDetailView: View {
    let repository: Repository
    let billID: PayLaterBill.ID

    @Debts private var debts
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var paying = false
    @State private var editing: Transaction?
    @State private var route: PayLaterRoute?

    var body: some View {
        let snapshot = debts
        let bill = snapshot.ledger.bills.first { $0.id == billID }
        CardPage {
            if let bill {
                let overdue = bill.status(today: .now) == .overdue
                VStack(alignment: .leading, spacing: 6) {
                    if bill.remainingSen > 0 { DueText(PayLaterFormat.due(bill.dueDate), warns: overdue) }
                    RollingText(bill.remainingSen > 0 ? Money.format(bill.remainingSen) : "Paid", font: Theme.font(.largeTitle, weight: .bold))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    RollingText("\(Money.format(bill.paidSen)) paid of \(Money.format(bill.totalSen))", font: Theme.font(.subheadline), color: Theme.muted)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(radius: 22)
                .cardListRow()

                Text("In this bill").foregroundStyle(Theme.text).cardAlignedHeader().accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(bill.lines) { line in
                        if line.id != bill.lines.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5) }
                        let purchase = snapshot.purchases.first { $0.id == line.purchaseID }
                        let profile = snapshot.profile(line.accountID)
                        Button { route = .purchase(line.purchaseID) } label: {
                            ScheduleRow(provider: profile?.provider ?? .custom, logo: purchase?.logo ?? profile?.logo, title: line.item, line: line)
                        }
                        .buttonStyle(.press)
                    }
                }
                .padding(.horizontal, 14)
                .card(radius: 20)
                .cardListRow()

                PaymentsCard(repository: repository, title: "Payments to \(snapshot.name(billID.accountID))",
                             payments: snapshot.payments(for: billID.accountID), accounts: snapshot.accounts) { editing = $0 }
                    .cardListRow().padding(.top, 16)
            }
        }
        .themedScroll()
        .emptyPage(bill == nil, "Bill not found", glyph: "calendar")
        .debtPages($route, repository: repository)
        .navigationTitle(bill.map { "\(snapshot.name($0.accountID)) · \(PayLaterFormat.month($0.month))" } ?? "Bill")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { if let bill, bill.remainingSen > 0 { BottomButton("Record payment") { paying = true } } }
        .sheet(isPresented: $paying) {
            PayLaterPaymentForm(repository: repository, snapshot: snapshot, accountID: billID.accountID, suggestedSen: bill?.remainingSen)
        }
        .sheet(item: $editing) { TransactionFormView(repository: repository, accounts: snapshot.accounts, categories: categoryModels.map(\.value), editing: $0) }
    }
}

/// Recorded payments: tap one to edit it, swipe or hold it to take it back.
struct PaymentsCard: View {
    let repository: Repository
    let title: String
    let payments: [Transaction]
    let accounts: [Account]
    /// On a plan's page: a payment for several plans shows its part, and only that is taken back.
    var plan: UUID? = nil
    /// The page shows the form, so that it keeps what is typed while another app is in front.
    let edit: (Transaction) -> Void
    @State private var errorMessage: String?

    var body: some View {
        FoldCard(title: title, note: "\(payments.count)") {
            VStack(spacing: 0) {
                if payments.isEmpty {
                    Text("No payments recorded").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                }
                ForEach(payments) { payment in
                    VStack(spacing: 0) {
                        if payment.id != payments.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5) }
                        HoldRow { edit(payment) } label: {
                            TransactionRow(transaction: shown(payment), accounts: accounts, categories: [],
                                           showDate: true, grouped: true, compact: true, smallText: true)
                        } menu: { Button("Reverse payment", glyph: "arrow.uturn.backward", role: .destructive) { reverse(payment) } }
                        .swipeToDelete("Reverse", symbol: "arrow.uturn.backward", inCard: true) { reverse(payment) }
                    }
                    .transition(.opacity)
                }
            }
        }
        .alert("Couldn't update", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func shown(_ payment: Transaction) -> Transaction {
        guard let plan, !payment.planParts.isEmpty else { return payment }
        var part = payment
        part.amountSen = payment.sen(for: plan)
        return part
    }

    private func reverse(_ payment: Transaction) {
        do { try repository.reversePayLaterPayment(id: payment.id, plan: plan) } catch { errorMessage = userMessage(for: error) }
    }
}

/// One instalment in a schedule or a bill: what it is, when it is due and how it stands.
struct ScheduleRow: View {
    var provider: PayLaterProvider?
    var logo: Data?
    let title: String
    let line: PayLaterLine

    var body: some View {
        let status = line.status(today: .now)
        let number = line.count > 1 && !title.hasPrefix("Instalment") ? "\(line.number) of \(line.count)" : nil
        let state: String? = switch status {
        case .paid, .paidEarly, .paidLate: nil
        case .overdue: "Overdue"
        case .dueToday: "Due today"
        case .upcoming: nil
        }
        let words = [number, PayLaterFormat.dayYear(line.dueDate), state,
                     line.remainingSen > 0 && line.paidSen > 0 ? "\(Money.format(line.paidSen)) paid" : nil,
                     line.isEstimate && line.remainingSen > 0 ? "Estimate" : nil]
        DebtRow(provider: provider, logo: logo, title: title, status: words.compactMap { $0 }.joined(separator: " · "), warns: status == .overdue,
                paid: line.remainingSen == 0 ? status.title : nil, amount: Money.format(line.remainingSen > 0 ? line.remainingSen : line.amountSen), quiet: line.remainingSen == 0)
    }
}

// MARK: - Plan

/// One debt: what is left and what comes next. Its schedule, payments and figures unfold.
struct PayLaterPurchaseDetailView: View {
    let repository: Repository
    let purchaseID: UUID

    @Environment(\.dismiss) private var dismiss
    @Debts private var debts
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var today = Date.now
    @State private var factsWidth: CGFloat = 353
    @State private var sheet: PlanSheet?
    @State private var route: PayLaterRoute?
    @State private var confirmingDelete = false
    @State private var errorMessage: String?

    private enum PlanSheet: Identifiable {
        case pay, settle, edit, provider
        case adjust(PayLaterAdjustmentKind)
        case payment(Transaction)

        var id: String {
            switch self {
            case .pay: "pay"
            case .settle: "settle"
            case .edit: "edit"
            case .provider: "provider"
            case .adjust(let kind): kind.rawValue
            case .payment(let payment): "payment-\(payment.id)"
            }
        }
    }

    var body: some View {
        let snapshot = debts
        let plan = snapshot.purchases.first { $0.id == purchaseID }
        let profile = plan.flatMap { snapshot.profile($0.accountID) }
        let running = profile?.isRunningBalance == true
        let left = snapshot.ledger.remainingSen(for: purchaseID)
        CardPage {
            if let plan {
                let lines = snapshot.ledger.lines(for: plan.id)
                hero(plan, left: left, lines: lines, paid: snapshot.ledger.paidCount(for: plan.id)).cardListRow()
                facts(plan, lines: lines, snapshot).cardListRow()
                VStack(spacing: 10) {
                    if lines.count > 1 || plan.effectiveInstalments.count > 1 {
                        FoldCard(title: "Schedule", note: "\(plan.effectiveInstalments.count)") { schedule(plan, lines: lines) }
                    }
                    PaymentsCard(repository: repository, title: "Payments", payments: snapshot.transactions.filter {
                        $0.status == .confirmed && $0.pays(plan.id)
                    }.sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) }, accounts: snapshot.accounts, plan: plan.id) { sheet = .payment($0) }
                    if !plan.adjustments.isEmpty { FoldCard(title: "Changes", note: "\(plan.adjustments.count)") { adjustments(plan) } }
                }
                .cardListRow()
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                today = .now
                let nextDay = Ledger.calendar.date(byAdding: .day, value: 1, to: Ledger.calendar.startOfDay(for: today)) ?? today.addingTimeInterval(86400)
                try? await Task.sleep(for: .seconds(max(1, nextDay.timeIntervalSinceNow)))
            }
        }
        .themedScroll()
        .emptyPage(plan == nil, "Plan not found", glyph: "bag")
        .safeAreaInset(edge: .bottom) { if plan != nil, left > 0 { BottomButton("Record payment") { sheet = .pay } } }
        .debtPages($route, repository: repository)
        .alert("Delete \(plan?.title ?? "plan")?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                do { try repository.deletePayLaterPurchase(id: purchaseID); dismiss() } catch { errorMessage = userMessage(for: error) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Its payments stay in Transactions.") }
        .sheet(item: $sheet) { sheet in if let plan { form(sheet, plan: plan, snapshot: snapshot) } }
        .navigationTitle(plan?.title ?? "Plan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let plan {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 10) {
                        ProviderBadge(provider: profile?.provider ?? .custom, logo: plan.logo ?? profile?.logo, size: 34)
                        PlanHeading(title: plan.title, lender: snapshot.name(plan.accountID))
                    }
                    // The bar's buttons stand beside this. Without a width of its own a long name runs under them.
                    .frame(width: 240)
                    .accessibilityElement(children: .combine)
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        if !plan.isCharge {
                            if !running || plan.schedule.count == 1 { Button(running ? "Edit bill" : "Edit plan", glyph: "square.and.pencil") { sheet = .edit } }
                            if left > 0 {
                                Button("Settle in full", glyph: "checkmark.seal") { sheet = .settle }
                                Button("Cancel plan", glyph: "xmark.circle") { sheet = .adjust(.cancellation) }
                            }
                            Button("Refund", glyph: "arrow.uturn.backward") { sheet = .adjust(.refund) }
                            Button("Fee correction", glyph: "plusminus") { sheet = .adjust(.feeCorrection) }
                        }
                        Section {
                            Button("All plans with \(snapshot.name(plan.accountID))", glyph: "list.bullet") { route = .provider(plan.accountID) }
                            if profile != nil { Button("Provider settings", glyph: "slider.horizontal.3") { sheet = .provider } }
                        }
                        Button("Delete plan", glyph: "trash", role: .destructive) { confirmingDelete = true }
                    } label: { Label("Manage plan", glyph: "ellipsis") }
                }
            }
        }
        .alert("Couldn't update", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    @ViewBuilder private func form(_ sheet: PlanSheet, plan: PayLaterPurchase, snapshot: PayLaterSnapshot) -> some View {
        switch sheet {
        case .pay:
            PayLaterPaymentForm(repository: repository, snapshot: snapshot, accountID: plan.accountID,
                                suggestedSen: snapshot.ledger.nextLine(for: plan.id)?.remainingSen, plan: plan)
        case .settle:
            PayLaterSettleForm(repository: repository, snapshot: snapshot, purchase: plan)
        case .edit:
            if snapshot.profile(plan.accountID)?.isRunningBalance == true {
                PayLaterStatementForm(repository: repository, accountID: plan.accountID, previous: nil, cashAccounts: snapshot.cashAccounts, editing: plan)
            } else { PayLaterPurchaseForm(repository: repository, snapshot: snapshot, categories: categoryModels.map(\.value), editing: plan) }
        case .provider:
            if let account = snapshot.accounts.first(where: { $0.id == plan.accountID }) {
                PayLaterAccountForm(repository: repository, account: account, profile: snapshot.profile(account.id))
            }
        case .adjust(let kind):
            PayLaterAdjustmentForm(repository: repository, purchase: plan, kind: kind, provider: snapshot.profile(plan.accountID)?.provider ?? .custom,
                                   remainingSen: snapshot.ledger.remainingSen(for: plan.id))
        case .payment(let payment):
            TransactionFormView(repository: repository, accounts: snapshot.accounts, categories: categoryModels.map(\.value), editing: payment)
        }
    }

    // MARK: Cards

    private func hero(_ plan: PayLaterPurchase, left: Int, lines: [PayLaterLine], paid: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Remaining").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                Spacer()
                if plan.isEstimate && left > 0 { AmountKindTag(kind: .estimate) }
            }
            RollingText(left > 0 ? Money.format(left) : plan.endTitle, font: Theme.font(.largeTitle, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            if lines.count > 1 {
                ProgressView(value: Double(paid), total: Double(lines.count)).tint(Theme.controlAccent).accessibilityHidden(true)
                RollingText("\(paid) of \(lines.count) paid", font: Theme.font(.subheadline), color: Theme.muted)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 22)
    }

    /// Only what applies to this plan.
    private func facts(_ plan: PayLaterPurchase, lines: [PayLaterLine], _ snapshot: PayLaterSnapshot) -> some View {
        let next = snapshot.ledger.nextLine(for: plan.id)
        let payer = plan.paidFromAccountID.flatMap { id in snapshot.accounts.first { $0.id == id } }
        let last = lines.count > 1 ? snapshot.ledger.lastDue(for: plan.id) : nil
        let stacked = textSize.isAccessibilitySize || factsWidth < 300
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return VStack(alignment: .leading, spacing: 14) {
            if let next {
                let late = next.status(today: today) == .overdue
                let days = Ledger.calendar.dateComponents([.day], from: Ledger.calendar.startOfDay(for: today), to: Ledger.calendar.startOfDay(for: next.dueDate)).day ?? 0
                layout {
                    factValue("Next payment", Money.format(next.remainingSen), primary: true,
                              detail: next.count > 1 ? "Instalment \(next.number) of \(next.count)" : nil)
                    factValue("Due date", PayLaterFormat.dayYear(next.dueDate), primary: true,
                              detail: days > 7 ? "Upcoming" : PayLaterFormat.due(next.dueDate, today: today),
                              detailColor: late ? Theme.warning : Theme.muted)
                }
            } else {
                Text(snapshot.ledger.remainingSen(for: plan.id) > 0 ? "No upcoming payment" : plan.endTitle)
                    .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            Rectangle().fill(Theme.divider).frame(height: 0.5)
            layout {
                factValue("Paid so far", Money.format(snapshot.ledger.paidSen(for: plan.id)))
                factValue("Total repayment", Money.format(plan.totalRepaymentSen))
            }
            let lastLayout = last == nil ? AnyLayout(VStackLayout(alignment: .leading)) : layout
            lastLayout {
                if let last { factValue("Final unpaid", PayLaterFormat.month(last)) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Paid from").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    HStack(spacing: 8) {
                        if let payer { AccountLogo(style: payer.style, ink: Theme.text, size: 24) }
                        Text(payer?.name ?? (plan.paidFromAccountID == nil ? "None" : "Unknown account"))
                            .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { factsWidth = $0 }
        .card(radius: 20)
    }

    private func factValue(_ title: String, _ value: String, primary: Bool = false, detail: String? = nil, detailColor: Color = Theme.muted) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            Text(value).font(Theme.font(primary ? .headline : .subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            if let detail { Text(detail).font(Theme.font(.caption)).foregroundStyle(detailColor).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func schedule(_ plan: PayLaterPurchase, lines: [PayLaterLine]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(plan.effectiveInstalments) { instalment in
                if instalment.number != plan.effectiveInstalments.first?.number { Rectangle().fill(Theme.divider).frame(height: 0.5) }
                if let line = lines.first(where: { $0.number == instalment.number }), instalment.amountSen > 0 {
                    ScheduleRow(title: "Instalment \(instalment.number)", line: line)
                } else {
                    DebtRow(provider: nil, title: "Instalment \(instalment.number)", status: "\(PayLaterFormat.dayYear(instalment.dueDate)) · \(plan.emptyInstalmentTitle)",
                            warns: false, amount: nil, quiet: true)
                }
            }
        }
    }

    private func adjustments(_ plan: PayLaterPurchase) -> some View {
        VStack(spacing: 0) {
            ForEach(plan.adjustments.sorted { $0.date > $1.date }) { adjustment in
                DebtRow(provider: nil, title: adjustment.kind.title,
                        status: [PayLaterFormat.dayYear(adjustment.date), adjustment.note].compactMap { $0 }.joined(separator: " · "), warns: false,
                        amount: (adjustment.totalDeltaSen > 0 ? "+" : "") + Money.format(adjustment.totalDeltaSen))
                    .swipeToDelete("Undo", symbol: "arrow.uturn.backward", inCard: true) {
                        do { try repository.deletePayLaterAdjustment(purchaseID: plan.id, adjustmentID: adjustment.id) }
                        catch { errorMessage = userMessage(for: error) }
                    }
            }
        }
    }

}

/// Where the total comes from, so an estimate is never taken for the lender's figure.
func payLaterMethodNote(_ plan: PayLaterPurchase) -> String {
    switch plan.method {
    case .exactSchedule: return "Instalments you entered"
    case .confirmedTotal: return "Total you entered, split equally"
    case .estimate:
        if plan.chargeMode == .none { return "No charges" }
        let rate = plan.monthlyRateBasisPoints.map { "\(Money.plain($0))% a \(plan.chargeMode == .perMonth ? "month" : "year")" } ?? "your own rate"
        return "Estimate at \(rate)\(plan.taxBasisPoints.map { $0 > 0 ? " plus \(Money.plain($0))% tax on the fee" : "" } ?? "")"
    }
}

extension PayLaterAdjustmentKind: Identifiable {
    var id: String { rawValue }
}
