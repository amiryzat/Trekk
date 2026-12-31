import Charts
import SwiftData
import SwiftUI

/// The figures of a filter: what Statistics and the pages behind its cards show.
struct Statistics {
    let report: Report
    let balance: BalanceHistory
    let activity: SpendingActivity?
    let transactions: [Transaction]
    let accounts: [Account]
    let categories: [Category]
    /// The day of the last payment, with or without the filter.
    let latest: Date

    init(_ filter: TransactionFilter, transactions: [Transaction], accounts: [Account], categories: [Category], now: Date = .now, showsActivity: Bool = false) {
        let found = filter.removing(.dates).apply(to: transactions, accounts: accounts, categories: categories, now: now)
        let known = filter.without(missingFrom: accounts, categories)
        report = Report(filter.reportPeriod(found, at: now), transactions: found, accounts: accounts, categories: categories, today: now)
        activity = showsActivity ? SpendingActivity(report: report, all: transactions, now: now) : nil
        balance = BalanceHistory(accounts: BalanceHistory.accounts(accounts, chosen: known.accountIDs), transactions: transactions,
                                 days: report.bars.map(\.day), end: report.period.end, now: now)
        self.transactions = transactions
        self.accounts = accounts
        self.categories = categories
        latest = transactions.compactMap { $0.status == .confirmed ? $0.occurredAt : nil }.max() ?? now
    }
}

private struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

/// The Statistics tab: a card for each figure, with its page behind it.
struct StatisticsView: View {
    let repository: Repository
    @Environment(PageOverTabs.self) private var page: PageOverTabs?
    @State private var filter = TransactionFilter.dates(.thisMonth)
    @State private var file: SharedFile?
    @Namespace private var cards
    @State private var filterIdentity = UUID()
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            StatisticsPage(repository: repository, title: "Statistics", filter: $filter, showsActivity: true) { figures, _ in
                ForEach(StatisticsKind.allCases, id: \.self) { kind in
                    // The card opens into its page, and the page goes back into the card.
                    NavigationLink {
                        StatisticsDetail(repository: repository, kind: kind, filter: $filter)
                            .navigationTransition(.zoom(sourceID: kind, in: cards))
                    } label: {
                        StatisticsCard(kind: kind, figures: figures)
                            .matchedTransitionSource(id: kind, in: cards) { $0.background(Theme.card).clipShape(.rect(cornerRadius: 20)) }
                    }
                    .buttonStyle(.press)
                }
                if figures.report.bars.count > 1, figures.report.bars.contains(where: { $0.amountSen != 0 }) {
                    ReportBars(report: figures.report, categories: figures.categories).id(figures.report.period)
                }
                if let activity = figures.activity {
                    SpendingActivityCard(activity: activity, filter: activityFilter(figures)) { day in
                        page?.transactions = filter.withDates(of: TransactionFilter(from: day, to: day))
                    }
                }
            } share: { type, figures in share(type, figures) }
            .themedScroll()
        }
        .sheet(item: $file) { ShareSheet(items: [$0.url]).presentationDetents([.medium, .large]) }
        .alert("Couldn't export", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func activityFilter(_ figures: Statistics) -> TransactionFilter {
        var applied = filter.without(missingFrom: figures.accounts, figures.categories).removing(.sort).removing(.dates)
        let span = filter.span()
        applied.id = filterIdentity
        applied.name = ""
        applied.query = applied.search.isEmpty ? nil : applied.search
        applied.from = span?.start
        applied.to = span?.lastDay
        return applied
    }

    private func share(_ type: String, _ figures: Statistics) {
        do {
            // One export at a time: the last one is removed first.
            let report = figures.report, folder = FileManager.default.temporaryDirectory.appending(path: "Reports")
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "\(report.fileName).\(type)")
            let content = type == "pdf" ? ReportPDF.data(report)
                : Data(try WalletCSV.export(report.rows, accounts: figures.accounts, categories: figures.categories).utf8)
            try content.write(to: url, options: .completeFileProtection)
            file = SharedFile(url: url)
        } catch { errorMessage = (error as? CSVImportError)?.errorDescription ?? "Could not export the file. Please try again." }
    }
}

