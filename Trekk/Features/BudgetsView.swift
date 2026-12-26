import SwiftData
import SwiftUI

struct GoalsView: View {
    let repository: Repository
    @Query private var budgetModels: [BudgetModel]
    @Query private var goalModels: [SavingsGoalModel]
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Query private var transactionModels: [TransactionModel]
    @State private var subscription: SubscriptionForm.Presentation?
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
                SubscriptionCards(repository: repository, accounts: accountModels.map(\.value), categories: categories, form: $subscription)
                if budgets.isEmpty && goals.isEmpty {
                    ContentUnavailableView("No budgets or goals", systemImage: "target")
                        .belowCards()
                        .cardListRow()
                }
                if !budgets.isEmpty {
                    BudgetCards(title: budgets.allSatisfy { $0.extra.period == .monthly } ? "Monthly Budgets" : "Budgets",
                                budgets: budgets, categories: categories, transactions: transactions, add: { showingAddBudget = true }) { editingBudget = $0 }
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
            .sheet(item: $subscription) {
                SubscriptionForm(repository: repository, accounts: accountModels.map(\.value), categories: categories, presentation: $0)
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

/// One card as wide as the page with the budgets in it, the overall one first. They share its width: one fills it, two take half,
/// three a third. The rest unfold below. No context menu, because a list makes one menu for the whole row. Delete is in the form.
private struct BudgetCards: View {
    let title: String
    let budgets: [Budget]
    let categories: [Category]
    let transactions: [Transaction]
    let add: () -> Void
    let edit: (Budget) -> Void
    @State private var isExpanded = false
    /// Follows `ordered` with an animation.
    @State private var shown: [Budget]
    @State private var width = 330.0
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(title: String, budgets: [Budget], categories: [Category], transactions: [Transaction], add: @escaping () -> Void, edit: @escaping (Budget) -> Void) {
        (self.title, self.budgets, self.categories, self.transactions, self.add, self.edit) = (title, budgets, categories, transactions, add, edit)
        _shown = State(initialValue: Self.ordered(budgets))
    }

    private static func ordered(_ budgets: [Budget]) -> [Budget] { budgets.filter { $0.categoryID == nil } + budgets.filter { $0.categoryID != nil } }

    var body: some View {
        // Large text gets fewer beside each other.
        let columns = width / scale >= 290 ? 3 : width / scale >= 230 ? 2 : 1
        let visible = isExpanded ? shown : Array(shown.prefix(3))
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Text(title).font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                AddPill(action: add).accessibilityLabel("Add Budget")
            }
            BudgetGrid(columns: columns) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, budget in
                    let budget = budgets.first { $0.id == budget.id } ?? budget
                    Button { edit(budget) } label: {
                        BudgetCard(category: categories.first { $0.id == budget.categoryID },
                                   status: BudgetPlan.status(of: budget, on: .now, transactions: transactions),
                                   width: BudgetGrid.width(of: index, of: visible.count, columns: columns, in: width) / scale)
                    }
                    .buttonStyle(.press)
                    .transition(.opacity)
                }
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            if shown.count > 3 {
                Button { withAnimation(reduceMotion ? nil : .snappy) { isExpanded.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text(isExpanded ? "Show less" : "Show more").contentTransition(.identity)
                        Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(isExpanded ? 180 : 0)).accessibilityHidden(true)
                    }
                    .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.apricot)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.press)
                .padding(.vertical, -8)
            }
        }
        .padding(16)
        .card(radius: 22)
        // The list gives the row its new height at once: what is still taller must reach down, not over the row above.
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .onChange(of: budgets.map(\.id)) {
            // A form lies over the page when this happens: it moves once that is going down.
            withAnimation(reduceMotion ? nil : .snappy.delay(0.3)) { shown = Self.ordered(budgets); if shown.count <= 3 { isExpanded = false } }
        }
    }
}

/// Rows of equally wide cards that fill the width, each row as tall as its tallest card.
private struct BudgetGrid: Layout {
    let columns: Int
    private static let gap = 8.0

    /// The last row can have fewer, and so wider ones.
    static func width(of index: Int, of count: Int, columns: Int, in width: Double) -> Double {
        let inRow = Double(max(1, min(columns, count - index / columns * columns)))
        return (width - gap * (inRow - 1)) / inRow
    }

