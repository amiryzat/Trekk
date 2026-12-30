import SwiftData
import SwiftUI
import Synchronization

struct GoalsView: View {
    let repository: Repository
    @Query private var budgetModels: [BudgetModel]
    @Query(filter: #Predicate<ItemModel> { $0.kind == "budgetOrder" }) private var budgetOrders: [ItemModel]
    @Query private var goalModels: [SavingsGoalModel]
    @Query(sort: \AccountModel.name) private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @Query private var transactionModels: [TransactionModel]
    @State private var subscription: SubscriptionForm.Presentation?
    @State private var openBudget: Budget.ID?
    @Namespace private var cards
    @Debts private var debts
    @State private var route: PayLaterRoute?
    @State private var debtSheet: DebtSheet?
    @State private var editingGoal: SavingsGoal?
    @State private var showingAddBudget = false
    @State private var showingAddGoal = false
    @State private var addingToGoal: SavingsGoal?
    @State private var addAmountText = ""
    @State private var errorMessage: String?
    /// What the Budgets card shows. It follows the data once the form that changed it is gone, so that its movement is seen.
    @State private var shownBudgets: [BudgetRow]?
    @State private var movingBudget = false
    @Environment(\.tabRest) private var tabRest
    @State private var resting = Resting<[BudgetRow]>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var goals: [SavingsGoal] { goalModels.map(\.value).sorted { $0.name < $1.name } }
    private var categories: [Category] { categoryModels.map(\.value).sorted { $0.name < $1.name } }

    var body: some View {
        let rows = resting.value(tabRest) { budgetRows }
        let shown = shownBudgets ?? rows
        NavigationStack {
            // Not a list: that gives a row its new height at once, and what is below jumps over a card that still resizes.
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    SubscriptionCards(repository: repository, accounts: accountModels.map(\.value), categories: categories, form: $subscription)
                    PlansCard(debts: debts, open: { route = $0 }, form: { debtSheet = $0 })
                    if !shown.isEmpty {
                        BudgetCards(rows: shown, add: { showingAddBudget = true }, open: { openBudget = $0.id }, move: moveBudget, isDragging: $movingBudget, cards: cards)
                            .zIndex(movingBudget ? 1 : 0)
                            .transition(.opacity)
                    }
                    if !goals.isEmpty {
                        Text("Savings Goals").foregroundStyle(Theme.muted).accessibilityAddTraits(.isHeader).padding(.top, 14)
                        ForEach(goals) { goal in
                            GoalProgressCard(goal: goal) { addAmountText = ""; addingToGoal = goal }
                                .contentShape(Rectangle())
                                .onTapGesture { editingGoal = goal }
                                .accessibilityAddTraits(.isButton)
                                .swipeToDelete { delete(goal) }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 5)
            }
            .scrollDisabled(movingBudget)
            .themedScroll().navigationTitle("Goals")
            .debtPages($route, repository: repository)
            // The card opens into its page, as in Statistics.
            .navigationDestination(item: $openBudget) { id in
                BudgetPage(repository: repository, id: id).navigationTransition(.zoom(sourceID: id, in: cards))
            }
            .task(id: rows) {
                guard let shownBudgets, shownBudgets != rows else { self.shownBudgets = rows; return }
                let previous = shownBudgets.map(\.id), next = rows.map(\.id)
                if previous == next || Set(previous) != Set(next) {
                    try? await Task.sleep(for: .seconds(0.35))
                }
                if !Task.isCancelled { withAnimation(reduceMotion ? nil : BudgetCards.motion) { self.shownBudgets = rows } }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Add Budget", glyph: "gauge") { showingAddBudget = true }
                        Button("Add Savings Goal", glyph: "target") { showingAddGoal = true }
                    } label: { Label("Add", image: "trekk_outline_plus") }
                }
            }
            .sheet(item: $subscription) {
                SubscriptionForm(repository: repository, accounts: accountModels.map(\.value), categories: categories, presentation: $0)
            }
            .sheet(isPresented: $showingAddBudget) { BudgetFormView(repository: repository, categories: categories, budget: nil) }
            .sheet(item: $debtSheet) { DebtSheetForm(repository: repository, sheet: $0) }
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

    private var budgetRows: [BudgetRow] {
        let categories = categories, transactions = transactionModels.map(\.value)
        let order = budgetOrders.values(BudgetOrder.self).first { $0.id == BudgetOrder.onlyID } ?? BudgetOrder()
        return order.ordered(budgetModels.map(\.value), categories: categories).map { budget in
            BudgetRow(budget: budget, category: categories.first { $0.id == budget.categoryID }, status: BudgetPlan.status(of: budget, on: .now, transactions: transactions))
        }
    }

    private func moveBudget(_ id: UUID, _ target: UUID) -> Bool {
        do { try repository.moveBudget(id, to: target); return true } catch { errorMessage = userMessage(for: error); return false }
    }

    private func addToGoal() {
        guard let goal = addingToGoal else { return }
        switch Money.parse(addAmountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            do { try repository.addToGoal(id: goal.id, amountSen: sen) } catch { errorMessage = userMessage(for: error) }
        }
    }

    private func delete(_ goal: SavingsGoal) {
        do { try repository.deleteGoal(id: goal.id) } catch { errorMessage = userMessage(for: error) }
    }
}

private struct BudgetRow: Equatable, Identifiable {
    let budget: Budget
    let category: Category?
    let status: BudgetStatus
    var id: UUID { budget.id }
}

/// One card as wide as the page, with a preview of the first three budgets.
private struct BudgetCards: View {
    let rows: [BudgetRow]
    let add: () -> Void
    let open: (Budget) -> Void
    /// Whether the new order was saved.
    let move: (UUID, UUID) -> Bool
    @Binding var isDragging: Bool
    let cards: Namespace.ID
    @State private var isExpanded = false
    @State private var width = 321.0
    @State private var places = Places()
    @State private var drag: Drag?
    /// The order while a card is held, and until the saved one arrives.
    @State private var order: [UUID]?
    /// The held card, and the one on its way to its place. It stays above the others.
    @State private var lifted: UUID?
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Without a bounce, or neighbours that share an edge would overlap.
    static let motion = Animation.smooth(duration: 0.45)
    nonisolated private static let gridSpace = "budget-grid"