/// What the tab and the pages behind it have in common: the figures, what is filtered, and the panel at the bottom.
private struct StatisticsPage<Content: View>: View {
    let repository: Repository
    let title: String
    @Binding var filter: TransactionFilter
    var showsActivity = false
    @ViewBuilder let content: (Statistics, _ edit: @escaping (Transaction) -> Void) -> Content
    var share: ((String, Statistics) -> Void)?

    @Payments private var payments
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var editing: Transaction?
    @Environment(\.tabRest) private var tabRest
    @State private var resting = Resting<Statistics>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let figures = resting.value(tabRest) {
            Statistics(filter, transactions: payments, accounts: accountModels.map(\.value).inOrder,
                       categories: categoryModels.map(\.value).sorted { $0.name < $1.name }, showsActivity: showsActivity)
        }
        let accounts = figures.accounts, categories = figures.categories
        let parts = filter.without(missingFrom: accounts, categories).parts(accounts: accounts, categories: categories).filter { $0.part != .dates && $0.part != .sort }
        ScrollView {
            VStack(spacing: 10) {
                if !parts.isEmpty {
                    ActiveFilters(filter: $filter, parts: parts, motion: reduceMotion ? .easeOut(duration: 0.15) : .snappy)
                        .padding(.horizontal, -20)
                        .transition(.opacity)
                }
                content(figures) { editing = $0 }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .periodPanel(repository: repository, filter: $filter, accounts: accounts, categories: categories, count: figures.report.rows.count, latest: figures.latest)
        .navigationTitle(title)
        .toolbar {
            if let share {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("CSV File", glyph: "tablecells") { share("csv", figures) }
                        Button("PDF Summary", glyph: "doc.richtext") { share("pdf", figures) }
                    } label: { Label("Share", glyph: "square.and.arrow.up") }
                    .disabled(figures.report.rows.isEmpty)
                }
            }
        }
        .sheet(item: $editing) { TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: $0) }
    }
}

enum StatisticsKind: String, CaseIterable {
    case balance = "Balance", spending = "Spending", income = "Income", cashFlow = "Cash Flow"
}

// MARK: Cards

private struct StatisticsCard: View {
    let kind: StatisticsKind
    let figures: Statistics
    @AppStorage(HideBalancesButton.key, store: .standard) private var hidden = false

    var body: some View {
        let report = figures.report
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text(kind.rawValue.uppercased())
                    .font(Theme.font(.caption2, weight: .semibold)).tracking(0.7).foregroundStyle(Theme.muted)
                HStack(spacing: 8) {
                    RollingText(amount, font: Theme.font(.title3, weight: .semibold), color: color)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if let (text, isGood) = change {
                        let color = text == "0%" ? Theme.muted : isGood ? Theme.income : Theme.warning
                        RollingText(text, font: Theme.font(.caption2, weight: .bold), color: color)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Theme.tint(color), in: .capsule)
                            .fixedSize()
                    }
                }
                if change != nil {
                    RollingText("vs \(report.compared.before.title)", font: Theme.font(.caption2), color: Theme.muted).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
            chart.frame(width: 64, height: 38).accessibilityHidden(true)
        }
        .padding(16)
        .frame(minHeight: 76)
        .card(radius: 20)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var amount: String {
        switch kind {
        case .balance: hidden ? "RM ••••" : figures.balance.sen.map(Money.format) ?? "—"
        case .spending: Money.format(figures.report.totals.spendingSen)
        case .income: Money.format(figures.report.totals.incomeSen)
        case .cashFlow: (figures.report.cashFlowSen > 0 ? "+" : "") + Money.format(figures.report.cashFlowSen)
        }
    }

    private var color: Color {
        guard kind == .cashFlow, figures.report.cashFlowSen != 0 else { return Theme.text }
        return figures.report.cashFlowSen > 0 ? Theme.income : Theme.warning
    }

    private var change: (String, Bool)? {
        let now = figures.report.soFar, before = figures.report.before
        return switch kind {
        case .spending: Report.percent(now.spendingSen, before?.spendingSen).map { ($0, now.spendingSen <= before!.spendingSen) }
        case .income: Report.percent(now.incomeSen, before?.incomeSen).map { ($0, now.incomeSen >= before!.incomeSen) }
        case .balance, .cashFlow: nil
        }
    }

