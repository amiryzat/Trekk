import SwiftData
import SwiftUI

struct TripsView: View {
    let repository: Repository

    @Query private var items: [ItemModel]
    @Query private var transactionModels: [TransactionModel]
    @State private var adding = false

    var body: some View {
        let now = Date.now
        let trips = Trip.sorted(items.values(Trip.self), on: now)
        let rows = transactionModels.map(\.value)
        List {
            ForEach(trips) { trip in
                let spent = rows.reduce(0) { trip.contains($1) ? $0 + $1.spendingSen : $0 }
                let phase = trip.phase(on: now)
                NavigationLink { TripView(repository: repository, tripID: trip.id) } label: {
                    CardRow(symbol: "airplane", highlighted: phase == .running, title: trip.name, subtitle: trip.dates,
                            amount: Money.format(spent), caption: phase == .running ? "now" : phase == .upcoming ? "coming up" : nil)
                }
                .buttonStyle(.press)
                .cardListRow()
            }
        }
        .listStyle(.plain)
        .navigationTitle("Trips")
        .navigationLinkIndicatorVisibility(.hidden)
        .themedScroll()
        .emptyPage(trips.isEmpty, "No trips yet", systemImage: "airplane")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Add trip", systemImage: "plus") { adding = true } } }
        .sheet(isPresented: $adding) { TripForm(repository: repository, trip: nil) }
    }
}

private extension Trip {
    var dates: String { days == 1 ? PayLaterFormat.dayYear(start) : "\(PayLaterFormat.day(start)) – \(PayLaterFormat.dayYear(end))" }
}

private struct TripView: View {
    let repository: Repository
    let tripID: UUID

    @Environment(\.dismiss) private var dismiss
    @Query private var items: [ItemModel]
    @Query private var transactionModels: [TransactionModel]
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var editing = false
    @State private var choosing = false
    @State private var deleting = false
    @State private var openRow: Transaction?
    @State private var choice = RingChoice()
    @State private var errorMessage: String?