    /// How the others make room, and how a released card goes to its place.
    private var making: Animation? { reduceMotion ? nil : .smooth(duration: 0.32) }

    private struct Drag {
        let id: UUID
        /// Where on the card the finger is, as a part of its size, so it stays there when the card resizes.
        let grip: UnitPoint
        var point: CGPoint
    }

    /// Where the grid's cards belong, in order. The finger is compared with these and never with a card that still moves,
    /// or two cards would swap back and forth under it.
    fileprivate final class Places: Sendable {
        let frames = Mutex<[CGRect]>([])
        func index(at point: CGPoint) -> Int? { frames.withLock { $0.firstIndex { $0.contains(point) } } }
    }

    var body: some View {
        let folds = rows.count > BudgetPlan.shownFirst
        let saved = folds && !isExpanded ? Array(rows.prefix(BudgetPlan.shownFirst)) : rows
        let moved = order.map { ids in ids.compactMap { id in saved.first { $0.id == id } } }
        let visible = moved?.count == saved.count ? moved! : saved
        // Large text gets fewer beside each other.
        let columns = width / scale >= 290 && !folds ? 3 : width / scale >= 230 ? 2 : 1
        let grid = BudgetGrid(rows: BudgetPlan.rows(visible.count, atMost: columns), places: places)
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Text(rows.allSatisfy { $0.status.period == .monthly } ? "Monthly Budgets" : "Budgets")
                    .font(Theme.font(.headline, weight: .semibold)).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                AddPill(action: add).accessibilityLabel("Add Budget")
            }
            grid {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, row in
                    tile(row, index: index, visible: visible, saved: saved, grid: grid)
                        // Show less slides out of its way first.
                        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.94)).animation(.easeOut(duration: 0.25).delay(0.15)),
                                                removal: .opacity.animation(.easeOut(duration: 0.15))))
                }
            }
            .coordinateSpace(name: Self.gridSpace)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .onChange(of: saved.map(\.id)) { drag = nil; order = nil }  // the saved order has arrived, or another phone's
            .sensoryFeedback(.impact, trigger: drag?.id) { _, id in id != nil }
            .onChange(of: drag?.id) { _, id in isDragging = id != nil }
            .onChange(of: folds) { _, folds in if !folds { isExpanded = false } }
            if folds {
                Button { withAnimation(reduceMotion ? nil : Self.motion) { isExpanded.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text(isExpanded ? "Show less" : "Show more").contentTransition(.identity)
                        TrekkGlyph("chevron.down", size: 15).rotationEffect(.degrees(isExpanded ? 180 : 0)).accessibilityHidden(true)
                    }
                    .font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.apricot)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.press)
                .padding(.vertical, -8)
                .transition(.opacity)
            }
        }
        .padding(16)
        // What unfolds comes out from behind the edge. A held card may leave it.
        .clipShape(RoundedRectangle(cornerRadius: 22).inset(by: lifted == nil ? 0 : -1000))
        .card(radius: 22)
        .geometryGroup()
        .onDisappear { drag = nil; order = nil; lifted = nil; isDragging = false }
    }

    private func tile(_ row: BudgetRow, index: Int, visible: [BudgetRow], saved: [BudgetRow], grid: BudgetGrid) -> some View {
        let held = drag.flatMap { $0.id == row.id ? $0 : nil }
        return BudgetCard(row: row, beside: grid.beside(index), width: grid.width(of: index, in: width))
            .matchedTransitionSource(id: row.id, in: cards) { $0.background(Theme.raised).clipShape(.rect(cornerRadius: 16)) }
            .geometryGroup()
            .scaleEffect(held == nil ? 1 : 1.03)
            .shadow(color: .black.opacity(held == nil ? 0 : 0.25), radius: 8, y: 3)
            .animation(making, value: held == nil)
            // Under the finger, wherever the grid has the card at that moment.
            .visualEffect { [grip = held?.grip, point = held?.point] card, place in
                let frame = place.frame(in: .named(Self.gridSpace))
                let at = point ?? .zero, part = grip ?? .zero
                return card.offset(point == nil ? .zero : CGSize(width: at.x - part.x * frame.width - frame.minX, height: at.y - part.y * frame.height - frame.minY))
            }
            .zIndex(lifted == row.id ? 1 : -Double(index))  // a new one lies under those that still make room for it
            .contentShape(.rect)
            .onTapGesture { open(row.budget) }
            .gesture(HoldToMove(space: Self.gridSpace, isEnabled: visible.count > 1) { hold($0, id: row.id, visible: visible.map(\.id), saved: saved.map(\.id)) })
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open(row.budget) }
            .accessibilityActions {
                if index > 0 { Button("Move earlier") { _ = move(row.id, visible[index - 1].id) } }
                if index + 1 < visible.count { Button("Move later") { _ = move(row.id, visible[index + 1].id) } }
            }
    }

    private func hold(_ event: HoldToMove.Event, id: UUID, visible: [UUID], saved: [UUID]) {
        switch event {
        case .began(let point):
            guard drag == nil, let index = visible.firstIndex(of: id), let frame = places.frames.withLock({ $0.indices.contains(index) ? $0[index] : nil }) else { return }
            lifted = id
            drag = Drag(id: id, grip: UnitPoint(x: (point.x - frame.minX) / frame.width, y: (point.y - frame.minY) / frame.height), point: point)
        case .moved(let point):
            guard drag?.id == id else { return }
            drag?.point = point
            // shortcut: drops use visible cards, add edge scrolling if one drag must span several screens.
            var ids = order ?? saved
            guard let to = places.index(at: point), let from = ids.firstIndex(of: id), from != to, ids.indices.contains(to) else { return }
            ids.insert(ids.remove(at: from), at: to)
            withAnimation(making) { order = ids }
        case .ended:
            guard drag?.id == id else { return }
            let to = order?.firstIndex(of: id)
            release(id)
            if let to, saved.indices.contains(to), saved[to] != id, move(id, saved[to]) { return }  // `order` stays until the saved one arrives
            withAnimation(making) { order = nil }
        case .cancelled:
            guard drag?.id == id else { return }
            release(id)
            withAnimation(making) { order = nil }
        }
    }

    private func release(_ id: UUID) {
        withAnimation(making) { drag = nil } completion: { if drag == nil && lifted == id { lifted = nil } }
    }
}

