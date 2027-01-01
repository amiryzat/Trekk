import Charts
import SwiftData
import SwiftUI

// The pages behind the Debt half of Bills & Debt: what the months ahead cost, and every instalment.

/// The next twelve months as small bars, on the card that opens `RepaymentsView`.
struct MonthBars: View {
    let sen: [Int]
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let current = scheme == .dark ? Theme.controlAccent : Theme.amber
        let future = Theme.controlAccent.opacity(scheme == .dark && contrast == .standard ? 0.5 : 1)
        Canvas { context, size in
            let top = CGFloat(max(sen.max() ?? 0, 1)), step = size.width / CGFloat(max(sen.count, 1)), width = step * 0.6
            for (i, amount) in sen.enumerated() {
                let height = max(3, size.height * CGFloat(max(amount, 0)) / top)
                let bar = CGRect(x: step * (CGFloat(i) + 0.5) - width / 2, y: size.height - height, width: width, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 3), with: .color(amount == 0 ? Theme.muted.opacity(0.3) : i == 0 ? current : future))
            }
        }
    }
}

/// How this month's instalments stand against the repayment budget.
struct BudgetLine: View {
    let load: RepaymentLoad

    var body: some View {
        let over = load.budgetLeftSen < 0
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: min(Double(load.dueSen) / Double(max(load.budgetSen, 1)), 1)).tint(over ? Theme.budgetOver : Theme.budgetWithin).accessibilityHidden(true)
DueText("\(Money.format(abs(load.budgetLeftSen))) \(over ? "over your" : "left of your") \(Money.format(load.budgetSen)) budget", warns: over)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What the repayments mean for the months ahead: the chart, the coming weeks, the budget, the share of income and the cash forecast.
struct RepaymentsView: View {
    let repository: Repository

    @Debts private var debts
    @Query private var recurringModels: [RecurringTransactionModel]
    @Query private var subscriptionModels: [SubscriptionModel]
    @AppStorage(LoanSettings.repaymentBudgetKey) private var budgetSen = 0
    @AppStorage(CashSettings.bufferKey) private var bufferSen = 0
    @AppStorage(CashSettings.essentialKey) private var essentialMonthlySen = 0
    @State private var route: PayLaterRoute?
    @State private var editingBudget = false
    @State private var editingCash = false
    @State private var showsRatio = false

    var body: some View {
        let snapshot = debts
        let ledger = snapshot.ledger
        let today = Date.now
        let load = RepaymentLoad(ledger: ledger, recurring: recurringModels.map(\.value), transactions: snapshot.transactions, budgetSen: budgetSen, today: today)
        CardPage {
            RepaymentChart(months: ledger.monthlyCommitments(from: today, months: Self.months(until: ledger.lastDue(), from: today))).cardListRow()

            VStack(spacing: 14) {
                ForEach([7, 30, 90], id: \.self) { days in
                    let due = ledger.dueWithin(days: days, today: today)
                    FigureRow(label: "Next \(days) days", value: Money.format(due.confirmedSen + due.estimatedSen),
                              note: due.estimatedSen > 0 ? "\(Money.format(due.estimatedSen)) of it estimated" : nil)
                }
                if let last = ledger.lastDue() { FigureRow(label: "Debt-free by", value: PayLaterFormat.month(last)) }
                HStack { MoreLink("Full schedule") { route = .schedule }; Spacer(minLength: 0) }
            }
            .padding(18)
            .card(radius: 22)
            .cardListRow()

            card("Repayment budget", action: load.budgetSen > 0 ? "Edit" : "Set", { editingBudget = true }) {
                if load.budgetSen > 0 {
                    FigureRow(label: "This month", value: Money.format(load.dueSen))
                    BudgetLine(load: load)
                }
            }

            card("Debt service ratio", action: "About", { showsRatio = true }) {
                FigureRow(label: "Instalments of income", value: load.ratio.map { "\($0)%" } ?? "No income yet",
                          note: load.ratio == nil ? nil : "\(Money.format(load.dueSen)) of \(Money.format(load.incomeSen)) a month",
                          color: load.ratio == nil ? Theme.muted : Theme.text)
            }

            forecastCard(snapshot, today: today)
        }
        .themedScroll()
        .navigationTitle("Repayments")
        .navigationBarTitleDisplayMode(.inline)
        .debtPages($route, repository: repository)
        .sheet(isPresented: $editingBudget) { RepaymentBudgetForm() }
        .sheet(isPresented: $editingCash) { CashSettingsForm() }
        .alert("Debt service ratio", isPresented: $showsRatio) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(load.incomeSen > 0
                 ? "This month's instalments as a share of your monthly income. Income comes from More → Recurring, or from last month when none is set up."
                 : "Add your salary in More → Recurring, or record income, to compare your instalments with what you earn.")
        }
    }