    var body: some View {
        let trip = items.first { $0.id == tripID }?.value(Trip.self)
        let all = transactionModels.map(\.value)
        let rows = trip.map { trip in all.filter(trip.contains) } ?? []
        let spent = rows.reduce(0) { $0 + $1.spendingSen }
        List {
            if let trip {
                summary(trip, spent)
                let slices = Ledger.categorySpending(for: rows, categories: categoryModels.map(\.value)).slices
                if !slices.isEmpty { Section { categories(slices, spent) } header: { Text("By category").foregroundStyle(Theme.muted).cardAlignedHeader() } }
                Button { choosing = true } label: {
                    CardRow(symbol: "checklist", title: "Choose what counts", subtitle: "Leave a payment out, or add one from before or after")
                }
                .buttonStyle(.press)
                .cardListRow()
                if rows.isEmpty {
                    Text("No spending in these dates yet.").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .cardListRow()
                }
                ForEach(Ledger.groupedByDay(rows)) { group in
                    Section { day(group, trip) } header: {
                        HStack {
                            Text(group.day.formatted(Date.FormatStyle(timeZone: Ledger.timeZone).weekday(.wide).day().month(.abbreviated).locale(PayLaterFormat.locale))).foregroundStyle(Theme.muted)
                            Spacer()
                            Text(Money.format(group.transactions.reduce(0) { $0 + $1.spendingSen })).foregroundStyle(Theme.muted)
                        }
                        .cardAlignedHeader()
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(trip?.name ?? "")
        .themedScroll()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Options", systemImage: "ellipsis") {
                    Button("Edit", systemImage: "pencil") { editing = true }
                    Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
                }
            }
        }
        .onChange(of: trip == nil) { _, gone in if gone { dismiss() } }
        .sheet(isPresented: $editing) { TripForm(repository: repository, trip: trip) }
        .sheet(item: $openRow) { row in
            TransactionFormView(repository: repository, accounts: accountModels.map(\.value), categories: categoryModels.map(\.value), editing: row)
        }
        .navigationDestination(isPresented: $choosing) {
            if let trip {
                SpendingPicker(title: "What counts", rows: all.filter { $0.spendingSen != 0 }, first: ("During the trip", { trip.covers($0) || trip.contains($0) }),
                               isOn: trip.contains) { row in set(row, !trip.contains(row)) }
            }
        }
        .confirmationDialog("Delete this trip?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete trip", role: .destructive) { run { try repository.deleteItem(tripID) } }
        } message: { Text("Your transactions stay.") }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func summary(_ trip: Trip, _ spent: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(trip.dates).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            HStack(alignment: .top, spacing: 12) {
                PeopleFigure(title: "Spent", sen: spent)
                PeopleFigure(title: "Average a day", sen: spent / trip.countedDays(on: .now))
                if let budget = trip.budgetSen {
                    PeopleFigure(title: spent > budget ? "Over budget" : "Left", sen: abs(budget - spent), color: spent > budget ? Theme.warning : Theme.income)
                }
            }
            if let budget = trip.budgetSen {
                ProgressView(value: Double(min(max(spent, 0), budget)), total: Double(budget))
                    .tint(spent > budget ? Theme.expenseIcon : Theme.controlAccent)
                    .accessibilityHidden(true)
                Text("Budget \(Money.format(budget))").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
        }
        .padding(18)
        .card(radius: 22)
        .cardListRow()
    }

    private func categories(_ slices: [CategorySpend], _ spent: Int) -> some View {
        let values = categoryModels.map(\.value)
        let most = max(slices.map(\.amountSen).max() ?? 1, 1)
        return VStack(spacing: 14) {
            CategoryRing(parts: slices, categories: values, title: "Spent", totalSen: spent, choice: choice, isLarge: true).padding(.bottom, 4)
            ForEach(slices) { slice in
                VStack(spacing: 6) {
                    HStack {
                        Text(slice.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(Money.format(slice.amountSen)).fontWeight(.semibold)
                    }
                    .font(Theme.font(.subheadline)).foregroundStyle(Theme.text)
                    ProgressView(value: Double(slice.amountSen), total: Double(most))
                        .tint(Theme.chartColor(of: slice, in: values))
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(18)
        .card(radius: 22)
        .cardListRow()
    }

    private func day(_ group: DayGroup, _ trip: Trip) -> some View {
        VStack(spacing: 0) {
            ForEach(group.transactions) { row in
                if row.id != group.transactions.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 52) }
                HoldRow { openRow = row } label: {
                    TransactionRow(transaction: row, accounts: accountModels.map(\.value), categories: categoryModels.map(\.value), grouped: true, compact: true, smallText: true)
                } menu: {
                    Button("Leave out of trip", systemImage: "minus.circle") { set(row, false) }
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(row) }
                }
                .swipeToDelete(inCard: true) { delete(row) }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 6)
        .rowsCard()
        .cardListRow()
    }

    private func delete(_ row: Transaction) { run { try repository.deleteTransaction(id: row.id) } }
    private func set(_ row: Transaction, _ included: Bool) {
        run {
            // Read again: it may have changed on another phone.
            guard var trip = try repository.items(Trip.self).first(where: { $0.id == tripID }) else { throw RepositoryError.notFound }
            trip.set(row, included: included)
            try repository.save(trip)
        }
    }
    private func run(_ action: () throws -> Void) { do { try action() } catch { errorMessage = userMessage(for: error) } }
}

/// Payments to tick, newest first. `first` picks the ones shown on top under their own title.
struct SpendingPicker: View {
    let title: String
    let rows: [Transaction]
    var first: (title: String, holds: (Transaction) -> Bool)?
    let isOn: (Transaction) -> Bool
    let onTap: (Transaction) -> Void

    private static let limit = 50
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query(sort: \CategoryModel.name) private var categoryModels: [CategoryModel]
    @State private var search = ""

    var body: some View {
        let accounts = accountModels.map(\.value), categories = categoryModels.map(\.value)
        let found = Ledger.filter(rows, query: search, dateRange: nil, accounts: accounts, categories: categories)
            .sorted { ($0.occurredAt ?? .distantPast) > ($1.occurredAt ?? .distantPast) }
        let top = found.filter { first?.holds($0) == true }
        let rest = found.filter { first?.holds($0) != true }
        List {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                ClearableTextField(title: "Search", text: $search)
            }
            .padding(14)
            .card(radius: 24)
            .cardListRow()
            if let first, !top.isEmpty { Section { card(top, accounts, categories) } header: { Text(first.title).foregroundStyle(Theme.muted).cardAlignedHeader() } }
            if !rest.isEmpty {
                Section { card(Array(rest.prefix(Self.limit)), accounts, categories) } header: {
                    if first != nil { Text("Other payments").foregroundStyle(Theme.muted).cardAlignedHeader() }
                }
            }
            if found.isEmpty { Text("No payments found").font(Theme.font(.subheadline)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity).cardListRow() }
            if rest.count > Self.limit { Text("Search to find older ones.").font(Theme.font(.caption)).foregroundStyle(Theme.muted).cardListRow() }
        }
        .listStyle(.plain)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .themedScroll()
    }

    private func card(_ rows: [Transaction], _ accounts: [Account], _ categories: [Category]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(rows) { row in
                let on = isOn(row)
                if row.id != rows.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 36) }
                Button { onTap(row) } label: {
                    HStack(spacing: 10) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 20)).foregroundStyle(on ? Theme.controlAccent : Theme.muted)
                        TransactionRow(transaction: row, accounts: accounts, categories: categories, showDate: true, grouped: true, compact: true, smallText: true)
                    }
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .card(radius: 24)
        .cardListRow()
    }
}

