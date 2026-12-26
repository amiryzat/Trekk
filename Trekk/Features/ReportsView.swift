import Charts
import SwiftData
import SwiftUI

/// The entries behind one line of a report, with the finer labels of a category.
struct ReportRowsView: View {
    let repository: Repository
    let key: ReportKey
    let title: String
    let filter: TransactionFilter

    @Query private var transactionModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var editing: Transaction?

    var body: some View {
        let accounts = accountModels.map(\.value).inOrder
        let categories = categoryModels.map(\.value).sorted { $0.name < $1.name }
        let report = Statistics(filter, transactions: transactionModels.map(\.value), accounts: accounts, categories: categories).report
        let rows = report.rows(for: key, accounts: accounts, categories: categories)
        let totals = Report.totals(rows)
        let details = if case .category = key { Report.details(rows) } else { [CategorySpend]() }
        List {
            VStack(alignment: .leading, spacing: 14) {
                FigureRow(label: "Spent", value: Money.format(totals.spendingSen), note: filter.span() == nil ? "All time" : report.period.title, large: true)
                if totals.incomeSen > 0 { FigureRow(label: "Earned", value: Money.format(totals.incomeSen)) }
                ForEach(details) { FigureRow(label: $0.name, value: Money.format($0.amountSen)) }
            }
            .padding(18)
            .card(radius: 22)
            .cardListRow()
            ForEach(Ledger.groupedByDay(rows)) { group in
                ReportCard(title: ReportPeriod.text(group.day, "EEEE d MMMM")) {
                    ReportRows(rows: group.transactions, accounts: accounts, categories: categories, showDate: false) { editing = $0 }
                }
                .cardListRow()
            }
        }
        .listStyle(.plain)
        .themedScroll()
        .navigationTitle(title)
        .sheet(item: $editing) { TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: $0) }
    }
}

extension EnvironmentValues {
    /// The page of these charts is still opening, so they don't draw themselves yet.
    @Entry var chartsWait = false
}

/// Draws a chart in, once: its content gets how far it is, from 0 to 1.
struct DrawnIn<Content: View>: View {
    @ViewBuilder let content: (Double) -> Content
    @Environment(\.chartsWait) private var waits
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var at = 0.0

    var body: some View {
        Step(at: reduceMotion ? 1 : at, content: content)
            .onChange(of: waits, initial: true) {
                if !waits { withAnimation(.linear(duration: ChartDrawing.time)) { at = 1 } }
            }
    }

    private struct Step: View, @MainActor Animatable {
        var at: Double
        let content: (Double) -> Content
        var animatableData: Double { get { at } set { at = newValue } }
        var body: some View { content(at).transaction { $0.animation = nil } }  // every step is given, so the chart adds none
    }
}

extension View {
    func reportGrid(_ bars: [DailySpend], months: Bool) -> some View {
        let step = max(1, (bars.count + 30) / 31)
        let dates = stride(from: 0, to: bars.count, by: step).map {
            bars[$0].day.addingTimeInterval(months ? 15 * 86_400 : 43_200)
        }
        return chartXAxis {
            AxisMarks(values: dates) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3])).foregroundStyle(Theme.gridline)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75)).foregroundStyle(Theme.gridline)
            }
        }
    }
}

/// Net spending, or income, per day or month, in the colours of its categories. Touching a bar shows its amount,
/// and the category picked in a ring stands out from the rest.
struct ReportBars: View {
    let report: Report
    let categories: [Category]
    var isIncome = false
    var choice: RingChoice?
    @State private var touched: Date?

