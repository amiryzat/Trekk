import SwiftData
import SwiftUI

struct GoalsView: View {
    let repository: Repository
    @Query private var budgetModels: [BudgetModel]
    @Query private var goalModels: [SavingsGoalModel]
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Query private var transactionModels: [TransactionModel]
    @State private var editingBudget: Budget?
    @State private var editingGoal: SavingsGoal?
    @State private var showingAddBudget = false
    @State private var showingAddGoal = false
    @State private var addingToGoal: SavingsGoal?
    @State private var addAmountText = ""
    @State private var errorMessage: String?

    private var budgets: [Budget] { budgetModels.map(\.value).sorted { title(for: $0) < title(for: $1) } }
    private var goals: [SavingsGoal] { goalModels.map(\.value).sorted { $0.name < $1.name } }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }
    private var transactions: [Transaction] { transactionModels.map(\.value) }

    var body: some View {
        NavigationStack {
            List {
                SubscriptionCards(repository: repository, accounts: accountModels.map(\.value), categories: categories)
                if budgets.isEmpty && goals.isEmpty {
                    ContentUnavailableView("No budgets or goals", systemImage: "target",
                                           description: Text("Add a monthly budget or savings goal."))
                        .cardListRow()
                }
                if !budgets.isEmpty {
                    Section("Monthly Budgets") {
                        ForEach(budgets) { budget in
                            Button { editingBudget = budget } label: {
                                BudgetProgressCard(title: title(for: budget), spentSen: spent(for: budget), limitSen: budget.limitSen)
                            }.buttonStyle(.plain).cardListRow()
                        }.onDelete(perform: deleteBudgets)
                    }
                }
                if !goals.isEmpty {
                    Section("Savings Goals") {
                        ForEach(goals) { goal in
                            GoalProgressCard(goal: goal) { addAmountText = ""; addingToGoal = goal }
                                .contentShape(Rectangle())
                                .onTapGesture { editingGoal = goal }
                                .accessibilityAddTraits(.isButton)
                                .cardListRow()
                        }.onDelete(perform: deleteGoals)
                    }
                }
            }
            .listStyle(.plain).themedScroll().navigationTitle("Goals")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Add Budget", systemImage: "gauge") { showingAddBudget = true }
                        Button("Add Savings Goal", systemImage: "target") { showingAddGoal = true }
                    } label: { Label("Add", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $showingAddBudget) { BudgetFormView(repository: repository, categories: categories, budget: nil) }
            .sheet(item: $editingBudget) { BudgetFormView(repository: repository, categories: categories, budget: $0) }
            .sheet(isPresented: $showingAddGoal) { GoalFormView(repository: repository, goal: nil) }
            .sheet(item: $editingGoal) { GoalFormView(repository: repository, goal: $0) }
            .alert("Add to \(addingToGoal?.name ?? "goal")", isPresented: Binding(get: { addingToGoal != nil }, set: { if !$0 { addingToGoal = nil } })) {
                TextField("Amount (RM)", text: $addAmountText).keyboardType(.decimalPad)
                    .onChange(of: addAmountText) { _, value in let limited = Money.limitDecimals(value); if limited != value { addAmountText = limited } }
                Button("Add") { addToGoal() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("This is added to what you've already saved.") }
            .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func title(for budget: Budget) -> String {
        budget.categoryID.flatMap { id in categories.first { $0.id == id }?.name } ?? "Overall budget"
    }

    private func spent(for budget: Budget) -> Int {
        let scoped = budget.categoryID.map { id in transactions.filter { $0.categoryID == id } } ?? transactions
        return Ledger.totals(for: scoped, inMonthOf: .now).spendingSen
    }

    private func addToGoal() {
        guard let goal = addingToGoal else { return }
        switch Money.parse(addAmountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            do { try repository.addToGoal(id: goal.id, amountSen: sen) } catch { errorMessage = userMessage(for: error) }
        }
    }

    private func deleteBudgets(_ offsets: IndexSet) {
        for index in offsets { do { try repository.deleteBudget(id: budgets[index].id) } catch { errorMessage = userMessage(for: error) } }
    }

    private func deleteGoals(_ offsets: IndexSet) {
        for index in offsets { do { try repository.deleteGoal(id: goals[index].id) } catch { errorMessage = userMessage(for: error) } }
    }
}

private struct BudgetProgressCard: View {
    let title: String
    let spentSen: Int
    let limitSen: Int
    private var percentage: Int { max(0, spentSen * 100 / limitSen) }
    private var progress: CGFloat { min(max(CGFloat(spentSen) / CGFloat(limitSen), 0), 1) }
    private var overBudget: Bool { spentSen > limitSen }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(title, systemImage: "gauge")
                    .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Text("\(percentage)%")
                    .font(Theme.font(.caption, weight: .semibold))
                    .foregroundStyle(overBudget ? Theme.burntOrange : Theme.apricot)
            }
            ProgressTrack(progress: progress, color: overBudget ? Theme.burntOrange : Theme.amber)
                .animation(.easeOut(duration: 0.4), value: spentSen)
            HStack {
                Text("Spent \(Money.format(spentSen))")
                Spacer()
                Text("Limit \(Money.format(limitSen))")
            }.font(Theme.font(.caption)).foregroundStyle(Theme.muted)
        }.padding(16).card(radius: 18)
    }
}