/// Rows of equally wide cards that fill the width, each row as tall as its tallest card.
private struct BudgetGrid: Layout {
    /// How many stand in each row.
    let rows: [Int]
    let places: BudgetCards.Places
    private static let gap = 8.0

    func beside(_ index: Int) -> Int {
        var end = 0
        return rows.first { end += $0; return index < end } ?? 1
    }

    func width(of index: Int, in width: Double) -> Double {
        let count = Double(beside(index))
        return (width - Self.gap * (count - 1)) / count
    }

    private func frames(_ views: Subviews, in width: Double) -> [CGRect] {
        var frames: [CGRect] = [], y = 0.0
        for count in rows {
            let row = frames.count..<min(frames.count + count, views.count)
            guard let first = row.first else { break }
            let each = self.width(of: first, in: width)
            let height = row.map { views[$0].sizeThatFits(.init(width: each, height: nil)).height }.max() ?? 0
            for i in row { frames.append(CGRect(x: Double(i - first) * (each + Self.gap), y: y, width: each, height: height)) }
            y += height + Self.gap
        }
        return frames
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: frames(subviews, in: width).last?.maxY ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = frames(subviews, in: bounds.width)
        places.frames.withLock { $0 = frames }
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .init(frame.size))
        }
    }
}

/// A budget: whose it is, what was spent, and what is left. The ring stays where it is at every size; the words of the new size
/// fade in at their place while the old ones fade out, and never leave the card.
private struct BudgetCard: View {
    let row: BudgetRow
    /// How many share the row.
    let beside: Int
    /// The one it ends up with, so that no line changes while the card resizes.
    let width: Double
    /// On its own page it is a card there, not one inside another.
    var isPage = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let status = row.status
        let isWide = beside == 1, isSmall = beside > 2
        let inset = isWide ? 16.0 : isSmall ? 10 : 12, ring = isWide ? 60.0 : isSmall ? 42 : 48
        let percent = max(0, status.spentSen * 100 / status.limitSen)
        let name = row.category?.name ?? "Overall budget"
        let color = status.health == .over ? Theme.budgetOver : scheme == .light && !isPage && status.health == .near ? Theme.caution : Theme.budgetWithin
        let tint = status.spentSen <= 0 ? 0.035 : 0.075
        let spokenStatus = if !status.isRestDay && status.remainingSen == 0 {
            status.line
        } else if status.health == .near {
            "Almost used up. " + status.note
        } else {
            status.note
        }
        ZStack(alignment: .topLeading) {
            BudgetRing(symbol: row.category?.displaySymbol ?? "gauge", ink: color,
                       progress: Double(status.spentSen) / Double(status.limitSen), size: ring)
            VStack(alignment: .leading, spacing: 2) {
                line(name, Theme.font(isSmall ? .footnote : .subheadline, weight: .medium)).foregroundStyle(Theme.muted)
                    .padding(.trailing, isWide ? 48 : 0)  // the percentage stands there
                RollingText(Money.format(status.spentSen), font: Theme.font(isWide ? .title2 : isSmall ? .callout : .title3, weight: .bold))
                Text(status.line)
                    .font(Theme.font(isWide ? .footnote : isSmall ? .caption2 : .caption, weight: .semibold))
                    .foregroundStyle(color)
            }
            .lineLimit(1).minimumScaleFactor(0.65)
            .fixedSize(horizontal: false, vertical: true)  // a line may shrink to fit the width, never the height
            .frame(width: max(0, width - 2 * inset - (isWide ? ring + 14 : 0)), alignment: .leading)
            .frame(minHeight: isWide ? ring : 0)
            .padding(.leading, isWide ? ring + 14 : 0)
            .padding(.top, isWide ? 0 : ring + 10)
            .id(beside)
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.12)), removal: .opacity.animation(.easeOut(duration: 0.12))))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .topTrailing) {
            Text("\(percent)%").font(Theme.font(isSmall ? .caption2 : .caption, weight: .semibold)).contentTransition(.identity)
                .foregroundStyle(scheme == .dark && status.health == .fine ? Theme.muted : color).lineLimit(1).fixedSize()
        }
        .padding(inset)
        .background {
            if isPage || scheme == .light {
                Theme.card.overlay { if !isPage { color.opacity(tint) } }
            } else {
                Theme.raised
            }
        }
        .clipShape(.rect(cornerRadius: isPage ? 22 : 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(percent)%")
        .accessibilityValue("Spent \(Money.format(status.spentSen)) of \(Money.format(status.limitSen)). \(spokenStatus)")
    }

    /// As tall as its font, also when the text has to shrink, so that the lines of neighbours stay level.
    private func line(_ text: String, _ font: Font) -> some View {
        ZStack(alignment: .leading) { Text(verbatim: " ").accessibilityHidden(true); Text(text) }.font(font)
    }
}

