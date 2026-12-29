import SwiftData
import SwiftUI

/// Everything owed on one page: what to pay this month, and the debt behind it.
struct BillsAndDebtView: View {
    let repository: Repository

    @State var showsDebt = false
    /// Kept here, so a look at Debt doesn't lose the chosen month.
    @State private var month = Ledger.startOfMonth(containing: .now)
    @State private var bill: SubscriptionForm.Presentation?
    @State private var debt: DebtSheet?

    var body: some View {
        ScrollView {
            VStack(spacing: 5) {
                // It scrolls with the page, so that nothing slides under it.
                SegmentedSelector("Show", selection: $showsDebt, options: [false, true], onPage: true) { $0 ? "Debt" : "Bills" }.padding(.horizontal, 20)
                ZStack(alignment: .top) {  // not a Group, which would give each half a bar of its own
                    if showsDebt { PayLaterView(repository: repository, sheet: $debt).transition(.swap) } else { BillsView(repository: repository, month: $month, form: $bill).transition(.swap) }
                }
            }
            .padding(.top, 5)
        }
        .solidTop()
        .themedScroll()
        // Here and not in a half: under the switch, iOS builds a form anew when Trekk comes back, and what was typed is gone.
        .sheet(item: $bill) { BillForm(repository: repository, presentation: $0) }
        .sheet(item: $debt) { DebtSheetForm(repository: repository, sheet: $0) }
        .navigationTitle("Bills & Debt")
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

private struct BillForm: View {
    let repository: Repository
    let presentation: SubscriptionForm.Presentation
    @Query(sort: \AccountModel.name) private var accounts: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categories: [CategoryModel]

    var body: some View {
        SubscriptionForm(repository: repository, accounts: accounts.map(\.value), categories: categories.map(\.value), presentation: presentation)
    }
}

/// Which way the months go: 1 to a later one, -1 to an earlier one.
@MainActor private final class MonthWay { var sign = 1.0 }

/// `side` 0 is in its place, 1 where a month comes from, -1 where it goes to. A leaving view keeps the transition it came
/// with, so the way is read when it starts to move.
private struct MonthTurn: ViewModifier {
    let way: MonthWay
    let side: Double

    func body(content: Content) -> some View { content.modifier(Shift(part: side * way.sign)) }

    /// As one picture, by its own width.
    private struct Shift: GeometryEffect {
        var part: Double
        var animatableData: Double { get { part } set { part = newValue } }
        func effectValue(size: CGSize) -> ProjectionTransform { ProjectionTransform(CGAffineTransform(translationX: part * size.width, y: 0)) }
    }
}

/// The Bills half: what is left to pay in a month, then what was paid.
struct BillsView: View {
    let repository: Repository
    @Binding var month: Date
    @Binding var form: SubscriptionForm.Presentation?

    @Query private var subscriptionModels: [SubscriptionModel]
    @Debts private var debts
    @Query(sort: \CategoryModel.name) private var categories: [CategoryModel]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var route: PayLaterRoute?
    /// A bill whose amount changes, waiting for what was paid.
    @State private var paying: BillOccurrence?
    @State private var paidText = ""
    @State private var errorMessage: String?
    @State private var paidCount = 0
    @State private var question: LoggedPaymentQuestion?
    /// A bill and its payment are two records: the page waits for both, or the bill is gone for a moment.
    @State private var resting = Resting<BillsOverview>()
    @State private var way = MonthWay()
    @State private var showsPaid: Bool?

    private var isCurrent: Bool { month == Ledger.startOfMonth(containing: .now) }

    var body: some View {
        let debts = debts
        let overview = resting.value(nil) {
            BillsOverview(month: month, today: .now, subscriptions: subscriptionModels.map(\.value), transactions: debts.transactions,
                          purchases: debts.purchases, ledger: debts.ledger)
        }
        let isEmpty = overview.toPay.isEmpty && overview.paid.isEmpty
        VStack(spacing: 20) {
            overviewCard(overview, isEmpty: isEmpty).padding(.horizontal, 20)
            ZStack(alignment: .top) { monthPart(overview, debts, isEmpty: isEmpty).id(month).transition(turn) }
        }
        .fixedSize(horizontal: false, vertical: true)  // or very large text is cut to one line
        .padding(.top, 5)  // where Debt's first card stands
        .padding(.bottom, 12)
        .debtPages($route, repository: repository)
        .sensoryFeedback(.success, trigger: paidCount)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Add", glyph: "plus", action: addBill) }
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

    /// The months lie side by side: a later one comes in from the right and pushes the old one out to the left.
    private var turn: AnyTransition {
        reduceMotion ? .opacity : .asymmetric(insertion: .modifier(active: MonthTurn(way: way, side: 1), identity: MonthTurn(way: way, side: 0)),
                                              removal: .modifier(active: MonthTurn(way: way, side: -1), identity: MonthTurn(way: way, side: 0)))
    }

    private func monthPart(_ overview: BillsOverview, _ debts: PayLaterSnapshot, isEmpty: Bool) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            if isEmpty { ContentUnavailableView("No bills this month", glyph: "calendar.badge.checkmark").belowCards() }
            if !overview.toPay.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("To pay").font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                        .accessibilityAddTraits(.isHeader)
                    rows(overview.toPay, debts).padding(.horizontal, 12).card(radius: 22)
                }
                .transition(.swap)
            }
            if !overview.paid.isEmpty {
                FoldCard(title: "Paid", note: "\(overview.paid.count)", opensByItself: overview.toPay.isEmpty, kept: $showsPaid) { rows(overview.paid, debts) }
                    .transition(.swap)
            }
        }
        .padding(.horizontal, 20)
        // A bill that is only ticked saves no payment, so nothing else would move it.
        .animation(reduceMotion ? nil : .snappy, value: overview.toPay.map(\.id))
    }

    // MARK: Overview

    private func overviewCard(_ overview: BillsOverview, isEmpty: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 0) {
                monthButton(-1, label: "Previous month", icon: "chevron.left")
                Text(month.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).month(.wide).year())).contentTransition(.identity)
                    .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                monthButton(1, label: "Next month", icon: "chevron.right")
            }
            .padding(.horizontal, -12)
            VStack(alignment: .leading, spacing: 4) {
                Text("Left to pay").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                RollingText(!isEmpty && overview.leftSen == 0 ? "All paid" : Money.format(overview.leftSen), font: Theme.font(.largeTitle, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .combine)
            if !isEmpty {
                ProgressView(value: overview.totalSen > 0 ? min(max(Double(overview.paidSen) / Double(overview.totalSen), 0), 1) : 1)
                    .tint(Theme.controlAccent)
                    .accessibilityHidden(true)  // the line below says it
                HStack(alignment: .firstTextBaseline) {
                    RollingText("\(Money.format(overview.paidSen)) paid of \(Money.format(overview.totalSen))", font: Theme.font(.subheadline), color: Theme.muted)
                    Spacer(minLength: 8)
                    MoreLink("Details") { route = .month(month) }
                }
            }
        }
        .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(.rect(cornerRadius: 22))  // what a month without bills doesn't have fades inside the shrinking card
        .card(radius: 22)
    }

    private func monthButton(_ offset: Int, label: String, icon: String) -> some View {
        Button {
            guard let date = Ledger.calendar.date(byAdding: .month, value: offset, to: month) else { return }
            way.sign = Double(offset)
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { month = date }
        } label: {
            TrekkGlyph(icon)
                .font(Theme.font(.subheadline, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel(label)
    }

    // MARK: Rows

    private func rows(_ items: [BillItem], _ debts: PayLaterSnapshot) -> some View {
        VStack(spacing: 0) {
            ForEach(items) { item in
                VStack(spacing: 0) {
                    if item.id != items.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 98) }
                    switch item {
                    case .bill(let bill): billRow(bill)
                    case .instalment(let purchase, let line): instalmentRow(purchase, line, debts)
                    }
                }
                .transition(.swap)
            }
        }
    }

    private func billRow(_ bill: BillOccurrence) -> some View {
        let subscription = bill.subscription
        let paid = bill.isPaid
        let missing = !paid && subscription.payment != .reminder && bill.accountID == nil
        let automatic = subscription.payment == .automatic && !subscription.asksAmount && !missing
        let status = paid ? "Paid"
            : [PayLaterFormat.due(bill.date), missing ? "Choose account" : nil].compactMap { $0 }.joined(separator: " · ")
        return BillRow(name: subscription.name, status: status, amount: paid && bill.transaction != nil ? Money.format(bill.amountSen) : subscription.amountText,
                       isPaid: paid, warns: !paid && (missing || isOverdue(bill.date)), canTick: paid || missing || !automatic || !isAhead(bill.date),
                       tick: { toggle(bill) }, open: { form = .edit(subscription) }) {
            SubscriptionLogo(data: subscription.logo, empty: categories.map(\.value).first { $0.id == subscription.categoryID }?.symbol(of: subscription.extra) ?? "arrow.triangle.2.circlepath").frame(width: 42, height: 42).clipShape(.rect(cornerRadius: 10))
        }
    }

    private func instalmentRow(_ purchase: PayLaterPurchase, _ line: PayLaterLine, _ debts: PayLaterSnapshot) -> some View {
        let profile = debts.profile(purchase.accountID)
        let running = profile?.isRunningBalance == true
        let paid = line.remainingSen == 0
        let missing = !paid && purchase.paymentMode != .reminder && purchase.paidFromAccountID == nil
        // A running balance's bill is shown under its line's name.
        let title = running ? debts.name(purchase.accountID) : purchase.item
        let status = [running ? purchase.item : line.count > 1 ? "\(line.number) of \(line.count)" : nil,
                      !paid && line.paidSen > 0 ? "\(Money.format(line.paidSen)) paid" : nil,
                      paid ? "Paid" : PayLaterFormat.due(line.dueDate),
                      missing ? "Choose account" : nil].compactMap { $0 }.joined(separator: " · ")
        return BillRow(name: title, status: status, amount: Money.format(paid ? line.amountSen : line.remainingSen), isPaid: paid,
                       warns: !paid && (missing || isOverdue(line.dueDate)), canTick: paid || purchase.paymentMode != .automatic || !isAhead(line.dueDate),
                       tick: { togglePlan(purchase, line) }, open: { route = running ? .provider(purchase.accountID) : .purchase(purchase.id) }) {
            ProviderBadge(provider: profile?.provider ?? .custom, logo: purchase.logo ?? profile?.logo, size: 42)
        }
    }

    private func isOverdue(_ date: Date) -> Bool { date < Ledger.calendar.startOfDay(for: .now) }
    private func isAhead(_ date: Date) -> Bool { date > Ledger.calendar.startOfDay(for: .now) }

    // MARK: Actions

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

    private func addBill() {
        var subscription = SubscriptionForm.newSubscription(categories: categories.map(\.value), showsInBills: true)
        if !isCurrent { subscription.nextBillingDate = month }
        form = .add(subscription)
    }

    private func toggle(_ bill: BillOccurrence) {
        do {
            if let transaction = bill.transaction {
                try repository.undoSubscriptionPayment(id: transaction.id)
            } else if bill.reminderCompleted {
                try repository.untickSubscriptionReminder(id: bill.subscription.id, billingDate: bill.date)
            } else if bill.subscription.payment != .reminder && bill.accountID == nil {
                form = .edit(bill.subscription)
            } else if bill.subscription.asksAmount {
                paidText = bill.amountSen > 0 ? Money.plain(bill.amountSen) : ""
                paying = bill
            } else {
                record(bill)
            }
        } catch {
            errorMessage = userMessage(for: error)
        }
    }

    private func pay(_ bill: BillOccurrence) {
        switch Money.parse(paidText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            record(bill, amount: sen)
        }
    }

    private func record(_ bill: BillOccurrence, amount: Int? = nil, logged: LoggedPaymentFound.Answer = .ask) {
        do {
            try repository.tickSubscriptionBill(id: bill.subscription.id, billingDate: bill.date, amountSen: amount, logged: logged)
            paidCount += 1
        } catch let found as LoggedPaymentFound {
            question = LoggedPaymentQuestion(payments: found.payments) { record(bill, amount: amount, logged: $0) }
        } catch {
            errorMessage = userMessage(for: error)
        }
    }
}

