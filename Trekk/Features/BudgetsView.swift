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
                                           description: Text("Add a monthly budget or savings goal.").foregroundStyle(Theme.muted))
                        .belowCards()
                        .cardListRow()
                }
                if !budgets.isEmpty {
                    Section(budgets.allSatisfy { $0.extra.period == .monthly } ? "Monthly Budgets" : "Budgets") {
                        ForEach(budgets) { budget in
                            Button { editingBudget = budget } label: {
                                BudgetProgressCard(title: title(for: budget), status: BudgetPlan.status(of: budget, on: .now, transactions: transactions))
                            }.buttonStyle(.press).cardListRow()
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
    let status: BudgetStatus
    private var spentSen: Int { status.spentSen }
    private var limitSen: Int { status.limitSen }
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
            ProgressTrack(progress: progress, color: overBudget ? Theme.expenseIcon : Theme.controlAccent)
                .animation(.easeOut(duration: 0.4), value: spentSen)
            HStack {
                Text("Spent \(Money.format(spentSen))")
                Spacer()
                Text("Limit \(Money.format(limitSen))")
            }.font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            Text(status.note).font(Theme.font(.caption)).foregroundStyle(overBudget ? Theme.burntOrange : Theme.muted)
        }.padding(16).card(radius: 18)
    }
}

private struct GoalProgressCard: View {
    let goal: SavingsGoal
    let onAdd: () -> Void
    private var percentage: Int { goal.savedSen * 100 / goal.targetSen }
    /// Only for a goal with a deadline or automatic saving.
    private var notes: [String] {
        guard goal.extra != GoalExtra() else { return [] }
        if goal.savedSen >= goal.targetSen { return ["Reached"] }
        var notes: [String] = []
        if let deadline = goal.extra.deadline { notes.append(deadlineNote(targetSen: goal.targetSen, savedSen: goal.savedSen, deadline: deadline)) }
        if let sen = goal.extra.autoSen, let cycle = goal.extra.autoCycle.flatMap(RepeatCycle.init), let next = goal.extra.autoNext {
            notes.append("Adds \(Money.format(sen)) \(cycle.title.lowercased()) · next \(PayLaterFormat.dayYear(next))")
        }
        return notes
    }
    private var progress: CGFloat { min(max(CGFloat(goal.savedSen) / CGFloat(goal.targetSen), 0), 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(goal.name, systemImage: "target")
                    .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Text("\(percentage)%")
                    .font(Theme.font(.caption, weight: .semibold)).foregroundStyle(Theme.income)
                AddPill(action: onAdd)
            }
            ProgressTrack(progress: progress, color: Theme.income)
                .animation(.easeOut(duration: 0.4), value: goal.savedSen)
            HStack {
                Text("Saved \(Money.format(goal.savedSen))")
                Spacer()
                Text("Goal \(Money.format(goal.targetSen))")
            }.font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            ForEach(notes, id: \.self) { Text($0).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
        }.padding(16).card(radius: 18)
    }
}

private func deadlineNote(targetSen: Int, savedSen: Int, deadline: Date) -> String {
    let day = PayLaterFormat.dayYear(deadline)
    if deadline < Ledger.calendar.startOfDay(for: .now) { return "The deadline was \(day)" }
    if GoalPlan.monthsLeft(until: deadline, from: .now) == 1 { return "\(Money.format(targetSen - savedSen)) to go by \(day)" }
    return "\(Money.format(GoalPlan.monthlySen(targetSen: targetSen, savedSen: savedSen, deadline: deadline, from: .now))) a month to get there by \(day)"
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
    @State private var period: RepeatCycle
    @State private var days: Set<Int>
    @AppStorage(BudgetAlerts.enabledKey) private var alerts = true
    @State private var errorMessage: String?

    init(repository: Repository, categories: [Category], budget: Budget?) {
        self.repository = repository; self.categories = categories; self.budget = budget
        _categoryID = State(initialValue: budget?.categoryID)
        _amountText = State(initialValue: budget.map { Money.plain($0.limitSen) } ?? "")
        _period = State(initialValue: budget?.extra.period ?? .monthly)
        _days = State(initialValue: Set(budget?.extra.days ?? Array(1...7)))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Applies to", selection: $categoryID) {
                        Text("All spending").tag(UUID?.none)
                        ForEach(categories) { Text($0.name).tag(UUID?.some($0.id)) }
                    }
                    MoneyField(title: period == .fortnightly ? "2-week limit" : "\(period.title) limit", text: $amountText)
                }.listRowBackground(Theme.card)
                Section {
                    Picker("Period", selection: $period) { ForEach(BudgetExtra.periods, id: \.self) { Text($0.title).tag($0) } }
                    if period == .daily { WeekdayRow(days: $days) }
                } footer: {
                    if period == .daily { Text("Only spending on these days counts.").font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
                }.listRowBackground(Theme.card)
                Section {
                    Toggle("Budget alerts", isOn: $alerts).tint(Theme.controlAccent)
                } footer: {
                    Text("At 80%, 95% and 100%, for all your budgets on this phone.").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }.listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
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
                try repository.setBudget(categoryID: categoryID, limitSen: sen, extra: BudgetExtra(period: period, days: days.sorted()))
                if let budget, budget.categoryID != categoryID { try repository.deleteBudget(id: budget.id) }
                dismiss()
            } catch { errorMessage = userMessage(for: error) }
        }
    }
}