/// A category's icon with what is used up around it, in the colour of how the budget is doing.
private struct BudgetRing: View {
    let symbol: String
    let ink: Color
    let progress: Double
    let size: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let line = size / 14
        Circle().fill(Theme.tint(ink)).padding(line * 1.75)
            .overlay { TrekkGlyph(symbol, size: size * 0.40).foregroundStyle(ink) }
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

/// The plans with the nearest payments, and a way to add one. All of them are in Bills & Debt.
private struct PlansCard: View {
    let debts: PayLaterSnapshot
    let open: (PayLaterRoute) -> Void
    let form: (DebtSheet) -> Void
    private static let visible = 3

    var body: some View {
        let active = DebtCard.all(in: debts)
        let shown = Array(active.prefix(Self.visible))
        HStack(alignment: .firstTextBaseline) {
            Text("Loans & BNPL").foregroundStyle(Theme.muted).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if !debts.purchases.isEmpty || !active.isEmpty {
                MoreLink(active.count > shown.count ? "Show all \(active.count)" : "Bills & Debt") { open(.debt) }.padding(.vertical, -8)
            }
        }
        .padding(.top, 14)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                RollingText("\(Money.format(debts.ledger.outstandingSen)) owed", font: Theme.font(.headline, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                AddPill { form(.addPlan) }.accessibilityLabel("Add plan")
            }
            ForEach(shown) { debt in
                VStack(spacing: 4) {
                    if debt.id != shown.first?.id { Rectangle().fill(Theme.divider).frame(height: 0.5).padding(.leading, 52) }
                    Button { tap(debt) } label: { row(debt) }.buttonStyle(.press)
                }
                .transition(.opacity)
            }
        }
        .padding(16)
        .card(radius: 18)
    }