    var body: some View {
        let lines = isIncome ? report.incomeCategories : report.categories
        let whole = isIncome ? report.incomeBars : report.bars, parts = isIncome ? report.incomeBarParts : report.barParts
        let chosen = lines.first { $0.name == choice?.name }?.name
        let bars = chosen.map { name in zip(whole, parts).map { DailySpend(day: $0.day, amountSen: $1[name] ?? 0) } } ?? whole
        let unit: Calendar.Component = report.barsAreMonths ? .month : .day
        let picked = touched.flatMap { date in whole.lastIndex { $0.day <= date } }
        let every = max(1, (whole.count + 5) / 6)
        // A day with more refunds than spending in a category goes below the line as well.
        let high = max(parts.map { $0.values.reduce(0) { $0 + max($1, 0) } }.max() ?? 0, 1), low = parts.map { $0.values.reduce(0) { $0 + min($1, 0) } }.min() ?? 0
        let colors = lines.map { ($0.name, Theme.chartColor(of: $0.name, in: categories)) }
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(chosen ?? (isIncome ? "Income" : "Spending")) by \(report.barsAreMonths ? "Month" : "Day")")
                    .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let picked {
                    Text("\(ReportPeriod.text(bars[picked].day, report.barsAreMonths ? "MMM yyyy" : "d MMM")) · \(Money.format(bars[picked].amountSen))")
                        .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot)
                        .lineLimit(1).layoutPriority(1)
                }
            }
            // The marks hold the scale, the touch and what VoiceOver reads. The bars are drawn over them, in one go for every step.
            Chart(bars) { bar in
                BarMark(x: .value("Day", bar.day, unit: unit, calendar: Ledger.calendar), y: .value("Amount", bar.amountSen))
                    .foregroundStyle(.clear)
                    .accessibilityLabel(ReportPeriod.text(bar.day, report.barsAreMonths ? "MMMM yyyy" : "d MMMM"))
                    .accessibilityValue(Money.format(bar.amountSen))
            }
            .chartYScale(domain: low...high)
            .chartXSelection(value: $touched)
            .reportGrid(whole, months: report.barsAreMonths)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let frame = proxy.plotFrame {
                        let plot = geometry[frame]
                        let middles = whole.map { proxy.position(forX: $0.day.addingTimeInterval(report.barsAreMonths ? 15 * 86_400 : 43_200)) ?? 0 }
                        DrawnIn { at in
                            ZStack {
                                PartBars(parts: parts, colors: colors, middles: middles, high: high, low: low, picked: picked, at: at)
                                    .opacity(chosen == nil ? 1 : 0.2)
                                if let chosen {
                                    PartBars(parts: parts, colors: colors.filter { $0.0 == chosen }, middles: middles, high: high, low: low, picked: picked, at: at)
                                }
                            }
                        }
                        .frame(width: plot.width, height: plot.height)
                        .offset(x: plot.minX, y: plot.minY)
                        // Placed by hand, like Home's trend: an axis label starts at its date instead of being centred on it.
                        ForEach(Array(stride(from: 0, to: whole.count, by: every)), id: \.self) { i in
                            Text(ReportPeriod.text(whole[i].day, report.barsAreMonths ? "MMM" : whole.count <= 7 ? "EEE" : "d"))
                                .font(Theme.font(.caption2)).foregroundStyle(Theme.muted)
                                .fixedSize()
                                .position(x: plot.minX + middles[i], y: plot.maxY + 10)
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .padding(.bottom, 20)
            .environment(\.calendar, Ledger.calendar)
            .environment(\.timeZone, Ledger.timeZone)
            .frame(height: 180)
        }
        .padding(18)
        .card(radius: 22)
    }
}

/// Bars made of their categories, the biggest of the period at the bottom of each.
private struct PartBars: View {
    let parts: [[String: Int]]
    let colors: [(String, Color)]
    let middles: [CGFloat]
    let high: Int
    let low: Int
    let picked: Int?
    let at: Double

    var body: some View {
        Canvas { context, size in
            let width = size.width / CGFloat(max(parts.count, 1)) * 0.7, scale = size.height / CGFloat(high - low), zero = CGFloat(high) * scale
            for (i, part) in parts.enumerated() where !part.isEmpty {
                let grown = scale * ChartDrawing.bar(i, of: parts.count, at: at)
                var bar = context
                bar.opacity = picked == nil || picked == i ? 1 : 0.35
                for isUp in [true, false] {
                    let sens = colors.compactMap { name, color in part[name].flatMap { ($0 > 0) == isUp && $0 != 0 ? (abs($0), color) : nil } }
                    let height = CGFloat(sens.reduce(0) { $0 + $1.0 }) * grown, round = min(3, width / 2, height)
                    guard height > 0 else { continue }
                    var side = bar
                    let place = CGRect(x: middles[i] - width / 2, y: isUp ? zero - height : zero, width: width, height: height)
                    side.clip(to: Path(roundedRect: place, cornerRadii: isUp ? .init(topLeading: round, topTrailing: round) : .init(bottomLeading: round, bottomTrailing: round)))
                    var y = zero
                    for (sen, color) in sens {
                        let tall = CGFloat(sen) * grown
                        side.fill(Path(CGRect(x: place.minX, y: isUp ? y - tall : y, width: width, height: tall)), with: .color(color))
                        y += isUp ? -tall : tall
                    }
                }
            }
        }
    }
}

