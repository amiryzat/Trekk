import Charts
import SwiftData
import SwiftUI

struct NetWorthView: View {
    let repository: Repository

    @Query private var itemModels: [ItemModel]
    @Query private var accountModels: [AccountModel]
    @Payments private var payments
    @Query private var profileModels: [PayLaterAccountModel]
    @Query private var purchaseModels: [PayLaterPurchaseModel]
    @State private var editing: Asset?

    var body: some View {
        let assets = itemModels.values(Asset.self)
        let snapshot = PayLaterSnapshot(accounts: accountModels, profiles: profileModels, purchases: purchaseModels, transactions: payments)
        let payLaterIDs = Set(snapshot.profiles.map(\.id))
        let billPayments = itemModels.values(BillPayment.self)
        let worth = NetWorth(accounts: snapshot.accounts, transactions: snapshot.transactions, purchases: snapshot.purchases,
                             payments: PayLaterLedger.payments(from: snapshot.transactions, purchases: snapshot.purchases,
                                                               accountIDs: Set(snapshot.purchases.map(\.accountID)).union(payLaterIDs)),
                             payLaterIDs: payLaterIDs, assets: assets, debts: itemModels.values(Debt.self),
                             bills: itemModels.values(SharedBill.self).map { $0.including(billPayments) }, repayments: itemModels.values(PersonPayment.self), today: .now)
        let isEmpty = worth.own.isEmpty && worth.owe.isEmpty && worth.leftOut.isEmpty
        List {
            if !isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    FigureRow(label: "Net worth", value: Money.format(worth.totalSen), large: true)
                    FigureRow(label: "You own", value: Money.format(worth.ownSen))
                    FigureRow(label: "You owe", value: Money.format(worth.oweSen))
                }
                .padding(18)
                .card(radius: 22)
                .cardListRow()

                if !(worth.own.isEmpty && worth.owe.isEmpty) { NetWorthLine(points: worth.points).cardListRow() }
                lines("You Own", worth.own, assets, "Tap one you added to change its value.")
                lines("You Owe", worth.owe, assets, "Credit cards, PayLater, loans, people and what you added.")
                lines("Not Counted", worth.leftOut, assets, "Accounts you left out of net worth.")
                Text("Money in savings goals isn't added, because it is already in your accounts. To leave an account out, open it in More → Accounts.")
                    .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    .cardListRow()
            }
        }
        .listStyle(.plain)
        .themedScroll()
        .emptyPage(isEmpty, "Nothing to add up yet", glyph: "scalemass")
        .navigationTitle("Net Worth")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { editing = Asset() } label: { Label("Add something you own or owe", glyph: "plus") } } }
        .sheet(item: $editing) { AssetForm(repository: repository, asset: $0, isNew: !assets.contains($0)) }
    }

    @ViewBuilder private func lines(_ title: String, _ lines: [NetWorth.Line], _ assets: [Asset], _ note: String) -> some View {
        if !lines.isEmpty {
            ReportCard(title: title, note: note) {
                VStack(spacing: 0) {
                    ForEach(lines) { line in
                        if line.id != lines.first?.id { ReportDivider() }
                        let account = accountModels.first { $0.id == line.id }?.value
                        let asset = line.isAsset ? assets.first { $0.id == line.id } : nil
                        let row = CardRow(symbol: line.isAsset ? "shippingbox" : "person.2", accountStyle: account?.style, title: line.name.isEmpty ? "No name" : line.name,
                                          subtitle: account.map { $0.extra.note ?? $0.provider.displayName }
                                              ?? asset?.values.last.map { "Set \(ReportPeriod.text($0.date, "d MMM yyyy"))" } ?? (line.isAsset ? "No value yet" : "Paybacks"),
                                          amount: Money.format(line.sen), drawsCard: false, compact: true, smallText: true)
                        if let asset { Button { editing = asset } label: { row }.buttonStyle(.press) } else { row }
                    }
                }
            }
            .cardListRow()
        }
    }
}