    /// What is due next. What is left stands on the plan's page.
    private func row(_ debt: DebtCard) -> some View {
        let next = debt.next
        return DebtRow(provider: debt.provider, logo: debt.logo, title: debt.title,
                       status: [next.map { PayLaterFormat.due($0.dueDate) }, debt.paid.map { "\($0.count) of \($0.of) paid" }, next == nil ? debt.lender : nil]
                           .compactMap { $0 }.joined(separator: " · "),
                       warns: next?.status(today: .now) == .overdue, amount: next.map { Money.format($0.remainingSen) })
    }

    private func tap(_ debt: DebtCard) {
        if case .unfinished(let account) = debt.kind { form(.editAccount(account)) } else if let route = debt.route { open(route) }
    }
}

/// A budget opened: how it stands, two buttons, and what was spent on it in its period.
struct BudgetPage: View {
    let repository: Repository
    @State var id: Budget.ID

    @Environment(\.dismiss) private var dismiss
    @Payments private var payments
    @Query private var budgetModels: [BudgetModel]
    @Query private var accountModels: [AccountModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var editing: Transaction?
    @State private var form: Budget?

    var body: some View {
        let accounts = accountModels.map(\.value).inOrder
        let categories = categoryModels.map(\.value).sorted { $0.name < $1.name }
        let budget = budgetModels.first { $0.id == id }?.value
        let category = categories.first { $0.id == budget?.categoryID }
        CardPage {
            if let budget {
                let rows = BudgetPlan.payments(of: budget, on: .now, transactions: payments)
                let status = BudgetPlan.status(of: budget, on: .now, transactions: payments)
                Button { form = budget } label: {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack(alignment: .top, spacing: 14) {
                            BudgetRing(symbol: category?.displaySymbol ?? "gauge", ink: status.health == .over ? Theme.budgetOver : Theme.budgetWithin,
                                       progress: Double(status.spentSen) / Double(status.limitSen), size: 60)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(category?.name ?? "Overall budget").font(Theme.font(.subheadline, weight: .medium)).foregroundStyle(Theme.muted)
                                Text(Money.format(status.spentSen)).font(Theme.font(.title2, weight: .bold)).foregroundStyle(Theme.text)
                                    .lineLimit(1).minimumScaleFactor(0.65)
                            }
                            Spacer(minLength: 4)
                            Text("\(max(0, status.spentSen * 100 / status.limitSen))%")
                                .font(Theme.font(.caption, weight: .semibold))
                                .foregroundStyle(status.health == .fine ? Theme.muted : status.health == .over ? Theme.budgetOver : Theme.budgetWithin)
                                .lineLimit(1).minimumScaleFactor(0.65)
                        }
                        Rectangle().fill(Theme.divider).frame(height: 0.5)
                        HStack(alignment: .top, spacing: 12) {
                            budgetFigure("Budget", Money.format(status.limitSen), Theme.text)
                            Spacer(minLength: 0)
                            budgetFigure(status.isRestDay ? "Today" : status.remainingSen < 0 ? "Over" : "Remaining",
                                         status.isRestDay ? "No limit" : Money.format(abs(status.remainingSen)),
                                         status.health == .over ? Theme.budgetOver : Theme.budgetWithin)
                        }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card, in: .rect(cornerRadius: 22))
                    .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityHint("Edit budget")
                .cardListRow()
                if !rows.isEmpty {
                    Text("Transactions").font(Theme.font(.headline, weight: .semibold))
                        .foregroundStyle(Theme.text).padding(.top, 12).cardListRow()
                }
                if rows.isEmpty { ContentUnavailableView("No spending \(BudgetPlan.status(of: budget, on: .now, transactions: []).when)", glyph: "tray").belowCards() }
                ForEach(Ledger.groupedByDay(rows)) { group in
                    ReportCard(title: ReportPeriod.text(group.day, "EEEE d MMMM")) {
                        ReportRows(rows: group.transactions, accounts: accounts, categories: categories, repository: repository, showDate: false) { editing = $0 }
                    }
                    .cardListRow()
                    .transition(.opacity)
                }
            }
        }
        .themedScroll()
        .navigationTitle(category?.name ?? (budget == nil ? "" : "Overall budget"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $form) { BudgetFormView(repository: repository, categories: categories, budget: $0, saved: { id = $0 }, deleted: { dismiss() }) }
        .sheet(item: $editing) { TransactionFormView(repository: repository, accounts: accounts, categories: categories, editing: $0) }

    }

    private func budgetFigure(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            Text(value).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                Label(goal.name, glyph: "target")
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
    /// The id it has now: a budget for another category is another budget.
    private let saved: (Budget.ID) -> Void
    private let deleted: () -> Void
    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var categoryID: UUID?
    @Kept private var amountText: String
    @Kept private var period: RepeatCycle
    @Kept private var days: Set<Int>
    @AppStorage(BudgetAlerts.enabledKey) private var alerts = true
    @State private var errorMessage: String?
    @State private var confirmingDelete = false

    init(repository: Repository, categories: [Category], budget: Budget?, saved: @escaping (Budget.ID) -> Void = { _ in }, deleted: @escaping () -> Void = {}) {
        self.repository = repository; self.categories = categories; self.budget = budget; self.saved = saved; self.deleted = deleted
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
                    CategoryPicker(title: "Applies to", categories: categories, main: $categoryID, none: "All spending")
                    MoneyField(title: period == .fortnightly ? "2-week limit" : "\(period.title) limit", text: $amountText)
                }.listRowBackground(Theme.card)
                Section {
                    Picker("Period", selection: $period) { ForEach(BudgetExtra.periods, id: \.self) { Text($0.title).tag($0) } }.tint(Theme.muted)
                    if period == .daily { WeekdayRow(days: $days) }
                } footer: {
                    if period == .daily { Text("Only spending on these days counts.").font(Theme.font(.caption)).foregroundStyle(Theme.muted) }
                }.listRowBackground(Theme.card)
                Section {
                    Toggle("Budget alerts", isOn: $alerts).tint(Theme.controlAccent)
                } footer: {
                    Text("At 80%, at the limit and when you go over.").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
                }.listRowBackground(Theme.card)
                if budget != nil {
                    Section {
                        Button("Delete", role: .destructive) { confirmingDelete = true }
                            .frame(maxWidth: .infinity)
                    }.listRowBackground(Theme.card)
                }
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }.confirmationDialog("Delete this budget?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete Budget", role: .destructive) {
                    guard let budget else { return }
                    do {
                        try repository.deleteBudget(id: budget.id)
                        dismiss()
                        Task { try? await Task.sleep(for: .milliseconds(500)); deleted() }
                    } catch { errorMessage = userMessage(for: error) }
                }
            } message: { Text("Your transactions stay.") }
            .themedForm().tint(Theme.amber).navigationTitle(budget == nil ? "New budget" : "Edit budget")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
                }
        }
        .ends(draft)
    }

    private func save() {
        switch Money.parse(amountText) {
        case .failure(let error): errorMessage = message(for: error)
        case .success(let sen):
            do {
                saved(try repository.setBudget(categoryID: categoryID, limitSen: sen, extra: BudgetExtra(period: period, days: days.sorted())).id)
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
                        .foregroundStyle(isOn ? Theme.onSelected : Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .choiceBackground(isOn, in: .capsule, idle: Theme.raised)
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
                        Picker("How often", selection: $cycle) { ForEach(RepeatCycle.allCases, id: \.self) { Text($0.title).tag($0) } }.tint(Theme.muted)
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