    @ViewBuilder private var chart: some View {
        let report = figures.report
        switch kind {
        case .balance:
            if !hidden, figures.balance.points.count > 1 { Gliding(SmallLine.heights(figures.balance.points.map(\.amountSen))) { SmallLine(heights: $0) } }
        case .spending:
            SmallRing(values: Ledger.categorySpending(for: report.rows, categories: figures.categories).slices.map { ($0.amountSen, Theme.chartColor(of: $0, in: figures.categories)) })
        case .income:
            Gliding(report.incomeBars.map { Double($0.amountSen) }) { SmallBars(values: $0) }
        case .cashFlow:
            let top = max(report.cashInSen, report.cashOutSen, 1)
            VStack(alignment: .leading, spacing: 6) {
                flow(report.cashInSen, of: top, Theme.income)
                flow(report.cashOutSen, of: top, Theme.chartColors[0])
            }
        }
    }

    private func flow(_ sen: Int, of top: Int, _ color: Color) -> some View {
        Capsule().fill(Theme.raised).frame(height: 8)
            .overlay(alignment: .leading) { if sen > 0 { Capsule().fill(color).frame(width: max(8, 64 * CGFloat(sen) / CGFloat(top))) } }
    }
}

/// A small chart whose values glide when payments change.
private struct Gliding<Content: View>: View {
    private let values: [Double]
    private let content: ([Double]) -> Content

    init(_ values: [Double], @ViewBuilder content: @escaping ([Double]) -> Content) { (self.values, self.content) = (values, content) }

    var body: some View {
        Step(count: values.count, figures: Figures(values: Dictionary(uniqueKeysWithValues: values.enumerated().map { ($0, $1) })), content: content)
            .glidesWithPayments()
    }

    private struct Step: View, @MainActor Animatable {
        let count: Int
        var figures: Figures<Int>
        let content: ([Double]) -> Content
        var animatableData: Figures<Int> { get { figures } set { figures = newValue } }
        var body: some View { content((0..<count).map { figures[$0] }) }
    }
}

private struct SmallLine: View {
    /// From 0, the lowest amount, to 1. These glide, not the amounts: with those the line flips where the lowest day changes.
    let heights: [Double]

    static func heights(_ values: [Int]) -> [Double] {
        let low = values.min() ?? 0, high = max(values.max() ?? 0, low + 1)
        return values.map { Double($0 - low) / Double(high - low) }
    }

