import Charts
import SwiftData
import SwiftUI

private struct HomeFormTarget: Identifiable {
    let transaction: Transaction
    var id: UUID { transaction.id }
}

struct HomeView: View {
    let repository: Repository
    let onSeeAll: () -> Void
    let onProfile: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Query private var txModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Query private var budgetModels: [BudgetModel]
    @Query private var subscriptionModels: [SubscriptionModel]
    @Query private var payLaterProfiles: [PayLaterAccountModel]
    @Query private var payLaterPurchases: [PayLaterPurchaseModel]
    @State private var form: HomeFormTarget?
    @State private var errorMessage: String?
    @State private var showingReviewInbox = false
    @State private var showingBills = false
    @State private var trendRange: TrendRange = .week
    /// Where the finger is on the trend chart; nil when not touching.
    @State private var trendSelection: Date?

    private var transactions: [Transaction] { txModels.map(\.value) }
    private var confirmedTransactions: [Transaction] { transactions.filter { $0.status == .confirmed } }
    private var reviewItems: [Transaction] { transactions.filter { $0.status == .needsReview } }
    private var accounts: [Account] { accountModels.map(\.value).inOrder }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }
    private var monthTotals: MonthTotals { Ledger.totals(for: confirmedTransactions, inMonthOf: .now) }
    private var trend: [DailySpend] { Ledger.spendingTrend(for: confirmedTransactions, range: trendRange, containing: .now) }
    private var overallBudget: Budget? { budgetModels.map(\.value).first { $0.categoryID == nil } }

    private var recentTransactions: [Transaction] {
        Array(confirmedTransactions
            .sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) }
            .prefix(5))
    }

    var body: some View {
        NavigationStack {
            List {
                homeHeader
                    .cardListRow()

                if !accounts.isEmpty {
                    Section {
                        AccountCardDeck(cards: accountCards)
                            .padding(.top, 8)
                            .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 5, trailing: 0))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    } header: {
                        HStack {
                            Text("My Cards")
                                .font(Theme.font(.title2, weight: .semibold))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            NavigationLink("See All") {
                                AccountsView(repository: repository)
                            }
                            .font(Theme.font(.subheadline, weight: .semibold))
                            .foregroundStyle(Theme.apricot)
                            .textCase(nil)
                        }
                        .cardAlignedHeader()
                    }
                    .listSectionMargins(.bottom, 0)
                }

                overview
                    .cardListRow()

                billsCard
                    .cardListRow()

                spendingTrend
                    .cardListRow()

                if confirmedTransactions.isEmpty {
                    ContentUnavailableView(
                        accounts.isEmpty ? "Add an account first" : "No transactions yet",
                        systemImage: accounts.isEmpty ? "building.columns" : "tray",
                        description: Text(accounts.isEmpty
                            ? "Open More → Accounts and add one, then come back to log a transaction."
                            : "Tap + to log your first one."))
                    .cardListRow()
                }

                if !recentTransactions.isEmpty {
                    recentActivityCard
                        .cardListRow()
                }
            }
            .listStyle(.plain)
            .listSectionSpacing(20)
            .mainTabBackground()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingReviewInbox) {
                NavigationStack {
                    ReviewInboxView(repository: repository)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showingReviewInbox = false }
                            }
                        }
                }
            }
            .sheet(isPresented: $showingBills) {
                BillsAndDebtSheet(repository: repository)
            }
            .task(id: payLaterReminderKey) {
                let profiles = payLaterProfiles.map(\.value)
                PayLaterReminders.schedule(bills: payLaterLedger.bills, profiles: profiles,
                                           names: Dictionary(accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                                           now: .now)
            }
            .sheet(item: $form) { target in
                if target.transaction.type?.isBalanceAdjustment == true {
                    BalanceAdjustmentDetailView(transaction: target.transaction, accounts: accounts)
                } else {
                    TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: target.transaction)
                }
            }
            .alert("Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private var homeHeader: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting.uppercased())
                    .font(Theme.font(.caption, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.muted)
                Text("Home")
                    .font(Theme.font(.largeTitle, weight: .semibold))
                    .foregroundStyle(Theme.text)
            }
            Spacer()
            Button { showingReviewInbox = true } label: {
                Image(systemName: reviewItems.isEmpty ? "bell" : "bell.badge.fill")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(reviewItems.isEmpty ? Theme.text : Theme.amber)
                    .frame(width: 46, height: 46)
                    .background(Theme.card, in: .circle)
                    .overlay(Circle().strokeBorder(Theme.hairline))
            }
            .buttonStyle(.press)
            .accessibilityLabel("Review inbox")

            Button(action: onProfile) {
                ProfileAvatar(size: 46)
            }
            .buttonStyle(.press)
            .accessibilityLabel("Profile")
        }
        .padding(.top, 8)
    }

    private var accountCards: [AccountCard] {
        let now = Date.now
        let month = now.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).month(.wide).year())
        let transactions = confirmedTransactions
        let byAccount = Dictionary(grouping: transactions, by: \.accountID)
        let payLater = payLaterLedger
        let profiled = Set(payLaterProfiles.map(\.id))
        return accounts.map { account in
            let totals = Ledger.totals(for: byAccount[account.id, default: []], inMonthOf: now)
            return AccountCard(
                title: account.name,
                subtitle: "\(account.provider.displayName) · \(month)",
                icon: account.provider.symbolName,
                // PayLater cards show what is owed, including instalments paid before tracking started.
                balance: profiled.contains(account.id)
                    ? (payLater.creditSen[account.id] ?? 0) - payLater.outstandingSen(for: account.id)
                    : Ledger.balanceSen(for: account, transactions: transactions),
                spending: totals.spendingSen,
                income: totals.incomeSen
            )
        }
    }

    private var overview: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                MetricCard(
                    title: "Total Income",
                    amount: monthTotals.incomeSen,
                    symbol: "arrow.down",
                    color: Theme.accentIcon,
                    badgeFill: Theme.incomeMetricFill
                )
                MetricCard(
                    title: "Expenses",
                    amount: monthTotals.spendingSen,
                    symbol: "arrow.up",
                    color: Theme.expenseIcon,
                    badgeFill: Theme.expenseMetricFill
                )
            }
            if let budget = overallBudget.map({ BudgetPlan.status(of: $0, on: .now, transactions: confirmedTransactions) }), !budget.isRestDay {
                MetricCard(title: budget.period == .monthly ? "Budget Remaining" : "Budget Left \(budget.when.capitalized)", amount: budget.remainingSen,
                           symbol: "gauge", color: Theme.income, badgeFill: Theme.income.opacity(0.14))
            }
        }
    }

    private var billsCard: some View {
        let summary = BillsMonth(containing: .now, subscriptions: subscriptionModels.map(\.value),
                                 transactions: transactions)
        let tracked = Set(payLaterPurchases.filter(\.tracksInBills).map(\.id))
        let month = Ledger.startOfMonth(containing: .now)
        let ledger = payLaterLedger
        let planLines = tracked.isEmpty ? [] : ledger.lines.filter {
            tracked.contains($0.purchaseID) && Ledger.startOfMonth(containing: $0.dueDate) == month
        }
        let total = summary.totalSen + planLines.reduce(0) { $0 + $1.amountSen }
        let remaining = summary.remainingSen + planLines.reduce(0) { $0 + $1.remainingSen }
        let next = ledger.nextBill()
        let overdue = next?.status(today: .now) == .overdue
        return Button { showingBills = true } label: {
            HStack(spacing: 12) {
                IconBadge(symbol: "calendar.badge.checkmark", highlighted: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Bills & Debt")
                        .font(Theme.font(.headline, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text("\(Money.format(remaining)) remaining of \(Money.format(total)) this month")
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.muted)
                    if let next {
                        Text("\(Money.format(ledger.outstandingSen)) debt · \(Money.format(next.remainingSen)) \(overdue ? "overdue" : "due \(PayLaterFormat.day(next.dueDate))")")
                            .font(Theme.font(.caption))
                            .foregroundStyle(overdue ? Theme.warning : Theme.muted)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(Theme.font(.caption, weight: .semibold))
                    .foregroundStyle(Theme.apricot)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .card(radius: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("open-bills")
    }

    private var payLaterLedger: PayLaterLedger {
        let profiles = payLaterProfiles.map(\.value)
        let purchases = payLaterPurchases.map(\.value)
        return PayLaterLedger(purchases: purchases, payments: PayLaterLedger.payments(
            from: transactions, purchases: purchases, accountIDs: Set(purchases.map(\.accountID) + profiles.map(\.id))))
    }

    private var payLaterReminderKey: String {
        PayLaterReminders.key(bills: payLaterLedger.bills, profiles: payLaterProfiles.map(\.value),
                              names: Dictionary(accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }))
    }

    @ViewBuilder private var spendingTrend: some View {
        let points = trend
        let light = colorScheme == .light
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Spending Trend")
                        .font(Theme.font(.title2, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(trendSubtitle)
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                TrendRangePicker(selection: $trendRange)
            }

            if points.allSatisfy({ $0.amountSen == 0 }) {
                ContentUnavailableView(
                    "No spending this \(trendRangeNoun)",
                    systemImage: "chart.xyaxis.line",
                    description: Text("Your \(trendRangeNoun)ly trend will appear here."))
                .frame(maxWidth: .infinity, minHeight: 160)
            } else {
                let axisDates = trendAxisDates
                Chart {
                    ForEach(axisDates, id: \.self) { date in
                        RuleMark(x: .value("Day", date))
                            .foregroundStyle(Theme.gridline)
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                            .accessibilityHidden(true)
                    }
                    ForEach(points) { point in
                        AreaMark(
                            x: .value("Day", center(point.day)),
                            y: .value("Spent", point.amountSen)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(
                            LinearGradient(
                                colors: light ? [Theme.lightTrendFill.opacity(0.14), Theme.lightTrendFill.opacity(0)]
                                    : [Theme.amber.opacity(0.34), Theme.amber.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("Day", center(point.day)),
                            y: .value("Spent", point.amountSen)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(
                            LinearGradient(
                                colors: light ? [Theme.lightTrendStroke, Theme.lightTrendStroke] : [Theme.amber, Theme.apricot],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .lineStyle(StrokeStyle(lineWidth: light ? 3 : 4, lineCap: .round, lineJoin: .round))
                        .shadow(color: light ? .clear : Theme.amber.opacity(0.45), radius: 6)
                    }
                    // While touching or dragging: a guide line and the snapped point. The readout is `trendReadout`.
                    if let picked = selectedTrendPoint(in: points) {
                        RuleMark(x: .value("Day", center(picked.day)))
                            .foregroundStyle(Theme.chartGuide)
                            .lineStyle(StrokeStyle(lineWidth: 1))
                        PointMark(x: .value("Day", center(picked.day)), y: .value("Spent", picked.amountSen))
                            .symbolSize(90)
                            .foregroundStyle(Theme.text)
                    }
                    // Marks "now"; also draws something when only one bucket exists.
                    if let last = points.last {
                        PointMark(x: .value("Day", center(last.day)), y: .value("Spent", last.amountSen))
                            .symbolSize(70)
                            .foregroundStyle(light ? Theme.lightTrendStroke : Theme.apricot)
                    }
                }
                .chartXSelection(value: $trendSelection)
                .onChange(of: trendRange) { _, _ in trendSelection = nil }
                .chartYScale(domain: .automatic(includesZero: true), range: .plotDimension(padding: 8))
                .chartXScale(domain: trendDomain, range: .plotDimension(padding: trendRange == .week ? 16 : 8))
                .chartYAxis(.hidden)
                .chartXAxis(.hidden)
                .chartOverlay { proxy in
                    trendLabels(proxy: proxy, dates: axisDates)
                    trendReadout(proxy: proxy, points: points)
                }
                .padding(.bottom, 20)
                .frame(height: 190)
                .clipped()  // marks and labels fly across while the range changes; keep them in the chart
            }
        }
        .padding(20)
        .clipShape(.rect(cornerRadius: 24))  // ...and never outside the card
        .card(radius: 24)
    }

    private var trendRangeNoun: String {
        switch trendRange {
        case .week: "week"
        case .month: "month"
        case .year: "year"
        }
    }

    /// Future buckets have gridlines and labels until there is a point to select.
    private func selectedTrendPoint(in points: [DailySpend]) -> DailySpend? {
        guard let touched = trendSelection,
              let bucket = Ledger.calendar.dateInterval(of: trendStep, for: touched) else { return nil }
        return points.first { $0.day == bucket.start }
    }

    private var trendStep: Calendar.Component { trendRange == .year ? .month : .day }

    /// Middle of a bucket (day for W and M, month for Y). Marks, gridlines, labels and the scrub line all use
    /// this one x position, so a point sits exactly on its label.
    private func center(_ bucket: Date) -> Date {
        Ledger.calendar.dateInterval(of: trendStep, for: bucket)
            .map { $0.start.addingTimeInterval($0.duration / 2) } ?? bucket
    }

    /// Axis ticks: every day of the week, every 7th day of the month, every 2nd month of the year.
    private var trendAxisDates: [Date] {
        guard let period = Ledger.period(for: trendRange, containing: .now) else { return [] }
        var all: [Date] = []
        var bucket = period.start
        while bucket < period.end, let next = Ledger.calendar.date(byAdding: trendStep, value: 1, to: bucket) {
            all.append(center(bucket)); bucket = next
        }
        let every = trendRange == .week ? 1 : trendRange == .month ? 7 : 2
        return all.enumerated().filter { $0.offset % every == 0 }.map(\.element)
    }

    private var trendAxisFormat: Date.FormatStyle {
        let style = Date.FormatStyle(timeZone: Ledger.timeZone)
        return switch trendRange {
        case .week: style.weekday(.abbreviated)
        case .month: style.day()
        case .year: style.month(.abbreviated)
        }
    }

    private func trendLabels(proxy: ChartProxy, dates: [Date]) -> some View {
        GeometryReader { geometry in
            if let frame = proxy.plotFrame {
                let plot = geometry[frame]
                ForEach(dates, id: \.self) { date in
                    if let x = proxy.position(forX: date) {
                        Text(date.formatted(trendAxisFormat))
                            .font(Theme.font(.caption2))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: 32)
                            .position(x: plot.minX + x, y: plot.maxY + 10)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Plain text beside the scrub line, placed by `TrendGeometry` in open space with clearance from the curve,
    /// the active dot and the scrub line. No background.
    /// W and M points are days, Y points are months, so the label follows the bucket size.
    @ViewBuilder private func trendReadout(proxy: ChartProxy, points: [DailySpend]) -> some View {
        GeometryReader { geo in
            if let picked = selectedTrendPoint(in: points), let frame = proxy.plotFrame,
               let x = proxy.position(forX: center(picked.day)),
               let y = proxy.position(forY: picked.amountSen) {
                let plot = geo[frame]
                let curve = TrendGeometry.curve(through: points.compactMap { p in
                    guard let px = proxy.position(forX: center(p.day)), let py = proxy.position(forY: p.amountSen) else { return nil }
                    return CGPoint(x: px, y: py)
                })
                let size = CGSize(width: 108, height: 40)
                let rect = TrendGeometry.readoutRect(size: size, plot: plot.size, scrub: CGPoint(x: x, y: y), curve: curve)
                let onRight = rect.minX > x
                let style = Date.FormatStyle(timeZone: Ledger.timeZone)
                let label = trendRange == .year
                    ? picked.day.formatted(style.month(.wide).year())
                    : picked.day.formatted(style.weekday(.abbreviated).day().month(.abbreviated))
                VStack(alignment: onRight ? .leading : .trailing, spacing: 2) {
                    Text(label).font(Theme.font(.caption, weight: .medium)).foregroundStyle(Theme.muted)
                    Text(Money.format(picked.amountSen)).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                .shadow(color: Theme.chartReadoutShadow, radius: 3)
                .frame(width: size.width, height: size.height, alignment: onRight ? .leading : .trailing)
                .position(x: plot.minX + rect.midX, y: plot.minY + rect.midY)
            }
        }
        .allowsHitTesting(false)
    }

    private var trendDomain: ClosedRange<Date> {
        let now = Date.now
        guard let period = Ledger.period(for: trendRange, containing: now) else { return now...now }
        // The first and last weekly points already have equal room from the scale padding.
        if trendRange == .week {
            return center(period.start)...center(period.end.addingTimeInterval(-1))
        }
        return period.start...period.end
    }

    private var trendSubtitle: String {
        let style = Date.FormatStyle(timeZone: Ledger.timeZone)
        guard let period = Ledger.period(for: trendRange, containing: .now) else { return "" }
        switch trendRange {
        case .week:
            let last = period.end.addingTimeInterval(-1)
            return "\(period.start.formatted(style.day().month(.abbreviated))) – \(last.formatted(style.day().month(.abbreviated).year()))"
        case .month: return period.start.formatted(style.month(.wide).year())
        case .year: return period.start.formatted(style.year())
        }
    }

    private var recentActivityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent Activity")
                    .font(Theme.font(.title3, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button(action: onSeeAll) {
                    HStack(spacing: 4) {
                        Text("View")
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(Theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(Theme.apricot)
                }
                .buttonStyle(.press)
                .accessibilityLabel("View history")
            }

            VStack(spacing: 0.5) { // Match the space occupied by dividers in Transactions.
                ForEach(recentTransactions) { transaction in
                    Button { form = HomeFormTarget(transaction: transaction) } label: {
                        TransactionRow(
                            transaction: transaction,
                            accounts: accounts,
                            categories: categories,
                            showDate: true,
                            grouped: true,
                            compact: true,
                            smallText: true
                        )
                    }
                    .buttonStyle(.press)
                    // The card is one list row, so swipe-to-delete is gone; keep delete one long-press away.
                    .contextMenu {
                        Button("Delete", systemImage: "trash", role: .destructive) { delete([transaction]) }
                    }
                }
            }
        }
        .padding(20)
        .card(radius: 24)
    }

    private var greeting: String {
        switch Ledger.calendar.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    private func delete(_ items: [Transaction]) {
        do { for transaction in items { try repository.deleteTransaction(id: transaction.id) } }
        catch { errorMessage = userMessage(for: error) }
    }
}

private struct MetricCard: View {
    let title: String
    let amount: Int
    let symbol: String
    let color: Color
    let badgeFill: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(title.uppercased())
                    .font(Theme.font(.caption2, weight: .semibold))
                    .tracking(0.7)
                    .foregroundStyle(Theme.muted)
                Spacer()
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(color)
                    .frame(width: 32, height: 32)
                    .background(badgeFill, in: .circle)
            }
            Text(Money.format(amount))
                .font(Theme.font(.title3, weight: .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.64)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
    }
}

/// W / M / Y switch: amber capsule on the selected range.
private struct TrendRangePicker: View {
    @Binding var selection: TrendRange
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(TrendRange.allCases, id: \.self) { range in
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { selection = range }
                } label: {
                    Text(letter(range))
                        .font(Theme.font(.caption, weight: .bold))
                        .foregroundStyle(selection == range ? Theme.onRangeSelection : Theme.muted)
                        .frame(width: 36, height: 30)
                        .background {
                            if selection == range { Capsule().fill(Theme.actionFill) }
                        }
                }
                .buttonStyle(.press)
                .accessibilityLabel(name(range))
                .accessibilityAddTraits(selection == range ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.card, in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.hairline))
    }

    private func letter(_ range: TrendRange) -> String {
        switch range {
        case .week: "W"
        case .month: "M"
        case .year: "Y"
        }
    }

    private func name(_ range: TrendRange) -> String {
        switch range {
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}

private struct AccountCardDeck: View {
    let cards: [AccountCard]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    /// Where the deck rests or the finger holds it, in cards. While `settling` is set, that says where it is.
    @State private var position: CGFloat = 0
    /// Pulling where there is no card: the whole stack gives a little.
    @State private var atEdge = false
    @State private var isHorizontalDrag: Bool?
    /// Where the finger took hold: the cards may still have been moving.
    @State private var grab: (drag: CGFloat, x: CGFloat) = (0, 0)
    @State private var settling: DeckSettle?
    @GestureState private var dragging = false

    private var depth: Int { min(cards.count - 1, 2) }
    private var peekWidth: CGFloat { CGFloat(depth) * AccountCardStack.peek }
    private var current: Int { AccountCardStack.index(at: page, of: cards.count) }

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geometry in
                let travel = geometry.size.width - AccountCardStack.inset
                // Worked out for every frame instead of with `withAnimation`: a finger can then catch the cards exactly
                // where they are, and other changes in the same moment can't cancel the spring.
                TimelineView(.animation(paused: settling == nil)) { context in
                    AccountCardStack(cards: cards, page: page, travel: travel, atEdge: atEdge, tilts: !reduceMotion,
                                     position: settling?.position(at: context.date) ?? position)
                }
                .allowsHitTesting(false)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(Color.clear.contentShape(Rectangle()))
                .simultaneousGesture(swipe(travel: travel))
                .overlay(alignment: .trailing) {
                    if depth > 0 {
                        Button { move(to: page + 1) } label: {
                            Color.clear
                                .frame(width: peekWidth, height: AccountCard.height - AccountCardStack.peek)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .padding(.trailing, AccountCardStack.inset)
                        .accessibilityLabel("Next account card")
                    }
                }
                .clipped() // The full row reaches the screen edges, beyond the deck's resting inset.
            }
            .frame(height: AccountCard.height)

            if cards.count > 1 {
                PagerIndicator(count: cards.count, current: current) { target in
                    let difference = target - current
                    if abs(difference) == 1 {
                        move(to: page + difference)
                    } else {
                        jump(to: page + difference)
                    }
                }
            }
        }
        .task(id: settling?.start) {
            guard let start = settling?.start, (try? await Task.sleep(for: .seconds(DeckSettle.duration))) != nil else { return }
            if settling?.start == start { settling = nil } // A tap may just have started the next one.
        }
        .onChange(of: cards.count) { jump(to: 0) }
        .onChange(of: dragging) {
            guard !dragging else { return }
            isHorizontalDrag = nil
            if settling == nil, position != CGFloat(page) { move(to: page) } // The system took the gesture away.
        }
    }

    private func canSwipe(_ direction: Int) -> Bool {
        cards.indices.contains(current + direction)
    }

    private func swipe(travel: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .updating($dragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                let x = value.translation.width
                if isHorizontalDrag == nil {
                    isHorizontalDrag = abs(x) > abs(value.translation.height)
                    guard isHorizontalDrag == true else { return }
                    let shown = (settling?.position(at: .now) ?? position) - CGFloat(page)
                    grab = (atEdge ? DeckSettle.pull(for: shown) : shown, x)
                    settling = nil
                }
                guard isHorizontalDrag == true, travel > 0 else { return }
                let pulled = grab.drag - (x - grab.x) / travel
                atEdge = !canSwipe(pulled > 0 ? 1 : -1) && DeckSettle.pullsEdge(pulled, from: grab.drag, already: atEdge)
                position = CGFloat(page) + (atEdge ? DeckSettle.give(for: pulled) : DeckSettle.held(pulled, from: grab.drag))
            }
            .onEnded { value in
                guard isHorizontalDrag == true, travel > 0 else { return }
                let pulled = grab.drag - (value.translation.width - grab.x) / travel
                let speed = -value.velocity.width / travel
                let step = DeckSettle.step(from: grab.drag, to: pulled, projected: pulled + speed * 0.2)
                move(to: canSwipe(step) ? page + step : page, speed: min(4, max(-4, speed)))
            }
    }

    /// Springs to a page. `speed` is in cards per second; without one, cards that still move keep theirs.
    private func move(to target: Int, speed: CGFloat? = nil) {
        let now = Date.now
        settling = reduceMotion ? nil : DeckSettle(from: settling?.position(at: now) ?? position, to: CGFloat(target),
                                                   speed: speed ?? settling?.speed(at: now) ?? 0, start: now)
        if target != page { atEdge = false }
        page = target
        position = CGFloat(target)
    }

    private func jump(to target: Int) {
        page = target
        position = CGFloat(target)
        atEdge = false
        settling = nil
    }
}

/// The cards at one position of the deck. The front card leaves to the left and comes back over the stack, while the
/// others grow into place or sink back, as on Android.
private struct AccountCardStack: View {
    static let inset: CGFloat = 20
    static let peek: CGFloat = 14

    let cards: [AccountCard]
    let page: Int
    let travel: CGFloat
    let atEdge: Bool
    let tilts: Bool
    let position: CGFloat

    var body: some View {
        let depth = min(cards.count - 1, 2)
        let width = max(1, travel - Self.inset - CGFloat(depth) * Self.peek)
        // At the edge the stack keeps its shape and moves as a whole.
        let front = atEdge ? CGFloat(page) : position
        let shift = atEdge ? (CGFloat(page) - position) * travel : 0
        let first = Int(front.rounded(.down))
        ZStack(alignment: .leading) {
            ForEach(first...(first + depth + 1), id: \.self) { slot in
                let distance = CGFloat(slot) - front
                let layer = min(max(distance, 0), CGFloat(depth + 1))
                cards[Self.index(at: slot, of: cards.count)]
                    .frame(width: width)
                    .scaleEffect(x: 1, y: 1 - layer * Self.peek / AccountCard.height)
                    .rotationEffect(.degrees(tilts ? Double(min(distance, 0)) * 2.5 : 0))
                    .offset(x: Self.inset + (distance < 0 ? distance * travel : layer * Self.peek) + shift)
                    .opacity(min(1, max(0, CGFloat(depth + 1) - distance)))
                    .zIndex(-Double(slot))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("active-account-card", isEnabled: slot == page)
                    .accessibilityHidden(slot != page)
            }
        }
    }

    /// The exposed edge can cycle from the last card back to the first.
    static func index(at slot: Int, of count: Int) -> Int { (slot % count + count) % count }
}

/// Where the cards are on screen while they spring to a page, so a finger can take hold of them there.
struct DeckSettle {
    /// The spring of the Android app: stiffness 280, damping ratio 0.86.
    static let spring = Spring(mass: 1, stiffness: 280, damping: 2 * 0.86 * 280.0.squareRoot())
    /// Seconds until nothing visible moves any more.
    static let duration = 0.8
    let from: CGFloat
    let to: CGFloat
    /// Cards per second at the start.
    let speed: CGFloat
    let start: Date

    /// The speed relative to the distance, as `Spring` wants it.
    var velocity: CGFloat { abs(to - from) > 0.001 ? speed / (to - from) : 0 }

    func position(at date: Date) -> CGFloat {
        let time = max(0, date.timeIntervalSince(start))
        guard time < Self.duration else { return to }
        return from + (to - from) * Self.spring.value(target: 1, initialVelocity: velocity, time: time)
    }

    func speed(at date: Date) -> CGFloat {
        let time = max(0, date.timeIntervalSince(start))
        guard time < Self.duration else { return 0 }
        return (to - from) * Self.spring.velocity(target: 1, initialVelocity: velocity, time: time)
    }

    /// How far the stack gives when it is pulled where there is no card, and the pull that belongs to such a give.
    static func give(for pulled: CGFloat) -> CGFloat { 0.35 * pulled / (1 + abs(pulled)) }
    static func pull(for give: CGFloat) -> CGFloat {
        let give = min(0.3, max(-0.3, give))
        return give / (0.35 - abs(give))
    }

    /// Whether a pull with no card on that side moves the whole stack. Not when the finger caught a card that was still
    /// on its way from there, as after cycling from the last card to the first.
    static func pullsEdge(_ pulled: CGFloat, from grab: CGFloat, already: Bool) -> Bool {
        already || pulled * grab <= 0 || abs(grab) < 0.1
    }

    /// One card either way, or as far as the cards still were when the finger caught them.
    static func held(_ pulled: CGFloat, from grab: CGFloat) -> CGFloat {
        min(max(1, grab), max(min(-1, grab), pulled))
    }

    /// How many cards a swipe moves: -1, 0 or 1. The finger's own movement gives the direction, because the cards may
    /// still be settling from the last swipe. Where it is heading decides, so flicking back after a long pull stays.
    /// A flick too short to have moved goes by its speed.
    static func step(from start: CGFloat, to end: CGFloat, projected: CGFloat) -> Int {
        let direction = (end, projected) > (start, start) ? 1 : -1
        return projected * CGFloat(direction) > 0.26 ? direction : 0
    }
}

enum PagerMath {
    /// Page under a touch at `x` on a track `width` wide that is split evenly between `count` pages.
    static func page(atX x: CGFloat, width: CGFloat, count: Int) -> Int {
        guard count > 0, width > 0 else { return 0 }
        let fraction = min(max(x / width, 0), 0.999_999)
        return Int(fraction * CGFloat(count))
    }
}

private struct PagerIndicator: View {
    let count: Int
    let current: Int
    let onSelect: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let dot: CGFloat = 6
    private let stretch: CGFloat = 14
    private let hPad: CGFloat = 12
    @State private var trackWidth: CGFloat = 0
    @State private var lastTouched: Int?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Theme.controlAccent : Theme.muted.opacity(0.35))
                    .frame(width: index == current ? dot + stretch : dot, height: dot)
            }
        }
        .animation(reduceMotion ? nil : .spring(DeckSettle.spring), value: current)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { trackWidth = $0 }
        .padding(.horizontal, hPad)
        .frame(minHeight: 44)
        .background(Theme.card, in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 0.5))
        .contentShape(.capsule)
        // Tap or scrub: whichever page is under the finger becomes the active one, so a short drag
        // along the pill moves several cards.
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let target = PagerMath.page(atX: value.location.x - hPad, width: trackWidth, count: count)
                    guard target != lastTouched else { return }
                    lastTouched = target
                    onSelect(target)
                }
                .onEnded { _ in lastTouched = nil }
        )
        .sensoryFeedback(.selection, trigger: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Card")
        .accessibilityValue("\(current + 1) of \(count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onSelect(min(current + 1, count - 1))
            case .decrement: onSelect(max(current - 1, 0))
            @unknown default: break
            }
        }
    }
}
