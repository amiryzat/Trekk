import SwiftData
import SwiftUI

struct RecurringTransactionsView: View {
    let repository: Repository
    @Query private var models: [RecurringTransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var form: RecurringTransaction?
    @State private var errorMessage: String?

    private var items: [RecurringTransaction] { models.map(\.value).sorted { $0.nextDueDate < $1.nextDueDate } }
    private var accounts: [Account] { accountModels.map(\.value).inOrder }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    var body: some View {
        List {
            SubscriptionCards(repository: repository, accounts: accounts, categories: categories)
            SubscriptionCards(repository: repository, accounts: accounts, categories: categories, bills: true)
            if items.isEmpty {
                ContentUnavailableView("No recurring transactions", systemImage: "calendar.badge.clock", description: Text("Add a salary, a transfer or anything else that repeats.").foregroundStyle(Theme.muted))
                    .belowCards()
                    .cardListRow()
            }
            ForEach(items) { item in
                Button { form = item } label: { row(item) }.buttonStyle(.press).cardListRow()
            }
            .onDelete { offsets in
                for index in offsets { do { try repository.deleteRecurringTransaction(id: items[index].id) } catch { errorMessage = userMessage(for: error) } }
            }
        }
        .listStyle(.plain).themedScroll().navigationTitle("Recurring")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { form = newItem() } label: { Label("Add recurring transaction", systemImage: "plus") }.disabled(accounts.isEmpty) } }
        .sheet(item: $form) { item in
            RecurringFormView(repository: repository, accounts: accounts, categories: categories, item: item, editing: items.contains { $0.id == item.id })
        }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }
    private func row(_ item: RecurringTransaction) -> some View {
        let from = name(item.accountID), to = name(item.extra.destinationAccountID)
        let transfer = item.type == .transfer
        let next = "Next: \(item.nextDueDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: Ledger.timeZone)))"
        let state = !item.isRunning ? "Paused" : transfer && to == nil ? "Choose an account" : next
        return CardRow(symbol: item.type == .income ? "arrow.down.circle" : transfer ? "arrow.left.arrow.right" : "arrow.triangle.2.circlepath",
                       highlighted: item.type == .income,
                       title: item.merchant ?? (transfer ? "\(from ?? "Unknown account") → \(to ?? "Unknown account")" : item.type.rawValue.capitalized),
                       subtitle: [item.isPlainMonthly ? nil : item.cycle?.title, state].compactMap { $0 }.joined(separator: " · "),
                       amount: Money.format(item.amountSen), caption: transfer ? "Transfer" : from,
                       titleScale: transfer ? 0.8 : 1)
    }

    private func name(_ id: UUID?) -> String? { accounts.first { $0.id == id }?.name }

    private func newItem() -> RecurringTransaction? {
        accounts.first.map {
            var item = RecurringTransaction(id: UUID(), type: .expense, amountSen: 0, accountID: $0.id, dayOfMonth: 1, nextDueDate: .now,
                                            isActive: true, createdAt: .now, updatedAt: .now)
            item.setRunning(true)
            return item
        }
    }
}

private struct RecurringFormView: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    let editing: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var item: RecurringTransaction
    @State private var cycle: RepeatCycle
    /// 1 = Monday to 7 = Sunday.
    @State private var days: Set<Int>
    @State private var paused: Bool
    @State private var amountText: String
    @State private var merchant: String
    @State private var note: String
    @State private var errorMessage: String?

    init(repository: Repository, accounts: [Account], categories: [Category], item: RecurringTransaction, editing: Bool) {
        self.repository = repository; self.accounts = accounts; self.categories = categories; self.editing = editing
        _item = State(initialValue: item)
        _cycle = State(initialValue: item.cycle ?? .monthly)
        _days = State(initialValue: Set(1...7).subtracting(item.extra.skipDays ?? []))
        _paused = State(initialValue: !item.isRunning)
        _amountText = State(initialValue: editing ? Money.plain(item.amountSen) : "")
        _merchant = State(initialValue: item.merchant ?? "")
        _note = State(initialValue: item.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $item.type) {
                        Text("Expense").tag(TransactionType.expense); Text("Income").tag(TransactionType.income); Text("Transfer").tag(TransactionType.transfer)
                    }.pickerStyle(.segmented)
                    MoneyField(title: "Amount", text: $amountText)
                    Picker("Repeat", selection: $cycle) { ForEach(RepeatCycle.allCases, id: \.self) { Text($0.title).tag($0) } }
                    if cycle == .daily { dayPicker }
                    DatePicker(editing ? "Next date" : "First date", selection: $item.nextDueDate,
                               in: min(item.nextDueDate, Ledger.calendar.startOfDay(for: .now))..., displayedComponents: .date)
                        .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                    Picker(item.type == .transfer ? "From" : "Account", selection: $item.accountID) { ForEach(accounts) { Text($0.name).tag($0.id) } }
                    if item.type == .transfer {
                        Picker("To", selection: destination) {
                            Text("Choose…").tag(UUID?.none); ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    } else {
                        Picker("Category", selection: $item.categoryID) {
                            Text("None").tag(UUID?.none); ForEach(categories) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    }
                }.listRowBackground(Theme.card)
                Section("Details") { ClearableTextField(title: "Name", text: $merchant); ClearableTextField(title: "Note (optional)", text: $note) }.listRowBackground(Theme.card)
                if editing {
                    Section { Toggle("Paused", isOn: $paused).tint(Theme.controlAccent) } footer: {
                        Text("Nothing is recorded while it is paused, or for that time afterwards.").foregroundStyle(Theme.muted)
                    }.listRowBackground(Theme.card)
                }
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }.themedForm().tint(Theme.amber).navigationTitle(editing ? "Edit recurring" : "New recurring")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                }
        }
    }

    /// An account that is gone reads as none.
    private var destination: Binding<UUID?> {
        Binding(get: { accounts.first { $0.id == item.extra.destinationAccountID }?.id }, set: { item.extra.destinationAccountID = $0 })
    }

    private var dayPicker: some View {
        HStack(spacing: 6) {
            ForEach(Array(zip(1...7, ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])), id: \.0) { day, name in
                let on = days.contains(day)
                Button {
                    // At least one day has to stay.
                    if !on { days.insert(day) } else if days.count > 1 { days.remove(day) }
                } label: {
                    Text(name)
                        .font(Theme.font(.caption, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Theme.onAction : Theme.muted)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Theme.actionFill : Theme.raised, in: .rect(cornerRadius: 10))
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func save() {
        switch Money.parse(amountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            var saved = item
            saved.amountSen = sen
            saved.merchant = merchant; saved.note = note
            saved.extra.cycle = cycle.rawValue
            saved.extra.skipDays = cycle == .daily ? Set(1...7).subtracting(days).sorted() : nil
            saved.extra.destinationAccountID = destination.wrappedValue
            do {
                try repository.saveRecurring(saved, running: !paused)
                try repository.generateDueRecurringTransactions(); dismiss()
            } catch { errorMessage = userMessage(for: error) }
        }
    }
}