    private func frames(_ views: Subviews, in width: Double) -> [CGRect] {
        var frames: [CGRect] = [], y = 0.0
        for start in stride(from: 0, to: views.count, by: columns) {
            let row = start..<min(start + columns, views.count)
            let each = Self.width(of: start, of: views.count, columns: columns, in: width)
            let height = row.map { views[$0].sizeThatFits(.init(width: each, height: nil)).height }.max() ?? 0
            for i in row { frames.append(CGRect(x: Double(i - start) * (each + Self.gap), y: y, width: each, height: height)) }
            y += height + Self.gap
        }
        return frames
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: frames(subviews, in: width).last?.maxY ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(subviews, in: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }
}

/// A budget: whose it is, what was spent, the limit, and what is left. One set of views for every width, so that it changes smoothly.
private struct BudgetCard: View {
    let category: Category?
    let status: BudgetStatus
    /// At the normal text size.
    let width: Double

    var body: some View {
        let isWide = width >= 250, isSmall = width < 135
        let percent = max(0, status.spentSen * 100 / status.limitSen)
        let name = category?.name ?? "Overall budget"
        let ringSize = isWide ? 64.0 : isSmall ? 42 : 52
        let small = Theme.font(isWide ? .footnote : isSmall ? .caption2 : .caption)
        let color = switch status.health { case .fine: Theme.income; case .near: Theme.caution; case .over: Theme.error }
        let sign: String? = switch status.health { case .fine: nil; case .near: "exclamationmark.triangle.fill"; case .over: "exclamationmark.circle.fill" }
        let spent = isSmall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 4))
        let limits = isWide ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: isSmall ? 3 : 4))
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: isSmall ? 4 : 3) {
                VStack(alignment: .leading, spacing: 0) {
                    line(name, Theme.font(isWide ? .headline : isSmall ? .footnote : .subheadline, weight: .semibold)).foregroundStyle(Theme.text)
                        .padding(.trailing, isWide ? 60 : 0)  // the percentage stands there
                    if status.period != .monthly { Text(status.when.prefix(1).uppercased() + status.when.dropFirst()).font(small).foregroundStyle(Theme.muted) }
                }
                spent {
                    Text(Money.format(status.spentSen)).font(Theme.font(isWide ? .title2 : isSmall ? .callout : .title3, weight: .bold)).foregroundStyle(Theme.text)
                        .layoutPriority(1)
                    Text("spent").font(small).foregroundStyle(Theme.muted)
                }
            }
            .padding(.leading, isWide ? ringSize + 14 : 0)
            .padding(.top, isWide ? 0 : ringSize + 10)
            .frame(minHeight: isWide ? ringSize : 0)
            limits {
                line("\(Money.format(status.limitSen)) budget", small).foregroundStyle(Theme.muted).frame(maxWidth: isWide ? .infinity : nil, alignment: .leading)
                left(sign, isSmall: isSmall).font(small.weight(.semibold)).foregroundStyle(color).layoutPriority(1)
            }
            .padding(.top, isWide ? 14 : 6)
            if !isSmall, let pace = status.pace { Text(pace).font(Theme.font(isWide ? .caption : .caption2)).foregroundStyle(Theme.muted).padding(.top, 4) }
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .fixedSize(horizontal: false, vertical: true)  // a line may shrink to fit the width, never the height
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topLeading) {
            BudgetRing(symbol: category?.displaySymbol ?? "gauge", color: category.map { Theme.categoryIcon($0.displayColor) } ?? Theme.controlAccent, ink: color,
                       progress: Double(status.spentSen) / Double(status.limitSen), size: ringSize)
        }
        .overlay(alignment: .topTrailing) {
            Text("\(percent)%").font(Theme.font(isWide ? .subheadline : isSmall ? .caption2 : .caption, weight: .semibold))
                .foregroundStyle(status.health == .fine ? Theme.muted : color).lineLimit(1).fixedSize()
        }
        .padding(isWide ? 16 : isSmall ? 10 : 12)
        .background(Theme.raised, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(percent)%")
        .accessibilityValue("Spent \(Money.format(status.spentSen)) of \(Money.format(status.limitSen)). \(status.health == .near ? "Almost used up. " : "")\(status.note)")
    }

    /// As tall as its font, also when the text has to shrink, so that the lines of neighbours stay level.
    private func line(_ text: String, _ font: Font) -> some View {
        ZStack(alignment: .leading) { Text(verbatim: " ").accessibilityHidden(true); Text(text) }.font(font)
    }

    /// Never by colour alone. In a small card the words that say it is over stand on a line of their own.
    private func left(_ sign: String?, isSmall: Bool) -> some View {
        let sign = sign.map { Text("\(Image(systemName: $0)) ") } ?? Text("")
        let amount = status.leftAmount ?? ""
        return VStack(alignment: .leading, spacing: 1) {
            if isSmall && status.health == .over { Text(amount); Text("\(sign)\(status.leftWords)") }
            else { Text("\(sign)\(amount.isEmpty ? "" : amount + " ")\(status.leftWords)") }
        }
    }
}