    var body: some View {
        Canvas { context, size in
            var line = Path()
            for (i, height) in heights.enumerated() {
                let point = CGPoint(x: size.width * CGFloat(i) / CGFloat(heights.count - 1), y: 3 + (size.height - 6) * (1 - height))
                if i == 0 { line.move(to: point) } else { line.addLine(to: point) }
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            context.fill(area, with: .linearGradient(Gradient(colors: [Theme.controlAccent.opacity(0.28), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line, with: .color(Theme.controlAccent), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

private struct SmallRing: View {
    let values: [(sen: Int, color: Color)]

    var body: some View {
        let total = CGFloat(max(values.reduce(0) { $0 + $1.sen }, 1)), gap = values.count > 1 ? 0.012 : 0
        ZStack {
            Circle().stroke(Theme.raised, lineWidth: 6)
            ForEach(Array(values.enumerated()), id: \.offset) { i, value in
                let from = CGFloat(values[..<i].reduce(0) { $0 + $1.sen }) / total, to = from + CGFloat(value.sen) / total
                Circle().trim(from: from + gap, to: max(from + gap, to - gap)).stroke(value.color, lineWidth: 6)
            }
            .rotationEffect(.degrees(-90))
        }
        .padding(3)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct SmallBars: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            let top = CGFloat(max(values.max() ?? 0, 1)), step = size.width / CGFloat(max(values.count, 1)), width = max(1.5, step * 0.65)
            for (i, value) in values.enumerated() {
                let height = max(2, size.height * CGFloat(max(value, 0)) / top)
                let bar = CGRect(x: step * (CGFloat(i) + 0.5) - width / 2, y: size.height - height, width: width, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: min(2, width / 2)), with: .color(value > 0 ? Theme.income : Theme.muted.opacity(0.35)))
            }
        }
    }
}

// MARK: The pages behind the cards

private struct StatisticsDetail: View {
    let repository: Repository
    let kind: StatisticsKind
    @Binding var filter: TransactionFilter
    @AppStorage(HideBalancesButton.key, store: .standard) private var hidden = false
    @State private var isOpening = true
    /// Picked in the ring, and shown in the bars too.
    @State private var choice = RingChoice()
    @State private var showSpendingRanking = false

    var body: some View {
        StatisticsPage(repository: repository, title: kind.rawValue, filter: $filter) { figures, edit in
            let report = figures.report
            switch kind {
            case .balance: balance(figures)
            case .spending:
                figure("Spent", report.totals.spendingSen, report.before.map { report.change(report.soFar.spendingSen, $0.spendingSen) })
                if report.categories.isEmpty { nothing("No spending in this period") } else {
                    if report.bars.count > 1 { ReportBars(report: report, categories: figures.categories, choice: choice).id(report.period) }
                    byCategory(report.categories, report.totals.spendingSen, "Spent", figures) { $0.spendingSen }
                    lines("Accounts", report.accounts.filter { $0.spendingSen != 0 }, figures)
                    if !report.shops.isEmpty {
                        let duplicates = duplicateSpendingNames(report.shops)
                        ReportCard(title: "Where you spend", actionTitle: "View all", action: { showSpendingRanking = true }) {
                            ForEach(Array(report.shops.prefix(3))) { line in
                                NavigationLink { ReportRowsView(repository: repository, key: line.id, title: line.name, filter: filter) } label: {
                                    SpendingRankRow(line: line, total: report.totals.spendingSen, identity: spendingIdentity(line, duplicates: duplicates))
                                }.buttonStyle(.press)
                            }
                        }
                    }
                    payments("Biggest Payments", report.biggest, figures, edit)
                }
            case .income:
                figure("Earned", report.totals.incomeSen, report.before.map { report.change(report.soFar.incomeSen, $0.incomeSen) })
                if report.incomeCategories.isEmpty { nothing("No income in this period") } else {
                    if report.bars.count > 1 { ReportBars(report: report, categories: figures.categories, isIncome: true, choice: choice).id(report.period) }
                    byCategory(report.incomeCategories, report.totals.incomeSen, "Earned", figures) { $0.incomeSen }
                    payments("Payments", report.rows.filter { $0.incomeSen != 0 }, figures, edit)
                }
            case .cashFlow:
                VStack(alignment: .leading, spacing: 14) {
                    FigureRow(label: "Left", value: Money.format(report.cashFlowSen), color: report.cashFlowSen < 0 ? Theme.warning : Theme.income, large: true)
                    FigureRow(label: "Money in", value: Money.format(report.cashInSen))
                    FigureRow(label: "Money out", value: Money.format(report.cashOutSen))
                }
                .padding(18)
                .card(radius: 22)
                if report.cashInSen == 0, report.cashOutSen == 0 { nothing("Nothing recorded in this period") } else if report.cashOut.count > 1 {
                    FlowBars(report: report).id(report.period)
                }
            }
        }
        .environment(\.chartsWait, isOpening)
        .task {
            try? await Task.sleep(for: .seconds(ChartDrawing.wait))
            isOpening = false
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showSpendingRanking) { SpendingRankingPage(repository: repository, filter: $filter) }
        .themedScroll()
    }

    private func figure(_ label: String, _ sen: Int, _ note: String?) -> some View {
        FigureRow(label: label, value: Money.format(sen), note: note, large: true).padding(18).card(radius: 22)
    }

    private func nothing(_ title: String) -> some View {
        ContentUnavailableView(title, glyph: "chart.bar.xaxis").belowCards()
    }

    private func category(_ line: ReportLine, _ figures: Statistics) -> (String, Color) {
        let category = figures.categories.first { .category($0.id) == line.id }
        return (category?.displaySymbol ?? "tag", Theme.categoryIcon(category?.displayColor))
    }

    private func badge(_ line: ReportLine, _ figures: Statistics) -> (String, Color, CardStyle?) {
        switch line.id {
        case .category:
            let (symbol, color) = category(line, figures)
            return (symbol, color, nil)
        case .account(let id):
            return ("building.columns", Theme.accentIcon, figures.accounts.first { $0.id == id }?.style)
        case .shop:
            return ("bag", Theme.accentIcon, nil)
        }
    }

    private func subtitle(_ sen: Int, of total: Int, _ count: Int) -> String {
        let entries = "\(count) entr\(count == 1 ? "y" : "ies")"
        return sen > 0 && total > 0 ? "\(sen * 100 / total)% · \(entries)" : entries
    }

    /// The ring, then every category. Income has its entries on the same page, so its rows don't open.
    private func byCategory(_ lines: [ReportLine], _ total: Int, _ title: String, _ figures: Statistics, sen: @escaping (ReportLine) -> Int) -> some View {
        ReportCard(title: "By Category") {
            CategoryRing(parts: lines.filter { sen($0) > 0 }.map { CategorySpend(name: $0.name, amountSen: sen($0)) }, categories: figures.categories,
                         title: title, totalSen: total, choice: choice, isLarge: true)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            rows(lines, of: total, figures, opens: title == "Spent", sen: sen)
        }
    }

    private func rows(_ lines: [ReportLine], of total: Int, _ figures: Statistics, opens: Bool = true, sen: @escaping (ReportLine) -> Int) -> some View {
        let most = max(lines.map(sen).max() ?? 1, 1)
        return VStack(spacing: 0) {
            ForEach(lines) { line in
                if line.id != lines.first?.id { ReportDivider() }
                let (symbol, color, style) = badge(line, figures)
                let isCategory = if case .category = line.id { true } else { false }
                let row = CardRow(symbol: symbol, accountStyle: style, iconColor: color, title: line.name, subtitle: subtitle(sen(line), of: total, line.count),
                                  amount: Money.format(sen(line)), drawsCard: false, compact: true, smallText: true, rolls: true,
                                  share: Double(sen(line)) / Double(most), shareColor: isCategory ? color : Theme.controlAccent)
                if opens {
                    NavigationLink { ReportRowsView(repository: repository, key: line.id, title: line.name, filter: filter) } label: { row }.buttonStyle(.press)
                } else { row }
            }
        }
    }

    @ViewBuilder private func lines(_ title: String, _ lines: [ReportLine], _ figures: Statistics) -> some View {
        if !lines.isEmpty { ReportCard(title: title) { rows(lines, of: figures.report.totals.spendingSen, figures) { $0.spendingSen } } }
    }

    @ViewBuilder private func payments(_ title: String, _ rows: [Transaction], _ figures: Statistics, _ edit: @escaping (Transaction) -> Void) -> some View {
        if !rows.isEmpty {
            ReportCard(title: title) { ReportRows(rows: rows, accounts: figures.accounts, categories: figures.categories, repository: repository, open: edit) }
        }
    }

    @ViewBuilder private func balance(_ figures: Statistics) -> some View {
        let history = figures.balance, chosen = filter.without(missingFrom: figures.accounts, figures.categories).accountIDs
        VStack(alignment: .leading, spacing: 14) {
            FigureRow(label: "Balance", value: hidden ? "RM ••••" : history.sen.map(Money.format) ?? "—", large: true)
            if !hidden, history.points.count > 1 { BalanceLine(points: history.points, isMonths: figures.report.barsAreMonths) }
        }
        .padding(18)
        .card(radius: 22)
        let accounts = BalanceHistory.accounts(figures.accounts, chosen: chosen)
        if !accounts.isEmpty {
            ReportCard(title: "Accounts") {
                VStack(spacing: 0) {
                    ForEach(accounts) { account in
                        if account.id != accounts.first?.id { ReportDivider() }
                        let sen = BalanceHistory(accounts: [account], transactions: figures.transactions, days: figures.report.bars.map(\.day), end: figures.report.period.end).sen
                        CardRow(symbol: "building.columns", accountStyle: account.style, title: account.name, amount: hidden ? "RM ••••" : sen.map(Money.format) ?? "—",
                                drawsCard: false, compact: true, smallText: true, rolls: true)
                    }
                }
            }
        }
    }
}

/// The balance over the period. Touching it shows a day.
private struct BalanceLine: View {
    let points: [DailySpend]
    let isMonths: Bool
    @State private var touched: Date?

    var body: some View {
        let first = points[0], last = points[points.count - 1]
        let picked = touched.flatMap { date in points.min { abs($0.day.timeIntervalSince(date)) < abs($1.day.timeIntervalSince(date)) } }
        let shown = picked ?? last, pattern = isMonths ? "MMM yyyy" : "d MMM"
        Text("\(ReportPeriod.text(shown.day, pattern)) · \(Money.format(shown.amountSen))")
            .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot)
        DrawnIn { at in
            Chart {
                if let picked { RuleMark(x: .value("Date", picked.day)).foregroundStyle(Theme.chartGuide).lineStyle(StrokeStyle(lineWidth: 1.5)) }
                ForEach(points) { point in
                    LineMark(x: .value("Date", point.day), y: .value("Balance", point.amountSen))
                        .foregroundStyle(Theme.controlAccent)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .accessibilityLabel(ReportPeriod.text(point.day, isMonths ? "MMMM yyyy" : "d MMMM"))
                        .accessibilityValue(Money.format(point.amountSen))
                }
                PointMark(x: .value("Date", shown.day), y: .value("Balance", shown.amountSen))
                    .symbolSize(70 * ChartDrawing.dot(at: at)).foregroundStyle(picked == nil ? Theme.apricot : Theme.text)
            }
            .chartXSelection(value: $touched)
            .chartYScale(domain: .automatic(includesZero: false), range: .plotDimension(padding: 8))
            .chartXScale(domain: first.day...last.day, range: .plotDimension(padding: 8))
            .chartYAxis(.hidden)
            .chartXAxis(.hidden)
            .mask(alignment: .leading) { Rectangle().scaleEffect(x: ChartDrawing.line(at: at), anchor: .leading) }
        }
        .frame(height: 170)
        HStack {
            Text(ReportPeriod.text(first.day, pattern))
            Spacer()
            Text(ReportPeriod.text(last.day, pattern))
        }
        .font(Theme.font(.caption2)).foregroundStyle(Theme.muted).accessibilityHidden(true)
    }
}

/// What came in above the line, and what went out below it. Touching a day shows both.
private struct FlowBars: View {
    let report: Report
    @State private var touched: Date?

    var body: some View {
        let unit: Calendar.Component = report.barsAreMonths ? .month : .day
        let picked = touched.flatMap { date in report.cashOut.lastIndex { $0.day <= date } }
        let every = max(1, (report.cashOut.count + 5) / 6)
        // Fixed, so the bars grow and not the scale. A day with more refunds than spending goes up as well.
        let both = zip(report.cashIn, report.cashOut).map { ($0.amountSen, -$1.amountSen) }
        let high = max(both.map { max($0, 0) + max($1, 0) }.max() ?? 0, 1), low = both.map { min($0, 0) + min($1, 0) }.min() ?? 0
        ReportCard(title: report.barsAreMonths ? "By Month" : "By Day") {
            Text(" ").font(Theme.font(.caption)).accessibilityHidden(true)  // room for the touched day
            DrawnIn { at in
                Chart {
                    ForEach(Array(report.cashOut.enumerated()), id: \.element.id) { i, bar in
                        let faded = picked != nil && picked != i, part = ChartDrawing.bar(i, of: report.cashOut.count, at: at)
                        BarMark(x: .value("Day", bar.day, unit: unit, calendar: Ledger.calendar), y: .value("Money in", Double(report.cashIn[i].amountSen) * part))
                            .foregroundStyle(Theme.income).opacity(faded ? 0.35 : 1).cornerRadius(3)
                            .accessibilityLabel(ReportPeriod.text(bar.day, report.barsAreMonths ? "MMMM yyyy" : "d MMMM"))
                            .accessibilityValue("Money in \(Money.format(report.cashIn[i].amountSen))")
                        BarMark(x: .value("Day", bar.day, unit: unit, calendar: Ledger.calendar), y: .value("Money out", -Double(bar.amountSen) * part))
                            .foregroundStyle(Theme.chartColors[0]).opacity(faded ? 0.35 : 1).cornerRadius(3)
                            .accessibilityLabel(ReportPeriod.text(bar.day, report.barsAreMonths ? "MMMM yyyy" : "d MMMM"))
                            .accessibilityValue("Money out \(Money.format(bar.amountSen))")
                    }
                    RuleMark(y: .value("Zero", 0)).foregroundStyle(Theme.gridline)
                }
                .chartYScale(domain: low...high)
                .chartXSelection(value: $touched)
                .sensoryFeedback(.selection, trigger: picked) { $0 != nil && $1 != nil }
                .reportGrid(report.cashOut, months: report.barsAreMonths)
                .chartBackground { proxy in
                    GeometryReader { geometry in
                        if let picked, let frame = proxy.plotFrame, let x = proxy.position(forX: report.cashOut[picked].day.addingTimeInterval(report.barsAreMonths ? 15 * 86_400 : 43_200)) {
                            BarGuide(x: x, plot: geometry[frame], day: ReportPeriod.text(report.cashOut[picked].day, report.barsAreMonths ? "MMM yyyy" : "EEE d MMM"),
                                     amount: "+\(Money.format(report.cashIn[picked].amountSen))  -\(Money.format(report.cashOut[picked].amountSen))")
                        }
                    }
                }
                .environment(\.calendar, Ledger.calendar)
                .environment(\.timeZone, Ledger.timeZone)
            }
            .frame(height: 180)
            HStack(spacing: 0) {
                ForEach(report.cashOut.enumerated().filter { $0.offset % every == 0 }.map(\.element.day), id: \.self) { day in
                    Text(ReportPeriod.text(day, report.barsAreMonths ? "MMM" : report.cashOut.count <= 7 ? "EEE" : "d")).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(Theme.font(.caption2)).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
    }
}

private struct SpendingRankRow: View {
    let line: ReportLine
    let total: Int
    var detailed = false
    var identity: String? = nil
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let initials = line.name.split(whereSeparator: { $0.isWhitespace }).prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
        let percentage = total > 0 ? "\((Double(line.spendingSen) / Double(total) * 100).rounded(.down).formatted(.number.precision(.fractionLength(0))))%" : "—"
        let layout = textSize.isAccessibilitySize || Money.format(line.spendingSen).count > 14 ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 10) {
                Text(initials.isEmpty ? "?" : initials).font(Theme.font(.caption, weight: .semibold))
                    .foregroundStyle(Theme.amber).frame(width: 40, height: 40)
                    .background(Theme.amberWash, in: .rect(cornerRadius: 12)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(line.name).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                    if let identity { Text(identity).font(Theme.font(.caption2)).foregroundStyle(Theme.muted) }
                    Text(detailed ? "\(percentage) · \(line.count) entr\(line.count == 1 ? "y" : "ies")" : percentage)
                        .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Text(Money.format(line.spendingSen)).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text).fixedSize()
                TrekkGlyph("chevron.right").font(Theme.font(.caption)).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6).contentShape(.rect)
    }
}

private struct SpendingRankingPage: View {
    let repository: Repository
    @Binding var filter: TransactionFilter
    @State private var search = ""
    @State private var sort = RankingSort.spending
    private enum RankingSort: String, CaseIterable { case spending = "Spending", count = "Count", name = "Name" }

    var body: some View {
        StatisticsPage(repository: repository, title: "Where you spend", filter: $filter) { figures, _ in
            SearchField(text: $search)
            SegmentedSelector("Sort", selection: $sort, options: RankingSort.allCases, onPage: true) { $0.rawValue }
            let typed = SearchText(search)
            let duplicates = duplicateSpendingNames(figures.report.shops)
            let matching = figures.report.shops.filter { search.isEmpty || typed.finds($0.name) }
            let ordered = matching.sorted { a, b in
                switch sort {
                case .spending: return a.spendingSen == b.spendingSen ? a.name < b.name : a.spendingSen > b.spendingSen
                case .count: return a.count == b.count ? a.name < b.name : a.count > b.count
                case .name: return a.name.localizedStandardCompare(b.name) == .orderedAscending
                }
            }
            LazyVStack(spacing: 0) {
                ForEach(ordered) { line in
                    NavigationLink { ReportRowsView(repository: repository, key: line.id, title: line.name, filter: filter) } label: {
                        SpendingRankRow(line: line, total: figures.report.totals.spendingSen, detailed: true, identity: spendingIdentity(line, duplicates: duplicates)).padding(.horizontal, 18)
                    }.buttonStyle(.press)
                    if line.id != ordered.last?.id { ReportDivider().padding(.horizontal, 18) }
                }
            }.padding(.vertical, 8).card(radius: 22)
            if ordered.isEmpty { ContentUnavailableView("No matching spending", glyph: "magnifyingglass") }
        }
        .themedScroll()
    }
}

private func duplicateSpendingNames(_ lines: [ReportLine]) -> Set<String> {
    Set(Dictionary(grouping: lines, by: { $0.name.lowercased() }).filter { $0.value.count > 1 }.keys)
}

private func spendingIdentity(_ line: ReportLine, duplicates: Set<String>) -> String? {
    guard duplicates.contains(line.name.lowercased()), case .shop(let key) = line.id else { return nil }
    return key
}
