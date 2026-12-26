import SwiftData
import SwiftUI

struct MoneyPlanView: View {
    let repository: Repository

    @Query private var itemModels: [ItemModel]
    @Query private var transactionModels: [TransactionModel]
    @Query private var categoryModels: [CategoryModel]
    @State private var month = ReportPeriod(.month, containing: .now)
    @State private var editing = false
    @State private var errorMessage: String?

    var body: some View {
        let plan = MoneyPlan.current(itemModels.values(MoneyPlan.self))
        let categories = categoryModels.map(\.value).sorted { $0.name < $1.name }
        let result = MoneyPlanMonth(plan, month: month.start, transactions: transactionModels.map(\.value), categories: categories)
        List {
            PeriodStepper(title: month.title, back: { month = month.moved(by: -1) }, forward: month.end <= .now ? { month = month.moved(by: 1) } : nil)
                .cardListRow()

            ReportCard(title: "Income", note: plan.incomeSen != nil ? "The amount you typed in the plan"
                       : result.incomeSen > 0 ? "Income recorded this month" : "No income is recorded this month. You can type an amount in the plan.") {
                RollingText(Money.format(result.incomeSen), font: Theme.font(.title2, weight: .semibold))
            }
            .cardListRow()

            ReportCard(title: "The Plan") {
                bucket("Needs", plan.needsPercent, result.needsSen, result.needsTargetSen, over: result.needsSen > result.needsTargetSen)
                bucket("Wants", plan.wantsPercent, result.wantsSen, result.wantsTargetSen, over: result.wantsSen > result.wantsTargetSen)
                bucket("Savings", plan.savingsPercent, result.savedSen, result.savingsTargetSen, over: false)
                if result.undecidedSen != 0 {
                    FigureRow(label: "Not decided", value: Money.format(result.undecidedSen), note: "Spending in categories that are neither a need nor a want yet.")
                }
                Text("Savings is income minus all spending.").font(Theme.font(.caption)).foregroundStyle(Theme.muted)
            }
            .cardListRow()

            ReportCard(title: "Need or Want", note: "Trekk suggests an answer for its own categories. A suggestion counts until you choose.") {
                VStack(spacing: 0) {
                    ForEach(categories) { category in
                        if category.id != categories.first?.id { ReportDivider() }
                        assign(category)
                    }
                }
            }
            .cardListRow()
        }
        .listStyle(.plain)
        .themedScroll()
        .navigationTitle("Money Plan")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button("Edit") { editing = true } } }
        .sheet(isPresented: $editing) { MoneyPlanForm(repository: repository, plan: plan) }
        .alert("Couldn't save", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func bucket(_ title: String, _ percent: Int, _ sen: Int, _ target: Int, over: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FigureRow(label: "\(title) · \(percent)%", value: Money.format(sen), color: over ? Theme.warning : Theme.text)
            ProgressView(value: Double(min(max(sen, 0), max(target, 1))), total: Double(max(target, 1)))
                .tint(over ? Theme.expenseIcon : title == "Savings" ? Theme.income : Theme.controlAccent)
                .accessibilityHidden(true)
            RollingText("Plan \(Money.format(target))", font: Theme.font(.caption), color: Theme.muted)
        }
    }

    private func assign(_ category: Category) -> some View {
        let suggested = category.extra.isNeed == nil && category.countsAsNeed != nil
        let title = category.countsAsNeed.map { $0 ? "Need" : "Want" } ?? "Not decided"
        return HStack(spacing: 10) {
            IconBadge(symbol: category.displaySymbol, color: Theme.categoryIcon(category.displayColor))
            Text(category.name).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
            Spacer(minLength: 8)
            Menu {
                Picker(category.name, selection: Binding(get: { category.extra.isNeed }, set: { value in
                    do { try repository.setNeed(value, categoryID: category.id) } catch { errorMessage = userMessage(for: error) }
                })) {
                    Text("Need").tag(Bool?.some(true))
                    Text("Want").tag(Bool?.some(false))
                    Text(MoneyPlan.suggestion(for: category.name).map { "Suggested (\($0 ? "Need" : "Want"))" } ?? "Not decided").tag(Bool?.none)
                }
            } label: {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(title).font(Theme.font(.subheadline, weight: .semibold)).foregroundStyle(category.countsAsNeed == nil ? Theme.muted : Theme.apricot)
                    if suggested { Text("Suggested").font(Theme.font(.caption2)).foregroundStyle(Theme.muted) }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(category.name): \(title)")
        }
        .padding(.vertical, 4)
    }
}

private struct MoneyPlanForm: View {
    let repository: Repository
    let plan: MoneyPlan
    private let draft: FormDraft?
    @Environment(\.dismiss) private var dismiss
    @Kept private var needs: String
    @Kept private var wants: String
    @Kept private var savings: String
    @Kept private var income: String
    @State private var errorMessage: String?

    init(repository: Repository, plan: MoneyPlan) {
        self.repository = repository; self.plan = plan
        let draft = FormDraft("moneyPlan", of: plan, in: repository.defaults)
        self.draft = draft
        _needs = Kept("\(plan.needsPercent)", "needs", draft)
        _wants = Kept("\(plan.wantsPercent)", "wants", draft)
        _savings = Kept("\(plan.savingsPercent)", "savings", draft)
        _income = Kept(plan.incomeSen.map(Money.plain) ?? "", "income", draft)
    }

    private var total: Int { [needs, wants, savings].reduce(0) { $0 + min(Int($1) ?? 0, 1_000) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    percent("Needs", $needs)
                    percent("Wants", $wants)
                    percent("Savings", $savings)
                    LabeledContent("Total", value: "\(total)%").foregroundStyle(total == 100 ? Theme.text : Theme.warning)
                } header: { Text("Share of income (%)").foregroundStyle(Theme.muted) } footer: { Text("The three must add up to 100%.").foregroundStyle(Theme.muted) }
                .listRowBackground(Theme.card)
                Section {
                    MoneyField(title: "Optional", text: $income)
                } header: { Text("Income per month").foregroundStyle(Theme.muted) } footer: { Text("Leave it empty to use the income recorded in each month.").foregroundStyle(Theme.muted) }
                .listRowBackground(Theme.card)
                if let errorMessage { Section { Text(errorMessage).foregroundStyle(Theme.error) }.listRowBackground(Theme.card) }
            }
            .tint(Theme.amber)
            .themedForm()
            .navigationTitle("Edit plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
        }
        .ends(draft)
    }

    private func percent(_ title: String, _ text: Binding<String>) -> some View {
        LabeledContent(title) { ClearableTextField(title: "0", text: text).keyboardType(.numberPad).numbersOnly(text, whole: true).multilineTextAlignment(.trailing).accessibilityLabel("\(title), percent") }
    }

    private func save() {
        var plan = plan
        plan.id = MoneyPlan.planID
        plan.needsPercent = Int(needs) ?? 0
        plan.wantsPercent = Int(wants) ?? 0
        plan.savingsPercent = Int(savings) ?? 0
        guard plan.isValid else { errorMessage = "The three shares must add up to 100%."; return }
        if income.trimmingCharacters(in: .whitespaces).isEmpty { plan.incomeSen = nil } else {
            switch Money.parse(income) {
            case .failure(let error): errorMessage = message(for: error); return
            case .success(let sen): plan.incomeSen = sen
            }
        }
        do { try repository.save(plan); dismiss() } catch { errorMessage = userMessage(for: error) }
    }
}