/// One bill in the checklist: a tick, what it is, and its amount.
private struct BillRow<Logo: View>: View {
    let name: String
    let status: String
    let amount: String
    let isPaid: Bool
    let warns: Bool
    let canTick: Bool
    let tick: () -> Void
    let open: () -> Void
    @ViewBuilder let logo: Logo
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        HStack(spacing: 6) {
            Button(action: tick) {
                TrekkGlyph(isPaid ? "checkmark.circle.fill" : "circle", size: 24)
                    .foregroundStyle(isPaid ? Theme.income : canTick ? Theme.financialHighlight : Theme.inactive)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityLabel(isPaid ? "Undo payment for \(name)" : "Mark \(name) paid")
            .disabled(!canTick)
            Button(action: open) {
                HStack(spacing: 12) {
                    logo
                    let texts = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
                    texts {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(name).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(isPaid ? Theme.muted : Theme.text)
                                .lineLimit(2)
                            DueText(status, warns: warns)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(amount).font(Theme.font(.subheadline, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(isPaid ? Theme.muted : Theme.text)
                            .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
        }
        .padding(.vertical, 4)
    }
}

/// When something is due. What needs attention has a sign beside its colour.
struct DueText: View {
    let text: String
    let warns: Bool
    /// "Paid", with a green tick before the rest.
    let paid: String?

    init(_ text: String, warns: Bool, paid: String? = nil) {
        self.text = text
        self.warns = warns
        self.paid = paid
    }

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            if warns || paid != nil {
                TrekkGlyph(warns ? "exclamationmark.circle.fill" : "checkmark.circle.fill", size: 14)
                    .foregroundStyle(warns ? Theme.warning : Theme.income)
                    .accessibilityHidden(true)
            }
            if let paid, !warns {
                Text("\(Text(paid).foregroundColor(Theme.income)) · \(text)")
            } else {
                Text(text)
            }
        }
        .font(Theme.font(.caption))
        .foregroundStyle(warns ? Theme.warning : Theme.muted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([paid, text].compactMap { $0 }.joined(separator: " · "))
    }
}

// MARK: - Month details

/// A month's bills beside the money that came in, in total and for each account.
struct BillsMonthView: View {
    let month: Date
    @Query private var subscriptionModels: [SubscriptionModel]
    @Debts private var debts

    var body: some View {
        let debts = debts
        let overview = BillsOverview(month: month, today: .now, subscriptions: subscriptionModels.map(\.value), transactions: debts.transactions,
                                     purchases: debts.purchases, ledger: debts.ledger)
        let spare = overview.moneyInSen - overview.totalSen
        let names = Dictionary(debts.accounts.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let coverage = overview.coverage.sorted {
            guard let left = $0.id, let right = $1.id else { return $0.id != nil }
            return (names[left]?.name ?? "").localizedStandardCompare(names[right]?.name ?? "") == .orderedAscending
        }
        CardPage {
            VStack(alignment: .leading, spacing: 14) {
                FigureRow(label: spare < 0 ? "Short after bills" : "Left after bills", value: Money.format(abs(spare)), color: spare < 0 ? Theme.warning : Theme.text, large: true)
                FigureRow(label: "Money in", value: Money.format(overview.moneyInSen))
                FigureRow(label: "Bills", value: Money.format(overview.totalSen))
            }
            .padding(18)
            .card(radius: 22)
            .cardListRow()
            if !coverage.isEmpty {
                Text("By account").cardAlignedHeader().accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(coverage) { row in
                        let account = row.id.flatMap { names[$0] }
                        let short = row.totalSen - row.moneyInSen
                        if row.id != coverage.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 52) }
                        CardRow(symbol: "questionmark.circle", accountStyle: account?.style, title: account?.name ?? "No account set",
                                subtitle: account == nil ? nil : "\(Money.format(row.moneyInSen)) came in",
                                amount: Money.format(row.totalSen), caption: account == nil ? nil : short > 0 ? "\(Money.format(short)) short" : "Covered",
                                drawsCard: false, compact: true, smallText: true)
                    }
                }
                .padding(.horizontal, 14)
                .card(radius: 22)
                .cardListRow()
            }
        }
        .themedScroll()
        .navigationTitle(PayLaterFormat.month(month))
        .navigationBarTitleDisplayMode(.inline)
    }
}