/// A category's icon with what is used up around it, in the colour of how the budget is doing.
private struct BudgetRing: View {
    let symbol: String
    let color: Color
    let ink: Color
    let progress: Double
    let size: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let line = size / 14
        Circle().fill(color).padding(line * 1.75)
            .overlay { Image(systemName: symbol).resizable().scaledToFit().fontWeight(.semibold).foregroundStyle(Theme.onAction).frame(width: size * 0.32, height: size * 0.32) }
            .overlay {
                Circle().inset(by: line / 2).stroke(ink.opacity(0.22), lineWidth: line)
                Circle().inset(by: line / 2).trim(from: 0, to: min(max(progress, 0), 1))
                    .stroke(ink, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.4), value: progress)
            }
            .frame(width: size, height: size)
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
    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var categoryID: UUID?
    @Kept private var amountText: String
    @Kept private var period: RepeatCycle
    @Kept private var days: Set<Int>
    @AppStorage(BudgetAlerts.enabledKey) private var alerts = true
    @State private var errorMessage: String?
    @State private var confirmingDelete = false

    init(repository: Repository, categories: [Category], budget: Budget?) {
        self.repository = repository; self.categories = categories; self.budget = budget
        let draft = FormDraft("budget", budget?.id.uuidString, of: budget, in: repository.defaults)
        self.draft = draft
        _categoryID = Kept(budget?.categoryID, "categoryID", draft)
        _amountText = Kept(budget.map { Money.plain($0.limitSen) } ?? "", "amountText", draft)
        _period = Kept(budget?.extra.period ?? .monthly, "period", draft)
        _days = Kept(Set(budget?.extra.days ?? Array(1...7)), "days", draft)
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
        .ends(draft)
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
    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var name: String
    @Kept private var targetText: String
    @Kept private var savedText: String
    @Kept private var hasDeadline: Bool
    @Kept private var deadline: Date
    @Kept private var savesItself: Bool
    @Kept private var autoText: String
    @Kept private var cycle: RepeatCycle
    @Kept private var next: Date
    @State private var errorMessage: String?

    init(repository: Repository, goal: SavingsGoal?) {
        self.repository = repository; self.goal = goal
        let draft = FormDraft("goal", goal?.id.uuidString, of: goal, in: repository.defaults)
        self.draft = draft
        _name = Kept(goal?.name ?? "", "name", draft)
        _targetText = Kept(goal.map { Money.plain($0.targetSen) } ?? "", "targetText", draft)
        _savedText = Kept(goal.map { Money.plain($0.savedSen) } ?? "", "savedText", draft)
        let extra = goal?.extra ?? GoalExtra(), today = Ledger.calendar.startOfDay(for: .now)
        _hasDeadline = Kept(extra.deadline != nil, "hasDeadline", draft)
        _deadline = Kept(extra.deadline ?? Ledger.calendar.date(byAdding: .year, value: 1, to: today) ?? today, "deadline", draft)
        _savesItself = Kept(extra.autoSen != nil, "savesItself", draft)
        _autoText = Kept(extra.autoSen.map(Money.plain) ?? "", "autoText", draft)
        _cycle = Kept(extra.autoCycle.flatMap(RepeatCycle.init) ?? .monthly, "cycle", draft)
        _next = Kept(extra.autoNext ?? today, "next", draft)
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
        .ends(draft)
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
