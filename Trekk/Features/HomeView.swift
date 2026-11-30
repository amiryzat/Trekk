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
    @Query private var txModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Query private var budgetModels: [BudgetModel]
    @State private var form: HomeFormTarget?
    @State private var errorMessage: String?
    @State private var showingReviewInbox = false
    @State private var trendRange: TrendRange = .month
    /// Where the finger is on the trend chart; nil when not touching.
    @State private var trendSelection: Date?
    @State private var pagerProgress: CGFloat = 0
    /// Page the carousel is on; setting it scrolls the carousel, swiping updates it.
    @State private var page: Int? = 0

    private var transactions: [Transaction] { txModels.map(\.value) }
    private var confirmedTransactions: [Transaction] { transactions.filter { $0.status == .confirmed } }
    private var reviewItems: [Transaction] { transactions.filter { $0.status == .needsReview } }
    private var accounts: [Account] { accountModels.map(\.value).sorted { $0.name < $1.name } }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }
    private var monthTotals: MonthTotals { Ledger.totals(for: confirmedTransactions, inMonthOf: .now) }
    private var trend: [DailySpend] { Ledger.spendingTrend(for: confirmedTransactions, range: trendRange, containing: .now) }
    private var overallBudget: Budget? { budgetModels.map(\.value).first { $0.categoryID == nil } }

    private var totalBalanceSen: Int {
        accounts.reduce(0) { $0 + balance(for: $1) }
    }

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
                        cardCarousel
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
                }

                overview
                    .cardListRow()

                spendingTrend
                    .cardListRow()

                if !reviewItems.isEmpty { reviewSection }

                if confirmedTransactions.isEmpty && reviewItems.isEmpty {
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
            .themedScroll()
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
                    .glassEffect(.regular, in: .circle)
                    .overlay(Circle().strokeBorder(Theme.hairline))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Review inbox")

            Button(action: onProfile) {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.apricot, Theme.raised)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile")
        }
        .padding(.top, 8)
    }

    private var cardCarousel: some View {
        let month = Date.now.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).month(.wide).year())
        let totals = monthTotals
        let pageCount = accounts.count + 1
        return VStack(spacing: 14) {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    AccountCard(
                        title: "All Accounts",
                        subtitle: month,
                        icon: "wallet.bifold",
                        bloom: Theme.allAccountsBloom,
                        balance: totalBalanceSen,
                        spending: totals.spendingSen,
                        income: totals.incomeSen
                    )
                    .padding(.horizontal, 20)
                    .containerRelativeFrame(.horizontal)
                    .id(0)

                    ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                        let accountTransactions = confirmedTransactions.filter { $0.accountID == account.id }
                        let accountTotals = Ledger.totals(for: accountTransactions, inMonthOf: .now)
                        AccountCard(
                            title: account.name,
                            subtitle: account.provider.displayName,
                            icon: account.provider == .cash ? "banknote" : account.provider == .creditCard ? "creditcard.fill" : "building.columns",
                            bloom: Theme.providerBloom(account.provider),
                            balance: balance(for: account),
                            spending: accountTotals.spendingSen,
                            income: accountTotals.incomeSen
                        )
                        .padding(.horizontal, 20)
                        .containerRelativeFrame(.horizontal)
                        .id(index + 1)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $page)
            .scrollTargetBehavior(.paging)
            .scrollIndicators(.hidden)
            // Fractional page index follows the finger, so the indicator morphs while dragging.
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.containerSize.width > 0 ? geometry.contentOffset.x / geometry.containerSize.width : 0
            } action: { _, progress in
                pagerProgress = progress
            }
            .frame(height: 204)

            if pageCount > 1 {
                // One-way data flow: the pill only reads `pagerProgress` (from the scroll offset) and only
                // writes `page`, so a swipe and a pill drag cannot feed back into each other.
                PagerIndicator(count: pageCount, progress: pagerProgress) { target in
                    withAnimation(.spring(duration: 0.4, bounce: 0.15)) { page = target }
                }
            }
        }
        .padding(.vertical, 8)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }


    private var overview: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                MetricCard(
                    title: "Total Income",
                    amount: monthTotals.incomeSen,
                    symbol: "arrow.down",
                    color: Theme.apricot
                )
                MetricCard(
                    title: "Expenses",
                    amount: monthTotals.spendingSen,
                    symbol: "arrow.up",
                    color: Theme.burntOrange
                )
            }
            if let overallBudget {
                MetricCard(title: "Budget Remaining", amount: overallBudget.limitSen - monthTotals.spendingSen,
                           symbol: "gauge", color: Theme.income)
            }
        }
    }

    @ViewBuilder private var spendingTrend: some View {
        let points = trend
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
                Chart {
                    ForEach(points) { point in
                        AreaMark(
                            x: .value("Day", center(point.day)),
                            y: .value("Spent", point.amountSen)
                        )
                        .interpolationMethod(.monotone)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Theme.amber.opacity(0.34), Theme.amber.opacity(0.02)],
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
                                colors: [Theme.amber, Theme.apricot],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        .shadow(color: Theme.amber.opacity(0.45), radius: 6)
                    }
                    // While touching or dragging: a guide line and the snapped point. The readout is `trendReadout`.
                    if let picked = selectedTrendPoint(in: points) {
                        RuleMark(x: .value("Day", center(picked.day)))
                            .foregroundStyle(.white.opacity(0.28))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                        PointMark(x: .value("Day", center(picked.day)), y: .value("Spent", picked.amountSen))
                            .symbolSize(90)
                            .foregroundStyle(Theme.text)
                    }
                    // Marks "now"; also draws something when only one bucket exists.
                    if let last = points.last {
                        PointMark(x: .value("Day", center(last.day)), y: .value("Spent", last.amountSen))
                            .symbolSize(70)
                            .foregroundStyle(Theme.apricot)
                    }
                }
                .chartXSelection(value: $trendSelection)
                .onChange(of: trendRange) { _, _ in trendSelection = nil }
                .chartYScale(domain: .automatic(includesZero: true), range: .plotDimension(padding: 8))
                .chartXScale(domain: trendDomain, range: .plotDimension(padding: 8))
                .chartYAxis(.hidden)
                .chartXAxis {
                    AxisMarks(values: trendAxisDates) { _ in
                        AxisGridLine().foregroundStyle(.white.opacity(0.05))
                        AxisValueLabel(format: trendAxisFormat).foregroundStyle(Theme.muted)
                    }
                }
                .chartOverlay { proxy in trendReadout(proxy: proxy, points: points) }
                .frame(height: 190)
                .clipped()  // marks and labels fly across while the range changes; keep them in the chart
            }
        }
        .padding(20)
        .clipShape(.rect(cornerRadius: 24))  // ...and never outside the card
        .glassCard(tint: Theme.trendGradient)
    }

    private var trendRangeNoun: String {
        switch trendRange {
        case .week: "week"
        case .month: "month"
        case .year: "year"
        }
    }

    /// The data point nearest the finger, or nil when the user is not touching the chart.
    private func selectedTrendPoint(in points: [DailySpend]) -> DailySpend? {
        guard let touched = trendSelection else { return nil }
        return points.min { abs(center($0.day).timeIntervalSince(touched)) < abs(center($1.day).timeIntervalSince(touched)) }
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
        switch trendRange {
        case .week: .dateTime.weekday(.abbreviated)
        case .month: .dateTime.day()
        case .year: .dateTime.month(.abbreviated)
        }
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
                .shadow(color: .black.opacity(0.7), radius: 3)
                .frame(width: size.width, height: size.height, alignment: onRight ? .leading : .trailing)
                .position(x: plot.minX + rect.midX, y: plot.minY + rect.midY)
            }
        }
        .allowsHitTesting(false)
    }

    private var trendDomain: ClosedRange<Date> {
        let period = Ledger.period(for: trendRange, containing: .now)
        return (period?.start ?? .now)...(period?.end ?? .now)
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
                .buttonStyle(.plain)
                .accessibilityLabel("View history")
            }

            VStack(spacing: 0) {
                ForEach(recentTransactions) { transaction in
                    Button { form = HomeFormTarget(transaction: transaction) } label: {
                        TransactionRow(
                            transaction: transaction,
                            accounts: accounts,
                            categories: categories,
                            showDate: true,
                            grouped: true,
                            compact: true
                        )
                    }
                    .buttonStyle(.plain)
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

    private var reviewSection: some View {
        Section {
            ForEach(reviewItems) { transaction in
                Button { form = HomeFormTarget(transaction: transaction) } label: { reviewRow(transaction) }
                    .buttonStyle(.plain)
                    .cardListRow()
            }
            .onDelete { offsets in delete(offsets.map { reviewItems[$0] }) }
        } header: {
            HStack {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Theme.amber)
                Text("Needs Review").font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.amber)
                Spacer()
                Text("\(reviewItems.count)").font(Theme.font(.caption, weight: .bold))
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Theme.amberWash, in: .capsule)
                    .foregroundStyle(Theme.amber)
            }
            .textCase(nil)
            .cardAlignedHeader()
        }
    }

    private func reviewRow(_ transaction: Transaction) -> some View {
        let account = accounts.first { $0.id == transaction.accountID }?.name ?? "Unknown"
        let time = transaction.occurredAt?.formatted(
            Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: Ledger.timeZone))
        return CardRow(
            symbol: "exclamationmark.circle",
            highlighted: true,
            title: transaction.reviewReason ?? "Unrecognised notification",
            subtitle: [account, time].compactMap { $0 }.joined(separator: " · "))
    }

    private var greeting: String {
        switch Ledger.calendar.component(.hour, from: .now) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }

    private func balance(for account: Account) -> Int {
        (try? repository.balanceSen(for: account.id)) ?? account.startingBalanceSen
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
                    .background(color.opacity(0.14), in: .circle)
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

    var body: some View {
        HStack(spacing: 0) {
            ForEach(TrendRange.allCases, id: \.self) { range in
                Button {
                    withAnimation(.snappy) { selection = range }
                } label: {
                    Text(letter(range))
                        .font(Theme.font(.caption, weight: .bold))
                        .foregroundStyle(selection == range ? Theme.background : Theme.muted)
                        .frame(width: 36, height: 30)
                        .background {
                            if selection == range { Capsule().fill(Theme.amber) }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name(range))
                .accessibilityAddTraits(selection == range ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.white.opacity(0.06), in: .capsule)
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

/// Page dots in a pill. The active dot stretches into a capsule and hands over to the next one
/// in step with the scroll position (`progress` is the fractional page index).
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
    let progress: CGFloat
    let onSelect: (Int) -> Void

    private let dot: CGFloat = 6
    private let stretch: CGFloat = 14
    private let hPad: CGFloat = 12
    @State private var trackWidth: CGFloat = 0
    @State private var lastTouched: Int?

    private var current: Int { min(max(Int(progress.rounded()), 0), count - 1) }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                let t = max(0, 1 - abs(min(max(progress, 0), CGFloat(count - 1)) - CGFloat(index)))
                ZStack {
                    Capsule().fill(Theme.muted.opacity(0.35))
                    Capsule().fill(Theme.amber).opacity(t)
                }
                .frame(width: dot + stretch * t, height: dot)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { trackWidth = $0 }
        .padding(.horizontal, hPad)
        .padding(.vertical, 11)  // ~28pt tall touch target
        .background(.white.opacity(0.06), in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.softEdge, lineWidth: 0.5))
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
