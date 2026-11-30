import SwiftData
import SwiftUI

struct RecurringTransactionsView: View {
    let repository: Repository
    @Query private var models: [RecurringTransactionModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var showingAdd = false
    @State private var errorMessage: String?

    private var items: [RecurringTransaction] { models.map(\.value).sorted { $0.nextDueDate < $1.nextDueDate } }
    private var accounts: [Account] { accountModels.map(\.value).sorted { $0.name < $1.name } }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    var body: some View {
        List {
            if items.isEmpty {
                ContentUnavailableView("No recurring transactions", systemImage: "calendar.badge.clock", description: Text("Add monthly salary, subscriptions or bills."))
                    .cardListRow()
            }
            ForEach(items) { item in
                CardRow(symbol: item.type == .income ? "arrow.down.circle" : "arrow.triangle.2.circlepath",
                        highlighted: item.type == .income,
                        title: item.merchant ?? item.type.rawValue.capitalized,
                        subtitle: "Next: \(item.nextDueDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: Ledger.timeZone)))",
                        amount: Money.format(item.amountSen), caption: accounts.first { $0.id == item.accountID }?.name)
                    .cardListRow()
            }
            .onDelete { offsets in
                for index in offsets { do { try repository.deleteRecurringTransaction(id: items[index].id) } catch { errorMessage = userMessage(for: error) } }
            }
        }
        .listStyle(.plain).themedScroll().navigationTitle("Recurring")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { showingAdd = true } label: { Label("Add recurring transaction", systemImage: "plus") }.disabled(accounts.isEmpty) } }
        .sheet(isPresented: $showingAdd) { RecurringFormView(repository: repository, accounts: accounts, categories: categories) }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }
}

private struct RecurringFormView: View {
    let repository: Repository
    let accounts: [Account]
    let categories: [Category]
    @Environment(\.dismiss) private var dismiss
    @State private var type: TransactionType = .expense
    @State private var amountText = ""
    @State private var accountID: UUID?
    @State private var categoryID: UUID?
    @State private var merchant = ""
    @State private var note = ""
    @State private var firstDate = Date.now
    @State private var errorMessage: String?

    init(repository: Repository, accounts: [Account], categories: [Category]) {
        self.repository = repository; self.accounts = accounts; self.categories = categories
        _accountID = State(initialValue: accounts.first?.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $type) {
                        Text("Expense").tag(TransactionType.expense); Text("Income").tag(TransactionType.income)
                    }.pickerStyle(.segmented)
                    TextField("Amount (RM)", text: $amountText).keyboardType(.decimalPad)
                        .onChange(of: amountText) { _, value in let limited = Money.limitDecimals(value); if limited != value { amountText = limited } }
                    DatePicker("First date", selection: $firstDate,
                               in: Ledger.calendar.startOfDay(for: .now)..., displayedComponents: .date)
                        .environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                    Picker("Account", selection: $accountID) { ForEach(accounts) { Text($0.name).tag(UUID?.some($0.id)) } }
                    Picker("Category", selection: $categoryID) {
                        Text("None").tag(UUID?.none); ForEach(categories) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                }.listRowBackground(Theme.card)
                Section("Details") { TextField("Name", text: $merchant); TextField("Note (optional)", text: $note) }.listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(.red) }.listRowBackground(Theme.card) }
            }.themedForm().tint(Theme.amber).navigationTitle("New recurring")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                }
        }
    }

    private func save() {
        guard let accountID else { errorMessage = "Choose an account."; return }
        switch Money.parse(amountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            do {
                try repository.createRecurringTransaction(type: type, amountSen: sen, accountID: accountID,
                    categoryID: categoryID, merchant: merchant, note: note, firstDueDate: firstDate)
                try repository.generateDueRecurringTransactions(); dismiss()
            } catch { errorMessage = userMessage(for: error) }
        }
    }
}