/// Net worth at each month's end, and today.
private struct NetWorthLine: View {
    let points: [NetWorth.Point]
    @State private var touched: Date?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let picked = touched.flatMap { date in points.min { abs($0.day.timeIntervalSince(date)) < abs($1.day.timeIntervalSince(date)) } }
        ReportCard(title: "Over Time", note: points.count > 1 ? "At the end of each month, and today"
                   : "The line starts after the first month's end where every balance is known. A balance you set yourself says nothing about the time before it, so Trekk doesn't guess.") {
            if points.count > 1, let first = points.first, let last = points.last {
                let shown = picked ?? last
                Text("\(shown.day == last.day ? "Today" : ReportPeriod.text(shown.day, "d MMM yyyy")) · \(Money.format(shown.sen))")
                    .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot)
                Chart {
                    if let picked { RuleMark(x: .value("Date", picked.day)).foregroundStyle(Theme.chartGuide).lineStyle(StrokeStyle(lineWidth: 1.5)) }
                    ForEach(points) { point in
                        LineMark(x: .value("Date", point.day), y: .value("Net worth", point.sen))
                            .foregroundStyle(colorScheme == .light ? Theme.lightTrendStroke : Theme.amber)
                            .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                            .accessibilityLabel(ReportPeriod.text(point.day, "d MMMM yyyy"))
                            .accessibilityValue(Money.format(point.sen))
                    }
                    PointMark(x: .value("Date", shown.day), y: .value("Net worth", shown.sen))
                        .symbolSize(70).foregroundStyle(picked == nil ? Theme.apricot : Theme.text)
                    if points.contains(where: { $0.sen < 0 }) {
                        RuleMark(y: .value("Zero", 0)).foregroundStyle(Theme.chartGuide).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    }
                }
                .chartXSelection(value: $touched)
                .chartYScale(domain: .automatic(includesZero: false), range: .plotDimension(padding: 8))
                .chartXScale(domain: first.day...last.day, range: .plotDimension(padding: 8))
                .chartYAxis(.hidden)
                .chartXAxis(.hidden)
                .frame(height: 170)
                HStack {
                    Text(ReportPeriod.text(first.day, "MMM yyyy"))
                    Spacer()
                    Text("Today")
                }
                .font(Theme.font(.caption2)).foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
        }
    }
}

private struct AssetForm: View {
    let repository: Repository
    let isNew: Bool
    @State private var draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var asset: Asset
    @Kept private var amount: String
    @Kept private var day: Date
    @Kept private var note: String
    @State private var confirmsDelete = false
    @State private var issue: FormIssue?

    init(repository: Repository, asset: Asset, isNew: Bool) {
        self.repository = repository; self.isNew = isNew
        let draft = FormDraft("asset", isNew ? nil : asset.id.uuidString, of: isNew ? nil : asset, in: repository.defaults)
        _draft = State(initialValue: draft)
        _amount = Kept("", "amount", draft)
        _day = Kept(.now, "day", draft)
        _asset = Kept(asset, "asset", draft)
        _note = Kept(asset.note ?? "", "note", draft)
    }

    var body: some View {
        NavigationStack {
            Form(issue: $issue) {
                KindSelector("Kind", selection: $asset.isDebt, options: [false, true]) { $0 ? "I owe it" : "I own it" }
                Section {
                    ClearableTextField(title: "Name", text: $asset.name)
                    ClearableTextField(title: "Note (optional)", text: $note, axis: .vertical)
                } footer: { FormFooterNote(text: "For things no account in Trekk holds, such as a car, a house or a car loan.") }
                .listRowBackground(Theme.card)
                Section {
                    MoneyField(text: $amount).formField(.amount, $issue, amount)
                    DatePicker("On", selection: $day, displayedComponents: .date)
                        .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                } header: { Text(asset.values.isEmpty ? "Value" : "New value").foregroundStyle(Theme.muted) } footer: {
                    FormFooterNote(text: "A value counts from its date until the next one. Add older values to see them in the line over time.")
                }
                .listRowBackground(Theme.card)
                if !asset.values.isEmpty {
                    Section("Earlier values") {
                        ForEach(asset.values.reversed(), id: \.date) { value in
                            HStack {
                                LabeledContent(ReportPeriod.text(value.date, "d MMM yyyy"), value: Money.format(value.amountSen))
                                Button { asset.values.removeAll { $0 == value } } label: { TrekkGlyph("minus.circle").foregroundStyle(Theme.error) }
                                    .buttonStyle(.press)
                                    .accessibilityLabel("Remove the value of \(ReportPeriod.text(value.date, "d MMM yyyy"))")
                            }
                        }
                    }
                    .listRowBackground(Theme.card)
                }
                if !isNew {
                    Section { Button("Delete", role: .destructive) { confirmsDelete = true }.frame(maxWidth: .infinity) }.listRowBackground(Theme.card)
                }
            }
            .tint(Theme.amber)
            .themedForm()
            .navigationTitle(isNew ? "New item" : "Edit item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss.discarding(draft) } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
            .alert("Delete \(asset.name)?", isPresented: $confirmsDelete) {
                Button("Delete", role: .destructive) { write { try repository.deleteItem(asset.id) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("It and its values are removed from your net worth.") }
        }
        .ends(draft)
    }

    private func save() {
        var asset = asset
        asset.name = asset.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        asset.note = note.isEmpty ? nil : note
        if !amount.trimmingCharacters(in: .whitespaces).isEmpty {
            switch Money.parseBalance(amount) {
            case .failure(let error): issue = FormIssue(.amount, message(for: error)); return
            case .success(let sen) where sen < 0: issue = FormIssue(.amount, "Enter a value of RM0.00 or more, and choose \"I owe it\" for a debt."); return
            case .success(let sen): asset.set(sen, on: day)
            }
        }
        write { try repository.save(asset) }
    }

    private func write(_ change: () throws -> Void) {
        do { try change(); dismiss() } catch { issue = FormIssue(error) }
    }
}