/// The days of the week as seven buttons, 1 = Monday to 7 = Sunday. The last one can't be switched off.
struct WeekdayRow: View {
    @Binding var days: Set<Int>
    private static let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { day in
                let isOn = days.contains(day)
                Button {
                    if !isOn { days.insert(day) } else if days.count > 1 { days.remove(day) }
                } label: {
                    Text(Self.names[day - 1].prefix(1))
                        .font(Theme.font(.subheadline, weight: .semibold))
                        .foregroundStyle(isOn ? Theme.onAction : Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isOn ? Theme.actionFill : Theme.raised, in: .capsule)
                }
                .buttonStyle(.press)
                .accessibilityLabel(Self.names[day - 1])
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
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
    @State private var hasDeadline: Bool
    @State private var deadline: Date
    @State private var savesItself: Bool
    @State private var autoText: String
    @State private var cycle: RepeatCycle
    @State private var next: Date
    @State private var errorMessage: String?

    init(repository: Repository, goal: SavingsGoal?) {
        self.repository = repository; self.goal = goal
        _name = State(initialValue: goal?.name ?? "")
        _targetText = State(initialValue: goal.map { Money.plain($0.targetSen) } ?? "")
        _savedText = State(initialValue: goal.map { Money.plain($0.savedSen) } ?? "")
        let extra = goal?.extra ?? GoalExtra(), today = Ledger.calendar.startOfDay(for: .now)
        _hasDeadline = State(initialValue: extra.deadline != nil)
        _deadline = State(initialValue: extra.deadline ?? Ledger.calendar.date(byAdding: .year, value: 1, to: today) ?? today)
        _savesItself = State(initialValue: extra.autoSen != nil)
        _autoText = State(initialValue: extra.autoSen.map(Money.plain) ?? "")
        _cycle = State(initialValue: extra.autoCycle.flatMap(RepeatCycle.init) ?? .monthly)
        _next = State(initialValue: extra.autoNext ?? today)
    }

    /// Nil until the target is typed in.
    private var hint: String? {
        guard hasDeadline, case .success(let target) = Money.parse(targetText) else { return nil }
        let saved = (try? Money.parseBalance(savedText).get()) ?? 0
        return saved >= target ? nil : deadlineNote(targetSen: target, savedSen: saved, deadline: deadline)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ClearableTextField(title: "Goal name", text: $name)
                    MoneyField(title: "Target", text: $targetText)
                    MoneyField(title: "Already saved", text: $savedText)
                }.listRowBackground(Theme.card)
                Section {
                    Toggle("Deadline", isOn: $hasDeadline).tint(Theme.controlAccent)
                    if hasDeadline { DatePicker("Reach it by", selection: $deadline, displayedComponents: .date) }
                } footer: {
                    if let hint { Text(hint).font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
                }.listRowBackground(Theme.card)
                Section {
                    Toggle("Save automatically", isOn: $savesItself).tint(Theme.controlAccent)
                    if savesItself {
                        MoneyField(title: "Amount to add", text: $autoText)
                        Picker("How often", selection: $cycle) { ForEach(RepeatCycle.allCases, id: \.self) { Text($0.title).tag($0) } }
                        DatePicker("Next date", selection: $next, in: min(next, Ledger.calendar.startOfDay(for: .now))..., displayedComponents: .date)
                    }
                } footer: {
                    if savesItself {
                        Text("Raises the saved amount until the target is reached. It moves no money and adds no transaction.")
                            .font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                    }
                }.listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }.environment(\.calendar, Ledger.calendar).environment(\.timeZone, Ledger.timeZone)
                .themedForm().tint(Theme.amber).navigationTitle(goal == nil ? "New goal" : "Edit goal")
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
        var extra = goal?.extra ?? GoalExtra()
        extra.deadline = hasDeadline ? Ledger.calendar.startOfDay(for: deadline) : nil
        if savesItself {
            guard case .success(let sen) = Money.parse(autoText) else { errorMessage = "Enter a valid amount to add."; return }
            let day = Ledger.calendar.startOfDay(for: next)
            // An unchanged date keeps the chosen day, which a short month may not show.
            if day != extra.autoNext || cycle.rawValue != extra.autoCycle { extra.autoDay = Ledger.calendar.component(.day, from: day) }
            extra.autoSen = sen; extra.autoCycle = cycle.rawValue; extra.autoNext = day
        } else {
            extra.autoSen = nil; extra.autoCycle = nil; extra.autoNext = nil; extra.autoDay = nil
        }
        do {
            try repository.saveGoal(id: goal?.id, name: name, targetSen: target, savedSen: saved, extra: extra)
            dismiss()
        } catch { errorMessage = userMessage(for: error) }
    }
}
