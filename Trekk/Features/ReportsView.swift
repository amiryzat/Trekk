import Charts
import SwiftData
import SwiftUI

private struct RowsTarget: Hashable, Identifiable {
    let key: ReportKey
    let title: String
    let period: ReportPeriod
    var id: Self { self }
}

private struct SharedFile: Identifiable {
    let url: URL
    var id: URL { url }
}

struct ReportsView: View {
    let repository: Repository

    @Query private var transactionModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var period = ReportPeriod(.month, containing: .now)
    @State private var opened: RowsTarget?
    @State private var editing: Transaction?
    @State private var file: SharedFile?
    @State private var errorMessage: String?

    var body: some View {
        let transactions = transactionModels.map(\.value)
        let accounts = accountModels.map(\.value).inOrder
        let categories = categoryModels.map(\.value).sorted { $0.name < $1.name }
        let report = Report(period, transactions: transactions, accounts: accounts, categories: categories, today: .now)
        let latest = max(transactions.compactMap { $0.status == .confirmed ? $0.occurredAt : nil }.max() ?? .now, .now)

        List {
            VStack(spacing: 12) {
                Picker("Period", selection: Binding(get: { period.kind }, set: choose)) {
                    ForEach(ReportPeriod.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                PeriodStepper(title: period.title, back: { period = period.moved(by: -1) },
                              forward: period.end <= latest ? { period = period.moved(by: 1) } : nil)
                if period.kind == .dates { dates }
            }
            .cardListRow()

            overview(report).cardListRow()
            if report.rows.contains(where: { $0.spendingSen != 0 || $0.incomeSen != 0 }) {
                if report.bars.count > 1 { ReportBars(report: report).id(period).cardListRow() }
                lines("Spending by Category", report.categories, of: report) { line in
                    let category = categories.first { .category($0.id) == line.id }
                    return (category?.displaySymbol ?? "tag", category.map { Theme.categoryIcon($0.colorHex) } ?? Theme.accentIcon)
                }
                lines("Accounts", report.accounts, of: report) { line in
                    (accounts.first { .account($0.id) == line.id }?.provider.symbolName ?? "building.columns", Theme.accentIcon)
                }
                lines("Top Shops", report.shops, of: report) { _ in ("bag", Theme.accentIcon) }
                if !report.biggest.isEmpty {
                    ReportCard(title: "Biggest Payments") {
                        ReportRows(rows: report.biggest, accounts: accounts, categories: categories) { editing = $0 }
                    }
                    .cardListRow()
                }
            } else {
                ContentUnavailableView("Nothing recorded", systemImage: "chart.bar.xaxis",
                                       description: Text("There is no spending or income in this period."))
                    .cardListRow()
            }
            Text("Transfers and entries you left out of reports aren't counted. The CSV file holds them too.")
                .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                .cardListRow()
        }
        .listStyle(.plain)
        .themedScroll()
        .navigationTitle("Reports")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("CSV File", systemImage: "tablecells") {
                        share(report, "csv") { Data(try WalletCSV.export(report.rows, accounts: accounts, categories: categories).utf8) }
                    }
                    Button("PDF Summary", systemImage: "doc.richtext") { share(report, "pdf") { ReportPDF.data(report) } }
                } label: { Label("Share", systemImage: "square.and.arrow.up") }
                .disabled(report.rows.isEmpty)
            }
        }
        .navigationDestination(item: $opened) { ReportRowsView(repository: repository, target: $0) }
        .sheet(item: $editing) { TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: $0) }
        .sheet(item: $file) { ShareSheet(items: [$0.url]).presentationDetents([.medium, .large]) }
        .alert("Couldn't export", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    /// Stays around the same days: the current period when today was in view, else the one the last day is in.
    private func choose(_ kind: ReportPeriod.Kind) {
        guard kind != period.kind else { return }
        let day = period.contains(.now) ? Date.now : period.lastDay
        period = kind == .dates ? ReportPeriod(from: period.start, to: day) : ReportPeriod(kind, containing: day)
    }

    private var dates: some View {
        VStack(spacing: 12) {
            DatePicker("From", selection: Binding(get: { period.start }, set: { period = ReportPeriod(from: $0, to: period.lastDay) }),
                       in: ...period.lastDay, displayedComponents: .date)
            Rectangle().fill(Theme.divider).frame(height: 1)
            DatePicker("To", selection: Binding(get: { period.lastDay }, set: { period = ReportPeriod(from: period.start, to: $0) }),
                       in: period.start..., displayedComponents: .date)
        }
        .font(Theme.font(.subheadline))
        .foregroundStyle(Theme.text)
        .environment(\.calendar, Ledger.calendar)
        .environment(\.timeZone, Ledger.timeZone)
        .padding(18)
        .card(radius: 22)
    }

    private func overview(_ report: Report) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            FigureRow(label: "Spent", value: Money.format(report.totals.spendingSen),
                      note: report.before.map { report.change(report.soFar.spendingSen, $0.spendingSen) }, large: true)
            FigureRow(label: "Earned", value: Money.format(report.totals.incomeSen),
                      note: report.before.map { report.change(report.soFar.incomeSen, $0.incomeSen) })
            FigureRow(label: "Left", value: Money.format(report.leftSen), color: report.leftSen < 0 ? Theme.warning : Theme.income)
            if report.before == nil {
                Text("Nothing was recorded for \(report.compared.before.title), so there is nothing to compare with.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
        }
        .padding(18)
        .card(radius: 22)
    }

    @ViewBuilder private func lines(_ title: String, _ lines: [ReportLine], of report: Report, icon: @escaping (ReportLine) -> (String, Color)) -> some View {
        if !lines.isEmpty {
            ReportCard(title: title) {
                VStack(spacing: 0) {
                    ForEach(lines) { line in
                        if line.id != lines.first?.id { ReportDivider() }
                        Button { opened = RowsTarget(key: line.id, title: line.name, period: period) } label: {
                            let (symbol, color) = icon(line)
                            CardRow(symbol: symbol, iconColor: color, title: line.name, subtitle: subtitle(line, of: report),
                                    amount: Money.format(line.spendingSen), caption: line.incomeSen > 0 ? "+" + Money.format(line.incomeSen) : nil,
                                    drawsCard: false, compact: true, smallText: true)
                        }
                        .buttonStyle(.press)
                    }
                }
            }
            .cardListRow()
        }
    }

    private func subtitle(_ line: ReportLine, of report: Report) -> String {
        let count = "\(line.count) entr\(line.count == 1 ? "y" : "ies")"
        guard line.spendingSen > 0, report.totals.spendingSen > 0 else { return count }
        return "\(line.spendingSen * 100 / report.totals.spendingSen)% · \(count)"
    }

    private func share(_ report: Report, _ type: String, _ content: () throws -> Data) {
        do {
            // One export at a time: the last one is removed first.
            let folder = FileManager.default.temporaryDirectory.appending(path: "Reports")
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appending(path: "\(report.fileName).\(type)")
            try content().write(to: url, options: .completeFileProtection)
            file = SharedFile(url: url)
        } catch { errorMessage = (error as? CSVImportError)?.errorDescription ?? "Could not export the file. Please try again." }
    }
}