private struct TripForm: View {
    let repository: Repository
    let trip: Trip?

    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var name: String
    @Kept private var start: Date
    @Kept private var end: Date
    @Kept private var budgetText: String
    @State private var errorMessage: String?

    init(repository: Repository, trip: Trip?) {
        self.repository = repository
        self.trip = trip
        let draft = FormDraft("trip", trip?.id.uuidString, of: trip, in: repository.defaults)
        self.draft = draft
        _name = Kept(trip?.name ?? "", "name", draft)
        _start = Kept(trip?.start ?? Ledger.calendar.startOfDay(for: .now), "start", draft)
        _end = Kept(trip?.end ?? Ledger.calendar.startOfDay(for: .now), "end", draft)
        _budgetText = Kept(moneyText(trip?.budgetSen), "budgetText", draft)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ClearableTextField(title: "Name", text: $name)
                    DatePicker("First day", selection: $start, displayedComponents: .date)
                        .onChange(of: start) { if end < start { end = start } }
                    DatePicker("Last day", selection: $end, in: start..., displayedComponents: .date)
                }
                .environment(\.calendar, Ledger.calendar)
                .environment(\.timeZone, Ledger.timeZone)
                .listRowBackground(Theme.card)
                Section("Budget (optional)") { MoneyField(title: "Budget", text: $budgetText) }.listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }
            .themedForm()
            .tint(Theme.amber)
            .navigationTitle(trip == nil ? "New trip" : "Edit trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
        }
        .ends(draft)
    }

    private func save() {
        guard let budget = optionalSen(budgetText) else { errorMessage = "Enter a valid budget."; return }
        do {
            // What was left out or added stays, also when it changed while the form was open.
            var saved = try trip.flatMap { old in try repository.items(Trip.self).first { $0.id == old.id } } ?? Trip(name: "", start: start, end: end)
            saved.name = try repository.validName(name, existing: [])
            saved.start = Ledger.calendar.startOfDay(for: start)
            saved.end = Ledger.calendar.startOfDay(for: max(start, end))
            saved.budgetSen = budget > 0 ? budget : nil
            try repository.save(saved)
            dismiss()
        } catch { errorMessage = userMessage(for: error) }
    }
}