    /// Up to the last instalment, at least half a year and at most two.
    static func months(until last: Date?, from today: Date) -> Int {
        guard let last else { return 6 }
        let count = Ledger.calendar.dateComponents([.month], from: Ledger.startOfMonth(containing: today), to: Ledger.startOfMonth(containing: last)).month ?? 0
        return min(max(count + 1, 6), 24)
    }

    private func card<Content: View>(_ title: String, action: String, _ perform: @escaping () -> Void, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Pill(action, action: perform).accessibilityLabel("\(action), \(title)")
            }
            .padding(.vertical, -6)
            content()
        }
        .padding(18)
        .card(radius: 22)
        .cardListRow()
    }

    private func forecastCard(_ snapshot: PayLaterSnapshot, today: Date) -> some View {
        let forecast = snapshot.forecast(today: today, days: 90, recurring: recurringModels.map(\.value), subscriptions: subscriptionModels.map(\.value),
                                         essentialMonthlySen: essentialMonthlySen, bufferSen: bufferSen)
        let trouble = forecast.shortfalls.first.map { "Below zero from \(PayLaterFormat.day($0))" }
            ?? forecast.bufferBreaches.first.map { "Below your \(Money.format(bufferSen)) buffer from \(PayLaterFormat.day($0))" }
        return card("Cash forecast", action: "Edit", { editingCash = true }) {
            if snapshot.hasCashAccount, let lowest = forecast.lowest {
                FigureRow(label: "Lowest in 90 days", value: Money.format(lowest.balanceSen), note: PayLaterFormat.day(lowest.date), color: trouble == nil ? Theme.text : Theme.warning)
                if let trouble { DueText(trouble, warns: true) }
                if !forecast.assumesIncome { Text("No expected income").font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
            } else { Text("No bank or cash account").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted) }
        }
    }
}

/// The instalments due each month. Touching a bar shows its month and amount.
private struct RepaymentChart: View {
    let months: [(month: Date, confirmedSen: Int, estimatedSen: Int)]
    @State private var touched: Date?