/// The summary on one or two A4 pages. Always dark text on white, whatever the app looks like.
enum ReportPDF {
    static func data(_ report: Report) -> Data {
        let page = CGRect(x: 0, y: 0, width: 595, height: 842), margin: CGFloat = 48
        let right = NSMutableParagraphStyle(), cut = NSMutableParagraphStyle()
        right.alignment = .right
        cut.lineBreakMode = .byTruncatingTail
        func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont { .systemFont(ofSize: size, weight: weight) }
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            var y: CGFloat = 0
            func start() { context.beginPage(); y = margin }
            func need(_ height: CGFloat) { if y + height > page.height - margin { start() } }
            start()
            ("Trekk report" as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: [.font: font(22, .bold), .foregroundColor: UIColor.black])
            y += 30
            (report.period.title as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: [.font: font(13), .foregroundColor: UIColor.darkGray])
            y += 26
            for section in report.summary {
                need(54) // a title is never alone at the bottom
                y += 10
                (section.title as NSString).draw(at: CGPoint(x: margin, y: y), withAttributes: [.font: font(13, .semibold), .foregroundColor: UIColor.black])
                y += 22
                for line in section.lines {
                    need(17)
                    let width = page.width - 2 * margin
                    let value = NSAttributedString(string: line.value, attributes: [.font: font(11), .foregroundColor: UIColor.black, .paragraphStyle: right])
                    let taken = min(ceil(value.size().width) + 12, width * 0.7)
                    (line.label as NSString).draw(in: CGRect(x: margin, y: y, width: width - taken, height: 15),
                                                  withAttributes: [.font: font(11), .foregroundColor: UIColor.darkGray, .paragraphStyle: cut])
                    value.draw(in: CGRect(x: margin + width - taken, y: y, width: taken, height: 15))
                    y += 17
                }
            }
        }
    }
}

// MARK: - Shared by the report pages

/// Title between two arrows. A missing action is a dimmed arrow.
struct PeriodStepper: View {
    let title: String
    let back: (() -> Void)?
    let forward: (() -> Void)?

    var body: some View {
        HStack {
            arrow("chevron.left", "Earlier", back)
            Spacer(minLength: 0)
            Text(title)
                .font(Theme.font(.headline, weight: .semibold))
                .foregroundStyle(Theme.apricot)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            arrow("chevron.right", "Later", forward)
        }
        .card(radius: 16)
    }

    private func arrow(_ icon: String, _ label: String, _ action: (() -> Void)?) -> some View {
        Button { action?() } label: {
            Image(systemName: icon)
                .foregroundStyle(action == nil ? Theme.muted.opacity(0.4) : Theme.apricot)
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .disabled(action == nil)
        .accessibilityLabel(label)
    }
}

struct ReportCard<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                if let note { Text(note).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .card(radius: 22)
    }
}

/// A label and its amount, with an optional line under them. `large` is what a page is about:
/// the label, the amount in big under it, then the line, all from the left like the Statistics cards.
struct FigureRow: View {
    let label: String
    let value: String
    var note: String?
    var color = Theme.text
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if large {
                Text(label).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                RollingText(value, font: Theme.font(.title, weight: .bold), color: color)
                    .lineLimit(1).minimumScaleFactor(0.6)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(label).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                    Spacer(minLength: 8)
                    RollingText(value, font: Theme.font(.callout, weight: .semibold), color: color)
                        .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                }
            }
            if let note { RollingText(note, font: Theme.font(.caption), color: Theme.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct ReportDivider: View {
    var body: some View { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 52) }
}

/// Entries inside a card, like Home's Recent Activity.
struct ReportRows: View {
    let rows: [Transaction]
    let accounts: [Account]
    let categories: [Category]
    var showDate = true
    let open: (Transaction) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                if row.id != rows.first?.id { ReportDivider() }
                Button { open(row) } label: {
                    TransactionRow(transaction: row, accounts: accounts, categories: categories, showDate: showDate,
                                   grouped: true, compact: true, smallText: true)
                }
                .buttonStyle(.press)
            }
        }
    }
}