private struct GoalProgressCard: View {
    let goal: SavingsGoal
    let onAdd: () -> Void
    private var percentage: Int { goal.savedSen * 100 / goal.targetSen }
    private var progress: CGFloat { min(max(CGFloat(goal.savedSen) / CGFloat(goal.targetSen), 0), 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(goal.name, systemImage: "target")
                    .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Text("\(percentage)%")
                    .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.income)
                Button(action: onAdd) {
                    Label("Add", systemImage: "plus")
                        .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.apricot)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.raised, in: .capsule)
                }.buttonStyle(.plain)
            }
            ProgressTrack(progress: progress, color: Theme.income)
                .animation(.easeOut(duration: 0.4), value: goal.savedSen)
            HStack {
                Text("Saved \(Money.format(goal.savedSen))")
                Spacer()
                Text("Goal \(Money.format(goal.targetSen))")
            }.font(Theme.font(.caption)).foregroundStyle(Theme.muted)
        }.padding(16).card(radius: 18)
    }
}

private struct ProgressTrack: View {
    let progress: CGFloat
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.raised)
                Capsule().fill(color).frame(width: proxy.size.width * progress)
            }
        }.frame(height: 8)
    }
}

private struct BudgetFormView: View {
    let repository: Repository
    let categories: [Category]
    let budget: Budget?
    @Environment(\.dismiss) private var dismiss
    @State private var categoryID: UUID?
    @State private var amountText: String
    @State private var errorMessage: String?

    init(repository: Repository, categories: [Category], budget: Budget?) {
        self.repository = repository; self.categories = categories; self.budget = budget
        _categoryID = State(initialValue: budget?.categoryID)
        _amountText = State(initialValue: budget.map { Money.plain($0.limitSen) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Applies to", selection: $categoryID) {
                        Text("All spending").tag(UUID?.none)
                        ForEach(categories) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    MoneyField(title: "Monthly limit", text: $amountText)
                }.listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(.red) }.listRowBackground(Theme.card) }
            }.themedForm().tint(Theme.amber).navigationTitle(budget == nil ? "New budget" : "Edit budget")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                }
        }
    }

    private func save() {
        switch Money.parse(amountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            do {
                try repository.setBudget(categoryID: categoryID, limitSen: sen)
                if let budget, budget.categoryID != categoryID { try repository.deleteBudget(id: budget.id) }
                dismiss()
            } catch { errorMessage = userMessage(for: error) }
        }
    }
}

private struct GoalFormView: View {
    let repository: Repository
    let goal: SavingsGoal?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var targetText: String
    @State private var savedText: String
    @State private var errorMessage: String?

    init(repository: Repository, goal: SavingsGoal?) {
        self.repository = repository; self.goal = goal
        _name = State(initialValue: goal?.name ?? "")
        _targetText = State(initialValue: goal.map { Money.plain($0.targetSen) } ?? "")
        _savedText = State(initialValue: goal.map { Money.plain($0.savedSen) } ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ClearableTextField(title: "Goal name", text: $name)
                    MoneyField(title: "Target", text: $targetText)
                    MoneyField(title: "Already saved", text: $savedText)
                }.listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(.red) }.listRowBackground(Theme.card) }
            }.themedForm().tint(Theme.amber).navigationTitle(goal == nil ? "New goal" : "Edit goal")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                }
        }
    }

    private func save() {
        guard case .success(let target) = Money.parse(targetText) else { errorMessage = "Enter a valid target."; return }
        let saved: Int
        if savedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { saved = 0 }
        else if case .success(let value) = Money.parseBalance(savedText), value >= 0 { saved = value }
        else { errorMessage = "Enter a valid saved amount."; return }
        do {
            try repository.saveGoal(id: goal?.id, name: name, targetSen: target, savedSen: saved)
            dismiss()
        } catch { errorMessage = userMessage(for: error) }
    }
}
