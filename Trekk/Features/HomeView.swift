import Charts
import SwiftData
import SwiftUI

/// The accounts screen, with a card to open.
private struct AccountsTarget: Hashable {
    var card: UUID?
}

/// Reads the data and works out what Home shows, once for all its cards. A deletion makes SwiftData report three changes in a row,
/// of which one changes the page. The page is built again only for that one, or everything stands still while it should move.
struct HomeView: View {
    let repository: Repository
    let onProfile: () -> Void
    @Query private var txModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Query private var budgetModels: [BudgetModel]
    @Query private var subscriptionModels: [SubscriptionModel]
    @Query private var payLaterProfiles: [PayLaterAccountModel]
    @Query private var payLaterPurchases: [PayLaterPurchaseModel]
    @Query private var itemModels: [ItemModel]
    @Environment(\.tabRest) private var tabRest
    @State private var resting = Resting<HomeData>()

    var body: some View {
        HomePage(repository: repository, onProfile: onProfile, shown: resting.value(tabRest) { shown }).equatable()
    }

    private var shown: HomeData {
        let data = PayLaterSnapshot(accounts: accountModels, profiles: payLaterProfiles, purchases: payLaterPurchases, transactions: txModels.map(\.value))
        let confirmed = data.transactions.filter { $0.status == .confirmed }
        return HomeData(data: data, confirmed: confirmed,
                        recent: Array(confirmed.sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) }.prefix(5)),
                        categories: categoryModels.map(\.value).sorted { $0.name < $1.name },
                        budget: budgetModels.first { $0.categoryID == nil }?.value, subscriptions: subscriptionModels.map(\.value),
                        paybacks: PaybackLedger(itemModels, data.transactions))
    }
}

private struct HomeData: Equatable {
    let data: PayLaterSnapshot
    let confirmed: [Transaction]
    let recent: [Transaction]
    let categories: [Category]
    /// The one for everything.
    let budget: Budget?
    let subscriptions: [Subscription]
    let paybacks: PaybackLedger
}

private struct HomePage: View, @MainActor Equatable {
    let repository: Repository
    let onProfile: () -> Void
    let shown: HomeData
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editing: Transaction?
    @State private var errorMessage: String?
    @State private var showingReviewInbox = false
    @State private var showingBills = false
    @State private var showingPaybacks = false
    @Environment(PageOverTabs.self) private var page: PageOverTabs?
    @State private var accountsPage: AccountsTarget?
    @State private var sides = CardSides()
    @State private var trendRange: TrendRange = .week
    @State private var trendScrub = TrendScrub()
    @State private var trendMotion = TrendMotion()
    /// The chart draws itself and the amount rolls up once, when the card is first seen.
    @State private var trendIsDrawn = false

    static func == (old: HomePage, new: HomePage) -> Bool { old.repository === new.repository && old.shown == new.shown }

