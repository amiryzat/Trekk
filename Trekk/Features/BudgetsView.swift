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
                    ContentUnavailableView("No budgets or goals", systemImage: "target")
                        .belowCards()
                        .cardListRow()
                }
                if !budgets.isEmpty {
                    BudgetCards(title: budgets.allSatisfy { $0.extra.period == .monthly } ? "Monthly Budgets" : "Budgets",
                                budgets: budgets, categories: categories, transactions: transactions) { editingBudget = $0 }
                        .cardListRow()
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

    private func deleteGoals(_ offsets: IndexSet) {
        for index in offsets { do { try repository.deleteGoal(id: goals[index].id) } catch { errorMessage = userMessage(for: error) } }
    }
}

/// All budgets as tiles: the overall one as wide as the page, the others two in a row. They are one list row, so the
/// title is part of it: a section's title would stay on top of them while they scroll. No context menu, because a list
/// makes one menu for the whole row. Delete is in the form.
private struct BudgetCards: View {
    let title: String
    let budgets: [Budget]
    let categories: [Category]
    let transactions: [Transaction]
    let edit: (Budget) -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let rows = budgets.filter { $0.categoryID != nil }
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Theme.font(.body)).foregroundStyle(Theme.muted).accessibilityAddTraits(.isHeader)
                .padding(.leading, -4)  // in line with the titles of the other sections
            ForEach(budgets.filter { $0.categoryID == nil }) { tile($0, isWide: true) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: textSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                ForEach(rows) { tile($0, isWide: false) }
            }
        }
    }

    private func tile(_ budget: Budget, isWide: Bool) -> some View {
        Button { edit(budget) } label: {
            BudgetCard(category: categories.first { $0.id == budget.categoryID }, status: BudgetPlan.status(of: budget, on: .now, transactions: transactions), isWide: isWide)
        }
        .buttonStyle(.press)
    }
}

private struct BudgetCard: View {
    let category: Category?
    let status: BudgetStatus
    let isWide: Bool

    var body: some View {
        let isOver = status.remainingSen < 0
        let percent = max(0, status.spentSen * 100 / status.limitSen)
        let name = category?.name ?? "Overall budget"
        let ring = BudgetRing(symbol: category?.displaySymbol ?? "gauge", color: category.map { Theme.categoryIcon($0.displayColor) } ?? Theme.controlAccent,
                              progress: Double(status.spentSen) / Double(status.limitSen))
        let corner = VStack(alignment: .trailing, spacing: 2) {
            Text("\(percent)%").font(Theme.font(.caption, weight: .semibold)).foregroundStyle(isOver ? Theme.warning : Theme.muted)
            if status.period != .monthly { Text(status.when.prefix(1).uppercased() + status.when.dropFirst()).font(Theme.font(.caption2)).foregroundStyle(Theme.muted) }
        }
        let figures = VStack(alignment: .leading, spacing: 2) {
            Text(Money.format(status.spentSen)).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text)
            Text(status.left).font(Theme.font(.caption)).foregroundStyle(isOver ? Theme.warning : Theme.muted)
            // Always there, so that two cards in a row are as tall as each other.
            if !isWide || status.pace != nil { Text(status.pace ?? " ").font(Theme.font(.caption2)).foregroundStyle(Theme.muted) }
        }
        let title = Text(name).font(Theme.font(.subheadline)).foregroundStyle(Theme.text)
        Group {
            if isWide {
                HStack(alignment: .top, spacing: 14) {
                    ring
                    VStack(alignment: .leading, spacing: 6) { title; figures }
                    Spacer(minLength: 0)
                    corner
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top) { ring; Spacer(minLength: 4); corner }
                    title.padding(.top, 12)
                    figures.padding(.top, 14)
                }
            }
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .card(radius: 22)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(percent)%")
        .accessibilityValue("Spent \(Money.format(status.spentSen)) of \(Money.format(status.limitSen)). \(status.note)")
    }
}

/// A category's icon with what is used up around it. Past the limit the ring is closed, in the colour of a warning.
private struct BudgetRing: View {
    let symbol: String
    let color: Color
    let progress: Double
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let ink = progress > 1 ? Theme.expenseIcon : color
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Theme.onAction)
            .frame(width: 42, height: 42)
            .background(color, in: .circle)
            .padding(7)
            .overlay {
                Circle().inset(by: 2).stroke(ink.opacity(0.22), lineWidth: 4)
                Circle().inset(by: 2).trim(from: 0, to: min(max(progress, 0), 1))
                    .stroke(ink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: progress)
            }
            .background {
                if scheme == .dark { RadialGradient(colors: [color.opacity(0.3), .clear], center: .center, startRadius: 24, endRadius: 46).frame(width: 92, height: 92) }
            }
            .accessibilityHidden(true)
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
    @State private var confirmingDelete = false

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
                    CategoryPicker(title: "Applies to", categories: categories, selection: $categoryID, none: "All spending")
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
                if budget != nil {
                    Section { Button("Delete Budget", role: .destructive) { confirmingDelete = true }.frame(maxWidth: .infinity) }.listRowBackground(Theme.card)
                }
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }.themedForm().tint(Theme.amber).navigationTitle(budget == nil ? "New budget" : "Edit budget")
                .confirmationDialog("Delete this budget?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete Budget", role: .destructive) { delete() }
                } message: { Text("Your transactions stay.") }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                }
        }
    }

    private func delete() {
        guard let budget else { return }
        do { try repository.deleteBudget(id: budget.id); dismiss() } catch { errorMessage = userMessage(for: error) }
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