    var body: some View {
        let bars = months.map { DailySpend(day: $0.month, amountSen: $0.confirmedSen + $0.estimatedSen) }
        let picked = touched.flatMap { date in bars.lastIndex { $0.day <= date } }
        let every = max(1, (bars.count + 5) / 6)
        VStack(alignment: .leading, spacing: 14) {
            Text("Monthly repayments").font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                .opacity(picked == nil ? 1 : 0)  // the touched bar's month and amount take its place
            DrawnIn { at in
                Chart(Array(bars.enumerated()), id: \.element.day) { i, bar in
                    BarMark(x: .value("Month", bar.day, unit: .month, calendar: Ledger.calendar),
                            y: .value("Amount", Double(bar.amountSen) * ChartDrawing.bar(i, of: bars.count, at: at)), width: .ratio(0.7))
                        .foregroundStyle(Theme.controlAccent.opacity(picked == nil || picked == i ? 1 : 0.35))
                        .cornerRadius(3)
                        .accessibilityLabel(ReportPeriod.text(bar.day, "MMMM yyyy"))
                        .accessibilityValue(Money.format(bar.amountSen))
                }
                .chartYScale(domain: 0...max(bars.map(\.amountSen).max() ?? 0, 1))
                .chartXSelection(value: $touched)
                .reportGrid(bars, months: true)
                .chartBackground { proxy in
                    GeometryReader { geometry in
                        if let picked, let frame = proxy.plotFrame, let x = proxy.position(forX: bars[picked].day.addingTimeInterval(15 * 86_400)) {
                            BarGuide(x: x, plot: geometry[frame], day: ReportPeriod.text(bars[picked].day, "MMM yyyy"), amount: Money.format(bars[picked].amountSen))
                        }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        if let frame = proxy.plotFrame {
                            let plot = geometry[frame]
                            ForEach(Array(stride(from: 0, to: bars.count, by: every)), id: \.self) { i in
                                Text(ReportPeriod.text(bars[i].day, "MMM")).font(Theme.font(.caption2)).foregroundStyle(Theme.muted).fixedSize()
                                    .position(x: plot.minX + (proxy.position(forX: bars[i].day.addingTimeInterval(15 * 86_400)) ?? 0), y: plot.maxY + 10)
                            }
                        }
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .sensoryFeedback(.selection, trigger: picked) { $0 != nil && $1 != nil }
            .padding(.bottom, 20)
            .environment(\.calendar, Ledger.calendar)
            .environment(\.timeZone, Ledger.timeZone)
            .frame(height: 180)
        }
        .padding(18)
        .card(radius: 22)
    }
}

/// Every instalment, folded by month or by provider. The next month is open, and so is one with something overdue. What is paid comes last.
struct RepaymentScheduleView: View {
    let repository: Repository

    enum Order: CaseIterable {
        case month, provider
        var title: String {
            switch self {
            case .month: "Month"
            case .provider: "Provider"
            }
        }
    }

    struct Group: Identifiable {
        let id: String
        let title: String
        let lines: [PayLaterLine]
        var sen: Int { lines.reduce(0) { $0 + ($1.remainingSen > 0 ? $1.remainingSen : $1.amountSen) } }
    }

    @Debts private var debts
    @State private var chosenOrder = Order.month
    @State private var showsAll = false
    @State private var extraMonthsHeight: CGFloat = 0
    @State private var route: PayLaterRoute?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// More are behind Show all.
    private static let visibleGroups = 6

    /// With one plan both orders would say the same.
    private var hasChoice: Bool { Set(debts.ledger.lines.filter { $0.remainingSen > 0 && !$0.isCharge }.map(\.purchaseID)).count > 1 }
    private var order: Order { hasChoice ? chosenOrder : .month }

    var body: some View {
        let snapshot = debts
        let open = groups(snapshot, paid: false), paid = groups(snapshot, paid: true)
        let today = Date.now
        CardPage {
            // Part of the page: fixed at the top it lay over the rows, and a change far down left the page blank.
            if hasChoice {
                SegmentedSelector("Group by", selection: $chosenOrder, options: Order.allCases, onPage: true, title: \.title).cardListRow()
            }
            // The cards share a layout, so each one follows the previous card's clipped edge.
            VStack(spacing: 0) {
                ForEach(open.prefix(Self.visibleGroups)) { group in
                    scheduleCard(group, first: open.first?.id, snapshot: snapshot, today: today)
                }
                if open.count > Self.visibleGroups {
                    VStack(spacing: 0) {
                        ForEach(open.dropFirst(Self.visibleGroups)) { group in
                            scheduleCard(group, first: open.first?.id, snapshot: snapshot, today: today)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { extraMonthsHeight = $0 }
                    .modifier(ScheduleViewport(height: showsAll ? extraMonthsHeight : 0))
                    .allowsHitTesting(showsAll)
                    .accessibilityHidden(!showsAll)

                    Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) { showsAll.toggle() } } label: {
                        Text(showsAll ? "Show less" : "Show all \(open.count)")
                            .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.apricot)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                    .cardListRow()
                }
                if !paid.isEmpty {
                    let lines = paid.flatMap(\.lines)
                    FoldCard(title: "Paid", note: "\(lines.count)", foldsInPlace: true) {
                        rows(lines, snapshot, paid: true, today: today)
                    }
                    .cardListRow()
                    .padding(.top, 16)
                    .geometryGroup()
                }
            }
        }
        .solidTop()
        .themedScroll()
        .emptyPage(open.isEmpty && paid.isEmpty, "No instalments", glyph: "calendar")
        .navigationTitle("Schedule")
        .navigationBarTitleDisplayMode(.inline)
        .debtPages($route, repository: repository)
    }

    private func scheduleCard(_ group: Group, first: String?, snapshot: PayLaterSnapshot, today: Date) -> some View {
        FoldCard(title: group.title, note: Money.format(group.sen),
                 opensByItself: order == .month && (group.id == first || group.lines.contains { $0.status(today: today) == .overdue }),
                 foldsInPlace: true) {
            rows(group.lines, snapshot, paid: false, today: today)
        }
        .cardListRow()
        .geometryGroup()
    }

    private func groups(_ snapshot: PayLaterSnapshot, paid: Bool) -> [Group] {
        let lines = snapshot.ledger.lines.filter { ($0.remainingSen == 0) == paid }.sorted { ($0.dueDate, $0.item) < ($1.dueDate, $1.item) }
        var keys: [String] = [], byKey: [String: [PayLaterLine]] = [:]
        for line in lines {
            let key = switch order {
            case .month: PayLaterFormat.month(line.dueDate)
            case .provider: line.accountID.uuidString
            }
            if byKey[key] == nil { keys.append(key) }
            byKey[key, default: []].append(line)
        }
        return keys.map { key in
            let mine = byKey[key] ?? []
            let title = switch order {
            case .month: key
            case .provider: snapshot.name(mine.first?.accountID)
            }
            return Group(id: key, title: title, lines: mine)
        }
    }

    private func rows(_ lines: [PayLaterLine], _ snapshot: PayLaterSnapshot, paid: Bool, today: Date) -> some View {
        let byPlan = paid || order == .provider ? Dictionary(grouping: lines.filter { !$0.isCharge }, by: \.purchaseID) : [:]
        let visible = lines.filter { line in
            line.isCharge || byPlan[line.purchaseID]?.first?.id == line.id || byPlan[line.purchaseID] == nil
        }
        let purchases = Dictionary(uniqueKeysWithValues: snapshot.purchases.map { ($0.id, $0) })
        return VStack(spacing: 0) {
            ForEach(visible) { line in
                let profile = snapshot.profile(line.accountID)
                let provider = profile?.provider ?? .custom
                let plan = purchases[line.purchaseID]
                let logo = plan?.logo ?? profile?.logo
                if line.id != visible.first?.id {
                    Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 52)
                }
                if !line.isCharge, let parts = byPlan[line.purchaseID] {
                    let sen = parts.reduce(0) { $0 + (paid ? $1.amountSen : $1.remainingSen) }
                    let count = paid ? "\(parts.count) of \(line.count)" : "\(parts.count) \(parts.count == 1 ? "instalment" : "instalments")"
                    let next = switch line.status(today: today) {
                    case .overdue: "Overdue since \(PayLaterFormat.dayYear(line.dueDate))"
                    case .dueToday: "Due today"
                    default: "Next \(PayLaterFormat.dayYear(line.dueDate))"
                    }
                    let progress = if !paid { count }
                        else if order == .provider { count + " · " + snapshot.name(line.accountID) }
                        else { count + " · " + PayLaterFormat.dayYear(parts.last?.dueDate ?? line.dueDate) }
                    Button { route = .purchaseSchedule(line.purchaseID) } label: {
                        DebtRow(provider: provider, logo: logo, title: line.item, status: progress,
                                warns: !paid && line.status(today: today) == .overdue, paid: paid ? "Paid" : nil,
                                amount: Money.format(sen), quiet: paid, detail: paid ? nil : next, compactStatus: paid)
                    }
                    .buttonStyle(.press)
                } else {
                    Button { route = line.isCharge ? .bill(PayLaterBill.ID(accountID: line.accountID, month: Ledger.startOfMonth(containing: line.dueDate))) : .purchase(line.purchaseID) } label: {
                        ScheduleRow(provider: provider, logo: logo, title: line.item, line: line)
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }
}

/// Uses the same height for placement and clipping on every frame of Show less.
private struct ScheduleViewport: ViewModifier, Animatable {
    var height: CGFloat
    var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content
            .frame(height: max(0, height), alignment: .top)
            .clipped()
            .transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
    }
}

/// The content stays at full size inside a viewport whose lower edge moves.
struct FoldInPlace: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        FoldHeight(fraction: phase.isIdentity ? 1 : 0) { content }
            .clipped()
    }

    private struct FoldHeight: Layout {
        var fraction: Double
        var animatableData: Double {
            get { fraction }
            set { fraction = newValue }
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let child = subviews.first else { return .zero }
            let full = child.sizeThatFits(.init(width: proposal.width, height: nil))
            return CGSize(width: full.width, height: full.height * min(1, max(0, fraction)))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: .init(width: bounds.width, height: nil))
        }
    }
}