    var body: some View {
        NavigationStack {
            // Not a list: that gives a row its new height at once, and the whole page jumps when a payment comes or goes.
            ScrollView {
                VStack(spacing: 0) {
                    homeHeader(needsReview: shown.data.transactions.contains { $0.status == .needsReview })
                        .homeRow()

                    HStack {
                        Text("My Cards")
                            .font(Theme.font(.title2, weight: .semibold))
                            .foregroundStyle(Theme.text)
                        Spacer()
                        Button("See All") { accountsPage = AccountsTarget() }
                            .buttonStyle(.press)
                            .font(Theme.font(.subheadline, weight: .semibold))
                            .foregroundStyle(Theme.apricot)
                    }
                    .padding(EdgeInsets(top: 26, leading: 20, bottom: 6, trailing: 20))

                    accountDeck(shown.data)
                        .padding(.top, 5)

                    budgetLeft
                    billsCard
                        .homeRow()
                    paybacksCard
                        .homeRow()

                    spendingTrend(shown.confirmed)
                        .homeRow()

                    if shown.confirmed.isEmpty {
                        ContentUnavailableView(
                            shown.data.accounts.isEmpty ? "Add an account first" : "No transactions yet",
                            glyph: shown.data.accounts.isEmpty ? "building.columns" : "tray")
                        .homeRow()
                    }

                    if !shown.recent.isEmpty {
                        recentActivityCard
                            .homeRow()
                    }
                }
            }
            .themedScroll()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $accountsPage) { AccountsView(repository: repository, opened: $0.card) }
            .sheet(isPresented: $showingReviewInbox) {
                NavigationStack {
                    ReviewInboxView(repository: repository)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Done") { showingReviewInbox = false }
                            }
                        }
                }
                .environment(\.tabRest, nil)
            }
            .onChange(of: showingBills || showingPaybacks || showingReviewInbox || sides.editing != nil) { page?.homeHasSheet = $1 }
            .sheet(isPresented: $showingBills) {
                BillsAndDebtSheet(repository: repository).environment(\.tabRest, nil)
            }
            .sheet(isPresented: $showingPaybacks) { PaybacksSheet(repository: repository).environment(\.tabRest, nil) }
            .sheet(item: $sides.editing) { AccountQRSheet(repository: repository, accountID: $0.id) }
            .task(id: payLaterReminderKey(shown.data)) {
                PayLaterReminders.schedule(bills: shown.data.ledger.bills, profiles: shown.data.profiles, names: names(shown.data),
                                           now: .now)
            }
            .sheet(item: $editing) { transaction in
                if transaction.type?.isBalanceAdjustment == true {
                    BalanceAdjustmentDetailView(transaction: transaction, accounts: shown.data.accounts)
                } else {
                    TransactionFormView(repository: repository, accounts: shown.data.accounts, categories: shown.categories, editing: transaction)
                }
            }
            .alert("Error", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func homeHeader(needsReview: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting.uppercased())
                    .font(Theme.font(.caption, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(Theme.muted)
                HomeName()
            }
            Spacer()
            Button { showingReviewInbox = true } label: {
                TrekkGlyph(needsReview ? "bell.badge.fill" : "bell", size: 22)
                    .foregroundStyle(needsReview ? Theme.amber : Theme.text)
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

    private func accountDeck(_ data: PayLaterSnapshot) -> some View {
        let figures = AccountFigures.all(data, monthOf: .now)
        // Keep the stack: as the row's own root view, the deck follows the finger at only a third of the frames.
        return VStack(spacing: 0) {
            AccountCardDeck(cards: data.accounts.map { AccountCard($0, figures[$0.id], logoSize: 32) },
                            availableSen: AccountFigures.availableSen(data.accounts, figures), sides: sides) { accountsPage = AccountsTarget(card: $0) }
        }
        .environment(sides)
    }

    @ViewBuilder private var budgetLeft: some View {
        if let budget = shown.budget.map({ BudgetPlan.status(of: $0, on: .now, transactions: shown.confirmed) }), !budget.isRestDay {
            MetricCard(title: budget.period == .monthly ? "Budget Remaining" : "Budget Left \(budget.when.capitalized)", amount: budget.remainingSen,
                       symbol: "gauge", color: Theme.income, badgeFill: Theme.tint(Theme.income))
                .homeRow()
        }
    }

    private var billsCard: some View {
        let data = shown.data
        let bills = BillsOverview(month: .now, today: .now, subscriptions: shown.subscriptions, transactions: data.transactions,
                                  purchases: data.purchases, ledger: data.ledger)
        let next = data.ledger.nextBill()
        let overdue = next?.status(today: .now) == .overdue
        return linkCard("Bills & Debt", symbol: "calendar.badge.checkmark",
                        bills.leftSen > 0 ? "\(Money.format(bills.leftSen)) left to pay this month" : bills.paid.isEmpty ? "No bills this month" : "All paid this month",
                        next.map { "\(Money.format(data.ledger.outstandingSen)) owed · \(Money.format($0.remainingSen)) \(overdue ? "overdue" : "due \(PayLaterFormat.day($0.dueDate))")" },
                        warns: overdue) { showingBills = true }
            .accessibilityIdentifier("open-bills")
    }

    private var paybacksCard: some View {
        let ledger = shown.paybacks, open = ledger.open
        let sums = [(ledger.collectSen, "to collect"), (ledger.oweSen, "to pay")].filter { $0.0 > 0 }.map { "\(Money.format($0.0)) \($0.1)" }
        return linkCard("Paybacks", symbol: "person.2", sums.isEmpty ? "All settled" : sums.joined(separator: " · "),
                        open.isEmpty ? nil : open.prefix(2).map(\.name).joined(separator: ", ") + (open.count > 2 ? " and \(open.count - 2) more" : "")) { showingPaybacks = true }
            .accessibilityIdentifier("open-paybacks")
    }

    private func linkCard(_ title: String, symbol: String, _ first: String, _ second: String?, warns: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconBadge(symbol: symbol, highlighted: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(Theme.font(.headline, weight: .semibold))
                        .foregroundStyle(Theme.text)
                    Text(first)
                        .font(Theme.font(.caption))
                        .foregroundStyle(Theme.muted)
                    if let second {
                        Text(second)
                            .font(Theme.font(.caption))
                            .foregroundStyle(warns ? Theme.warning : Theme.muted)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                TrekkGlyph("chevron.right")
                    .font(Theme.font(.caption, weight: .semibold))
                    .foregroundStyle(Theme.apricot)
                    .accessibilityHidden(true)
            }
            .padding(14)
            .card(radius: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
    }

    private func payLaterReminderKey(_ data: PayLaterSnapshot) -> String {
        PayLaterReminders.key(bills: data.ledger.bills, profiles: data.profiles, names: names(data))
    }

    private func names(_ data: PayLaterSnapshot) -> [UUID: String] { Dictionary(data.accounts.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }) }

    private func spendingTrend(_ confirmed: [Transaction]) -> some View {
        let points = Ledger.spendingTrend(for: confirmed, range: trendRange, containing: .now), amounts = points.map(\.amountSen)
        let light = colorScheme == .light
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Spent this \(trendRangeNoun)")
                        .font(Theme.font(.subheadline))
                        .foregroundStyle(Theme.muted)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    TrendRangePicker(selection: $trendRange)
                }
                RollingText(Money.format(trendIsDrawn ? amounts.reduce(0, +) : 0), font: Theme.font(.largeTitle, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.5)
                trendChange(confirmed)
            }
            .padding(.horizontal, 20)

            Chart {
                // Not to be seen: they keep the scale, the touch and VoiceOver. `TrendCurve` draws the line.
                ForEach(points) { LineMark(x: .value("Day", center($0.day)), y: .value("Spent", $0.amountSen)).opacity(0) }
            }
            .chartXSelection(value: Binding { trendScrub.date } set: { trendScrub.date = $0 })
            .onChange(of: trendRange) { _, _ in trendScrub.date = nil }
            // Room for the glow, and for half a label at each end.
            .chartYScale(domain: min(amounts.min() ?? 0, 0)...max(amounts.max() ?? 0, 1), range: .plotDimension(padding: 14))
            .chartXScale(domain: trendDomain, range: .plotDimension(padding: trendRange == .week ? 34 : 22))
            .chartYAxis(.hidden)
            .chartXAxis(.hidden)
            // The old labels are gone before the new ones can be read, each in its own place.
            .chartBackground { proxy in ZStack { trendGrid(proxy: proxy, dates: trendAxisDates).id(trendRange).transition(.swap) } }
            .chartOverlay { proxy in
                TrendDrawing(scrub: trendScrub, motion: trendMotion, proxy: proxy, points: points.map { (center($0.day), $0) }, range: trendRange, drawn: trendIsDrawn ? 1 : 0)
            }
            .padding(.bottom, 20)
            .frame(height: 200)
            .clipped()
            .onScrollVisibilityChange(threshold: 0.4) { isSeen in
                guard isSeen, !trendIsDrawn else { return }
                Task {
                    // Work at the start of the app would swallow the movement.
                    try? await Task.sleep(for: .seconds(reduceMotion ? 0 : ChartDrawing.wait))
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: ChartDrawing.time)) { trendIsDrawn = true }
                }
            }
        }
        .padding(.vertical, 20)
        .clipShape(.rect(cornerRadius: 24))  // ...and never outside the card
        .card(radius: 24)
    }

    /// Against the same days of the period before, as in Statistics. It keeps its room when there is nothing to compare with.
    private func trendChange(_ confirmed: [Transaction]) -> some View {
        let kind: ReportPeriod.Kind = switch trendRange { case .week: .week; case .month: .month; case .year: .year }
        let compared = ReportPeriod(kind, containing: .now).comparison(today: .now)
        func spent(_ period: ReportPeriod) -> Int { confirmed.reduce(0) { period.contains($1.occurredAt) ? $0 + $1.spendingSen : $0 } }
        let now = spent(compared.now), before = spent(compared.before)
        let percent = Report.percent(now, before)
        let color = percent == "0%" ? Theme.muted : now < before ? Theme.income : Theme.warning
        return RollingText("\(percent ?? "0%") vs last \(trendRangeNoun)", font: Theme.font(.caption, weight: .semibold), color: color)
            .lineLimit(1)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Theme.tint(color), in: .capsule)
            .opacity(percent != nil && trendIsDrawn ? 1 : 0)
            .accessibilityHidden(percent == nil)
    }

    private var trendRangeNoun: String {
        switch trendRange {
        case .week: "week"
        case .month: "month"
        case .year: "year"
        }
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

    /// A dashed line for each label. Behind the chart and not masked with it, so the grid is there before the line is drawn.
    private func trendGrid(proxy: ChartProxy, dates: [Date]) -> some View {
        GeometryReader { geometry in
            if let frame = proxy.plotFrame {
                let plot = geometry[frame]
                ForEach(dates, id: \.self) { date in
                    if let x = proxy.position(forX: date) {
                        Path { $0.move(to: .zero); $0.addLine(to: CGPoint(x: 0, y: plot.height)) }
                            .stroke(Theme.gridline, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                            .offset(x: plot.minX + x, y: plot.minY)
                            .accessibilityHidden(true)
                        Text(date.formatted(trendAxisFormat))
                            .font(Theme.font(.caption2))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(width: 32)
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)  // larger, "Mon" is cut off in its place
                            .position(x: plot.minX + x, y: plot.maxY + 10)
                    }
                }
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

    private var recentActivityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent Activity")
                    .font(Theme.font(.title3, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button { page?.transactions = .dates(.thisMonth) } label: {
                    HStack(spacing: 4) {
                        Text("View")
                        TrekkGlyph("chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .font(Theme.font(.subheadline, weight: .semibold))
                    .foregroundStyle(Theme.apricot)
                }
                .buttonStyle(.press)
                .accessibilityLabel("View history")
            }

            VStack(spacing: 0.5) { // Match the space occupied by dividers in Transactions.
                ForEach(shown.recent) { transaction in
                    HoldRow { editing = transaction } label: {
                        TransactionRow(
                            transaction: transaction,
                            accounts: shown.data.accounts,
                            categories: shown.categories,
                            showDate: true,
                            grouped: true,
                            compact: true,
                            smallText: true
                        )
                    } menu: {
                        Button("Delete", glyph: "trash", role: .destructive) { delete([transaction]) }
                    }
                    .swipeToDelete(inCard: true) { delete([transaction]) }
                }
            }
        }
        .padding(20)
        .rowsCard(edge: 20)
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

private extension View {
    func homeRow() -> some View { padding(.horizontal, 20).padding(.vertical, 5) }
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
                TrekkGlyph(symbol)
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

/// Where the finger is on the trend chart. Only the line may observe it, so a moving finger doesn't rebuild Home and its
/// sums. `date` isn't observed at all, because the chart's binding reads it in Home's body.
/// Touches only say where the line has to go. It is drawn once for every frame of the screen, until everything rests.
@Observable @MainActor private final class TrendScrub: NSObject {
    /// Nil when nothing touches the chart.
    @ObservationIgnored var date: Date? {
        didSet {
            guard date != oldValue else { return }
            if isOn != (date != nil) { isOn = date != nil }
            guard let place = date?.timeIntervalSinceReferenceDate else { return }
            if oldValue == nil {
                follow = TrendFollow(at: place)  // the finger lands: the line is there at once
            } else {
                follow.move(to: place, at: CACurrentMediaTime())
                draw(until: follow.start + TrendFollow.duration)
            }
        }
    }
    private(set) var isOn = false
    /// Where the line is, as a date in seconds. It stays there while it fades out.
    @ObservationIgnored private(set) var follow = TrendFollow(at: 0)
    /// When the frame that is being drawn will be on the screen.
    private(set) var frame: TimeInterval = 0
    @ObservationIgnored private var restsAt: TimeInterval = 0
    @ObservationIgnored private var link: CADisplayLink?

    /// Not a `TimelineView`: its date jumps by half a frame when something else changes too, and it can't ask for 120 Hz.
    func draw(until time: TimeInterval) {
        restsAt = max(restsAt, time)
        guard link == nil else { return }
        link = CADisplayLink(target: self, selector: #selector(next))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link?.add(to: .main, forMode: .common)
    }

    @objc private func next(_ link: CADisplayLink) {
        frame = link.targetTimestamp
        if frame >= restsAt {
            link.invalidate()
            self.link = nil
        }
    }
}

/// The line of the trend and, while a finger touches it, the line under the finger with the day it is nearest to.
private struct TrendDrawing: View {
    let scrub: TrendScrub
    let motion: TrendMotion
    let proxy: ChartProxy
    /// The middle of each day (W, M) or month (Y), and what was spent.
    let points: [(middle: Date, spend: DailySpend)]
    let range: TrendRange
    /// 0 before the card was seen, 1 once the chart has drawn itself.
    let drawn: Double

    var body: some View {
        GeometryReader { geometry in
            if let frame = proxy.plotFrame {
                let spots = points.compactMap { point in
                    proxy.position(forX: point.middle).flatMap { x in proxy.position(forY: point.spend.amountSen).map { CGPoint(x: x, y: $0) } }
                }
                if spots.count == points.count, !spots.isEmpty {
                    let plot = geometry[frame]
                    let curve = TrendGeometry.curve(through: spots)
                    let texts = points.map { (day: dayText($0.spend.day), amount: Money.format($0.spend.amountSen)) }
                    TrendCurve(drawn: drawn, motion: motion, shown: TrendMotion.Shown(range: range, amounts: points.map(\.spend.amountSen)),
                               line: TrendMotion.Line(points: TrendGeometry.curve(through: spots, step: 1), zero: proxy.position(forY: 0) ?? plot.height), plot: plot)
                    TrendScrubLine(scrub: scrub, proxy: proxy, plot: plot.size, spots: spots, curve: curve,
                                   texts: texts, box: box(for: texts, in: plot.size))
                        .offset(x: plot.minX, y: plot.minY)
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func dayText(_ day: Date) -> String {
        let style = Date.FormatStyle(timeZone: Ledger.timeZone)
        return day.formatted(range == .year ? style.month(.wide).year() : style.weekday(.abbreviated).day().month(.abbreviated))
    }

    /// One size for every day, so the readout doesn't shift when its text changes.
    private func box(for texts: [(day: String, amount: String)], in plot: CGSize) -> CGSize {
        let small = UIFont.preferredFont(forTextStyle: .caption1), large = UIFont.preferredFont(forTextStyle: .subheadline)
        func width(_ text: String, _ font: UIFont, _ weight: UIFont.Weight) -> CGFloat {
            (text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: font.pointSize, weight: weight)]).width
        }
        let widest = texts.map { max(width($0.day, small, .medium), width($0.amount, large, .semibold)) }.max() ?? 0
        return CGSize(width: min(ceil(widest) + 2, plot.width * 0.45), height: ceil(small.lineHeight + large.lineHeight) + 2)
    }
}

/// The line on its way to another range or to changed payments. It starts from what is on the screen, also in the middle of
/// a change. The rules are `TrendGeometry.between`, the same as on Android.
@MainActor private final class TrendMotion {
    struct Shown: Equatable { var range: TrendRange, amounts: [Int] }
    /// `alpha` is how much of it can be seen beside its dot. A single day has only the dot, or its line would be a post under it.
    struct Line { var points: [CGPoint], zero: CGFloat, alpha = 1.0 }

    let clock = FrameClock()
    private var shown: Shown?
    private var from: Line?
    private var asked: Date?
    private var start: Date?
    private var last: Line?

    func line(_ shown: Shown, _ goal: Line, still: Bool) -> Line {
        let now = clock.frame
        if shown != self.shown {
            from = still ? nil : last
            (asked, start) = (nil, nil)  // so this frame still shows the old line
            self.shown = shown
        }
        var line = goal
        let alpha = goal.points.count > 1 ? 1.0 : 0
        line.alpha = alpha
        // From the first frame after the page has changed: what that takes would use up the movement.
        if let asked, start == nil, now != asked { start = now; clock.run(until: now + ChartDrawing.change) }
        if let from {
            let at = start.map { min(max(now.timeIntervalSince($0) / ChartDrawing.change, 0), 1) } ?? 0, ends = ChartDrawing.point(0, at: at)
            line.points = TrendGeometry.between(from.points, goal.points, at: at, fromZero: from.zero, toZero: goal.zero)
            line.zero = from.zero + (goal.zero - from.zero) * ends
            line.alpha = from.alpha + (alpha - from.alpha) * ends
            if at == 1 { self.from = nil }
        }
        last = line
        return line
    }

    func run() {
        guard from != nil else { return }
        asked = clock.frame
        clock.run(until: .now + 2 * ChartDrawing.change)
    }
}

/// Only this is drawn again while the line moves.
private struct TrendCurve: View, @MainActor Animatable {
    var drawn: Double
    let motion: TrendMotion
    let shown: TrendMotion.Shown
    let line: TrendMotion.Line
    let plot: CGRect
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var animatableData: Double { get { drawn } set { drawn = newValue } }

    var body: some View {
        let now = motion.line(shown, line, still: reduceMotion || drawn == 0), light = colorScheme == .light
        Canvas { context, size in
            guard let first = now.points.first, let end = now.points.last else { return }
            // From left to right when the card is first seen.
            if drawn < 1 { context.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * drawn, height: size.height))) }
            context.translateBy(x: plot.minX, y: plot.minY)
            let path = Path { $0.addLines(now.points) }
            let area = Path { area in
                area.addPath(path)
                area.addLine(to: CGPoint(x: end.x, y: now.zero))
                area.addLine(to: CGPoint(x: first.x, y: now.zero))
                area.closeSubpath()
            }
            let ys = line.points.map(\.y) + [line.zero]
            let fill = light ? [Theme.lightTrendFill.opacity(0.14), Theme.lightTrendFill.opacity(0)] : [Theme.amber.opacity(0.34), Theme.amber.opacity(0.02)]
            let ink = light ? [Theme.lightTrendStroke, Theme.lightTrendStroke] : [Theme.amber, Theme.apricot]
            var trend = context
            trend.opacity = now.alpha
            trend.fill(area, with: .linearGradient(Gradient(colors: fill), startPoint: CGPoint(x: 0, y: ys.min() ?? 0), endPoint: CGPoint(x: 0, y: ys.max() ?? 0)))
            if !light { trend.addFilter(.shadow(color: Theme.amber.opacity(0.45), radius: 6)) }
            trend.stroke(path, with: .linearGradient(Gradient(colors: ink), startPoint: CGPoint(x: first.x, y: 0), endPoint: CGPoint(x: max(end.x, first.x + 1), y: 0)),
                         style: StrokeStyle(lineWidth: light ? 3 : 4, lineCap: .round, lineJoin: .round))
            let dot = ChartDrawing.dot(at: drawn)
            for (radius, color) in [(7.8, Theme.card), (5, ink[1])] {
                context.fill(Path(ellipseIn: CGRect(x: end.x - radius * dot, y: end.y - radius * dot, width: 2 * radius * dot, height: 2 * radius * dot)), with: .color(color))
            }
        }
        .accessibilityHidden(true)
        .onChange(of: shown) { motion.run() }
    }
}

/// All that is drawn again when the finger moves.
private struct TrendScrubLine: View {
    let scrub: TrendScrub
    let proxy: ChartProxy
    let plot: CGSize
    let spots: [CGPoint]
    let curve: [CGPoint]
    let texts: [(day: String, amount: String)]
    let box: CGSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The text's place, measured from the line, so it moves with the finger and springs only when it has to make room.
    @State private var place: (x: DeckSettle, y: DeckSettle)?

    /// Line, dot and text are worked out from the same moment. Views only move in whole pixels, so the line and the dot
    /// are drawn and the text is moved by a transform.
    var body: some View {
        let isOn = scrub.isOn, now = Date(timeIntervalSinceReferenceDate: scrub.frame)
        let date = reduceMotion ? scrub.follow.target : scrub.follow.position(at: scrub.frame)
        // Days still to come have nothing to show.
        let x = min(max(proxy.position(forX: Date(timeIntervalSinceReferenceDate: date)) ?? 0, spots[0].x), spots[spots.count - 1].x)
        let y = TrendGeometry.height(of: curve, at: x)
        let day = spots.indices.min { abs(spots[$0].x - x) < abs(spots[$1].x - x) } ?? 0
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                context.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height)), with: .color(Theme.chartGuide))
                context.fill(Path(ellipseIn: CGRect(x: x - 5.5, y: y - 5.5, width: 11, height: 11)), with: .color(Theme.text))
            }
            if let place {
                let beside = CGPoint(x: place.x.position(at: now), y: place.y.position(at: now))
                text(texts[day], beside: beside.x)
                    .transformEffect(CGAffineTransform(translationX: x + beside.x, y: beside.y))
            }
        }
        .frame(width: plot.width, height: plot.height, alignment: .topLeading)
        .animation(.easeOut(duration: 0.18)) { $0.opacity(isOn ? 1 : 0) }
        .accessibilityHidden(!isOn)
        .onChange(of: isOn ? x : nil) { before, _ in
            guard isOn else { return }
            guard before != nil, let place else { return move(to: follow(nil, x, y), at: now, springs: false) }
            let old = CGPoint(x: place.x.to, y: place.y.to), next = follow(old, x, y)
            if next != old { move(to: next, at: now, springs: !reduceMotion) }
        }
        .sensoryFeedback(.selection, trigger: isOn ? day : nil) { $0 != nil && $1 != nil }
    }

    private func follow(_ place: CGPoint?, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
        TrendGeometry.follow(place, size: box, plot: plot, scrub: CGPoint(x: x, y: y), curve: curve)
    }

    private func move(to next: CGPoint, at now: Date, springs: Bool) {
        func settle(_ old: DeckSettle?, _ to: CGFloat) -> DeckSettle {
            guard springs, let old else { return DeckSettle(from: to, to: to, speed: 0, start: now) }
            return DeckSettle(from: old.position(at: now), to: to, speed: old.speed(at: now), start: now)
        }
        place = (settle(place?.x, next.x), settle(place?.y, next.y))
        if springs { scrub.draw(until: scrub.frame + DeckSettle.duration) }
    }

    /// `beside` is where the text is, seen from the line: its rows line up on the side of the line, also on the way across.
    private func text(_ text: (day: String, amount: String), beside: CGFloat) -> some View {
        let across = min(max((12 - beside) / (24 + box.width), 0), 1)
        return VStack(alignment: .leading, spacing: 2) {
            Group {
                Text(text.day).font(Theme.font(.caption, weight: .medium)).foregroundStyle(Theme.muted)
                Text(text.amount).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
            }
            .alignmentGuide(.leading) { ($0.width - box.width) * across }
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .frame(width: box.width, height: box.height, alignment: .leading)
        .shadow(color: Theme.chartReadoutShadow, radius: 3)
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
                    word(range).foregroundStyle(Theme.muted).contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityLabel(name(range))
                .accessibilityAddTraits(selection == range ? .isSelected : [])
            }
        }
        .overlay {
            SlidingChoice(index: TrendRange.allCases.firstIndex(of: selection), count: TrendRange.allCases.count) {
                HStack(spacing: 0) { ForEach(TrendRange.allCases, id: \.self) { word($0) } }
            }
        }
        .padding(3)
        .background(Theme.card, in: .capsule)
        .overlay(Capsule().strokeBorder(Theme.hairline))
    }

    private func word(_ range: TrendRange) -> some View {
        Text(letter(range)).font(Theme.font(.caption, weight: .bold)).frame(width: 36, height: 30)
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
    let availableSen: Int
    let sides: CardSides
    /// The card that was tapped, or nil for the page after the last one.
    let onOpen: (UUID?) -> Void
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

    /// The accounts and "Manage cards".
    private var count: Int { cards.count + 1 }
    private var depth: Int { min(count - 1, 2) }
    /// The cards that peek out behind the front one: fewer on the last pages.
    private var exposed: Int { min(count - 1 - page, depth) }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let travel = geometry.size.width - AccountCardStack.inset
                // Worked out for every frame instead of with `withAnimation`: a finger can then catch the cards exactly
                // where they are, and other changes in the same moment can't cancel the spring.
                TimelineView(.animation(paused: settling == nil)) { context in
                    AccountCardStack(cards: cards, availableSen: availableSen, page: page, travel: travel, atEdge: atEdge, tilts: !reduceMotion,
                                     position: settling?.position(at: context.date) ?? position, onOpen: open)
                }
                .environment(\.cardIsDragged, isHorizontalDrag != nil)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(Color.clear.contentShape(Rectangle()))
                .simultaneousGesture(swipe(travel: travel))
                .overlay(alignment: .trailing) {
                    if exposed > 0 {
                        Button { if canSwipe(1) { move(to: page + 1) } } label: {
                            Color.clear
                                .frame(width: CGFloat(exposed) * AccountCardStack.peek, height: AccountCard.height - AccountCardStack.peek)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .padding(.trailing, AccountCardStack.inset + CGFloat(depth - exposed) * AccountCardStack.peek)
                        .accessibilityLabel("Next account card")
                    }
                }
                .clipped() // The full row reaches the screen edges, beyond the deck's resting inset.
            }
            .frame(height: AccountCard.height)

            if count > 1 {
                PagerIndicator(count: count, current: page) { move(to: $0) }
            } else {
                Spacer().frame(height: 20)
            }
        }
        .task(id: settling?.start) {
            guard let start = settling?.start, (try? await Task.sleep(for: .seconds(DeckSettle.duration))) != nil else { return }
            if settling?.start == start { settling = nil } // A tap may just have started the next one.
        }
        .task(id: page) {
            // A card that shows its QR turns back once it has left.
            guard let turned = sides.turned, (try? await Task.sleep(for: .seconds(0.5))) != nil else { return }
            if sides.turned == turned, front != turned { sides.turned = nil }
        }
        .onChange(of: cards.count) { jump(to: 0) }
        .onChange(of: dragging) {
            guard !dragging else { return }
            isHorizontalDrag = nil
            if settling == nil, position != CGFloat(page) { move(to: page) } // The system took the gesture away.
        }
    }

    private func canSwipe(_ direction: Int) -> Bool {
        (0..<count).contains(page + direction)
    }

    private func open() {
        // The card moves with the finger, so a short drag ends as a tap on it too.
        guard isHorizontalDrag == nil, !sides.turnsBack(front) else { return }
        onOpen(front)
    }

    private var front: UUID? { cards.indices.contains(page) ? cards[page].id : nil }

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
    let availableSen: Int
    let page: Int
    let travel: CGFloat
    let atEdge: Bool
    let tilts: Bool
    let position: CGFloat
    let onOpen: () -> Void

    var body: some View {
        let count = cards.count + 1
        let depth = min(count - 1, 2)
        let width = max(1, travel - Self.inset - CGFloat(depth) * Self.peek)
        // At the edge the stack keeps its shape and moves as a whole.
        let front = atEdge ? CGFloat(page) : position
        let shift = atEdge ? (CGFloat(page) - position) * travel : 0
        ZStack(alignment: .leading) {
            // All of them, also those that don't show: building one while the deck moves takes longer than a frame may.
            ForEach(0..<count, id: \.self) { slot in
                let distance = CGFloat(slot) - front
                let layer = min(max(distance, 0), CGFloat(depth + 1))
                card(at: slot)
                    .frame(width: width)
                    .onTapGesture(perform: onOpen)
                    .scaleEffect(x: 1, y: 1 - layer * Self.peek / AccountCard.height)
                    .rotationEffect(.degrees(tilts ? Double(min(distance, 0)) * 2.5 : 0))
                    .offset(x: Self.inset + (distance < 0 ? distance * travel : layer * Self.peek) + shift)
                    .opacity(distance <= -1 ? 0 : min(1, max(0, CGFloat(depth + 1) - distance)))
                    .zIndex(-Double(slot))
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, onOpen)
                    .accessibilityIdentifier("active-account-card", isEnabled: slot == page)
                    .accessibilityHidden(slot != page)
            }
        }
    }

    @ViewBuilder private func card(at index: Int) -> some View {
        if index < cards.count { cards[index] } else { ManageCard(availableSen: availableSen) }
    }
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
    var spring = DeckSettle.spring

    /// The speed relative to the distance, as `Spring` wants it.
    var velocity: CGFloat { abs(to - from) > 0.001 ? speed / (to - from) : 0 }

    func position(at date: Date) -> CGFloat {
        let time = max(0, date.timeIntervalSince(start))
        guard time < Self.duration else { return to }
        return from + (to - from) * spring.value(target: 1, initialVelocity: velocity, time: time)
    }

    func speed(at date: Date) -> CGFloat {
        let time = max(0, date.timeIntervalSince(start))
        guard time < Self.duration else { return 0 }
        return (to - from) * spring.velocity(target: 1, initialVelocity: velocity, time: time)
    }

    /// How far the stack gives when it is pulled where there is no card, and the pull that belongs to such a give.
    static func give(for pulled: CGFloat) -> CGFloat { 0.35 * pulled / (1 + abs(pulled)) }
    static func pull(for give: CGFloat) -> CGFloat {
        let give = min(0.3, max(-0.3, give))
        return give / (0.35 - abs(give))
    }

    /// Whether a pull with no card on that side moves the whole stack. Not when the finger caught a card that was still
    /// on its way from there.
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
    static let dot: CGFloat = 6
    static let gap: CGFloat = 7
    /// How much wider the dot of the current page is.
    static let stretch: CGFloat = 12

    /// Page under a touch at `x` from the start of the first dot. Each dot owns half of the gaps beside it.
    static func page(atX x: CGFloat, current: Int, count: Int) -> Int {
        let pitch = dot + gap
        // Without the extra width of the current dot, every page is as wide as the others.
        let extra = current < count - 1 ? min(max(x - CGFloat(current) * pitch, 0), stretch) : 0
        return page(atX: x - extra + gap / 2, width: pitch * CGFloat(count), count: count)
    }

    /// Page under a touch at `x` on a track `width` wide that is split evenly between `count` pages.
    static func page(atX x: CGFloat, width: CGFloat, count: Int) -> Int {
        guard count > 0, width > 0 else { return 0 }
        let fraction = min(max(x / width, 0), 0.999_999)
        return Int(fraction * CGFloat(count))
    }
}