/// The entries behind one line of a report, with the finer labels of a category.
private struct ReportRowsView: View {
    let repository: Repository
    let target: RowsTarget

    @Query private var transactionModels: [TransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var editing: Transaction?

    var body: some View {
        let accounts = accountModels.map(\.value).inOrder
        let categories = categoryModels.map(\.value).sorted { $0.name < $1.name }
        let rows = Report(target.period, transactions: transactionModels.map(\.value), accounts: accounts, categories: categories, today: .now)
            .rows(for: target.key, accounts: accounts, categories: categories)
        let totals = Report.totals(rows)
        let details = if case .category = target.key { Report.details(rows) } else { [CategorySpend]() }
        List {
            VStack(alignment: .leading, spacing: 14) {
                FigureRow(label: "Spent", value: Money.format(totals.spendingSen), note: target.period.title, large: true)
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
        .navigationTitle(target.title)
        .sheet(item: $editing) { TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: $0) }
    }
}

/// Net spending per day or month. Touching a bar shows its amount.
private struct ReportBars: View {
    let report: Report
    @State private var touched: Date?

    var body: some View {
        let unit: Calendar.Component = report.barsAreMonths ? .month : .day
        let picked = touched.flatMap { date in report.bars.last { $0.day <= date } }
        let every = max(1, (report.bars.count + 5) / 6)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(report.barsAreMonths ? "Spending by Month" : "Spending by Day")
                    .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer(minLength: 8)
                if let picked {
                    Text("\(ReportPeriod.text(picked.day, report.barsAreMonths ? "MMM yyyy" : "d MMM")) · \(Money.format(picked.amountSen))")
                        .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot)
                        .lineLimit(1)
                }
            }
            Chart(report.bars) { bar in
                BarMark(x: .value("Day", bar.day, unit: unit, calendar: Ledger.calendar), y: .value("Spent", bar.amountSen))
                    .foregroundStyle(Theme.chartColors[0])
                    .opacity(picked == nil || picked?.id == bar.id ? 1 : 0.35)
                    .cornerRadius(3)
                    .accessibilityLabel(ReportPeriod.text(bar.day, report.barsAreMonths ? "MMMM yyyy" : "d MMMM"))
                    .accessibilityValue(Money.format(bar.amountSen))
            }
            .chartXSelection(value: $touched)
            .chartYAxis(.hidden)
            .chartXAxis(.hidden)
            // Placed by hand, like Home's trend: an axis label starts at its date instead of being centred on it.
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    if let frame = proxy.plotFrame {
                        let plot = geometry[frame]
                        ForEach(report.bars.enumerated().filter { $0.offset % every == 0 }.map(\.element.day), id: \.self) { day in
                            if let x = proxy.position(forX: day.addingTimeInterval(report.barsAreMonths ? 15 * 86_400 : 43_200)) {
                                Text(ReportPeriod.text(day, report.barsAreMonths ? "MMM" : report.bars.count <= 7 ? "EEE" : "d"))
                                    .font(Theme.font(.caption2)).foregroundStyle(Theme.muted)
                                    .fixedSize()
                                    .position(x: plot.minX + x, y: plot.maxY + 10)
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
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

/// A label and its amount, with an optional line under them.
struct FigureRow: View {
    let label: String
    let value: String
    var note: String?
    var color = Theme.text
    var large = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label).font(Theme.font(.subheadline)).foregroundStyle(Theme.muted)
                Spacer(minLength: 8)
                Text(value).font(Theme.font(large ? .title2 : .callout, weight: .semibold)).foregroundStyle(color)
                    .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
            }
            if let note { Text(note).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
        }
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