/// A dot for every account and a plus for "Manage cards".
private struct PagerIndicator: View {
    let count: Int
    let current: Int
    let onSelect: (Int) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let hPad: CGFloat = 14
    @State private var lastTouched: Int?

    var body: some View {
        HStack(spacing: PagerMath.gap) {
            ForEach(0..<count - 1, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Theme.text : Theme.inactive)
                    .frame(width: PagerMath.dot + (index == current ? PagerMath.stretch : 0), height: PagerMath.dot)
            }
            Image(systemName: "plus.circle")
                .resizable()
                .frame(width: 13, height: 13)
                .symbolRenderingMode(.palette)
                .foregroundStyle(current == count - 1 ? Theme.text : Theme.muted, current == count - 1 ? Theme.text : Theme.inactive)
        }
        .animation(reduceMotion ? nil : .spring(DeckSettle.spring), value: current)
        .padding(.horizontal, hPad)
        .frame(height: 44)
        .contentShape(.rect)
        // Tap or scrub: whichever page is under the finger becomes the active one, so a short drag
        // along the dots moves several cards.
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let target = PagerMath.page(atX: value.location.x - hPad, current: current, count: count)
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

/// The user's name, or "Home" while nobody is known. By itself, so a login that changes doesn't rebuild Home.
private struct HomeName: View {
    @Query private var profiles: [ProfileModel]

    var body: some View {
        let engine = SyncEngine.shared
        Text(DisplayName.of(username: profiles.first?.username, account: engine.name, email: engine.email) ?? "Home")
            .font(Theme.font(.title2, weight: .semibold))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
    }
}
